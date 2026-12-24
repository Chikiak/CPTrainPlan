#!/usr/bin/env python3
"""Servidor web local de la GUI de CPTrainPlan.

Envuelve la CLI de SWI-Prolog (src/main.pl) SIN modificar su lógica: cada
petición lanza un subproceso `swipl -q src/main.pl <subcomando> --opcion ...`
con el directorio del proyecto como cwd, y devuelve stdout, stderr y código
de salida como JSON. El frontend (web/static/) es solo una capa de presentación.

Uso:
    python3 web/server.py [--port 8791]

Solo escucha en 127.0.0.1 (herramienta personal). No usa dependencias
externas: únicamente la biblioteca estándar de Python 3.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STATIC = os.path.join(ROOT, "web", "static")

# Subcomandos válidos de la CLI (main.pl dispatch/2). Cualquier otro se rechaza.
SUBCOMANDOS = ("catalogo", "intentos", "temas", "candidatos", "plan",
               "replanificar", "parametros")

# Opciones válidas por subcomando (main.pl option_name/2). La GUI solo puede
# enviar banderas que la CLI ya entiende; nada de lógica nueva.
OPCIONES = {
    "catalogo": ("catalogo", "problema", "parametros"),
    "intentos": ("catalogo", "historial", "parametros"),
    "temas": ("catalogo", "prerrequisitos", "historial", "parametros"),
    "candidatos": ("nivel", "catalogo", "prerrequisitos", "historial",
                   "resueltos", "parametros"),
    "plan": ("nivel", "hoy", "dias", "catalogo", "prerrequisitos", "historial",
             "resueltos", "disponibilidad", "verificaciones", "parametros",
             "salida"),
    "replanificar": ("plan-vigente", "hoy", "dias", "catalogo",
                     "prerrequisitos", "historial", "resueltos",
                     "disponibilidad", "verificaciones", "parametros",
                     "nivel", "salida"),
    "parametros": ("catalogo", "parametros"),
}
# Subcomandos que admiten --json: la CLI emite un único documento JSON en stdout.
SUBCOMANDOS_JSON = ("plan", "replanificar", "temas", "intentos",
                    "candidatos", "parametros")

# Archivos de datos que la GUI puede leer/escribir (nunca toca src/ ni config
# más allá de mostrar los parámetros). Rutas relativas a la raíz del proyecto.
ARCHIVOS_DATOS = {
    "prerrequisitos.csv": "datos/prerrequisitos.csv",
    "historial.csv": "datos/historial.csv",
    "disponibilidad.csv": "datos/disponibilidad.csv",
    "verificaciones.csv": "datos/verificaciones.csv",
    "resueltos.txt": "datos/resueltos.txt",
    "parametros.pl": "config/parametros.pl",
}
DESTINOS_CATALOGO = ("datos/catalogo.json",)
# Destinos de demo: copias con nombre propio para no pisar archivos
# versionados (datos/prerrequisitos.csv lo está).
DESTINOS_DEMO = {
    "datos/catalogo_demo.json",
    "datos/historial_demo.csv",
    "datos/prerrequisitos_demo.csv",
    "datos/disponibilidad_demo.csv",
    "datos/resueltos_demo.txt",
}
NOMBRE_SEGURO = re.compile(r"^[A-Za-z0-9._-]+$")

# Encabezados Host aceptados: solo bucle local, con o sin puerto.
# El servidor escucha en 127.0.0.1; se acepta localhost y ::1 por simetria
# con el contrato de la revisión W1 (anti DNS rebinding). IPv6 viaja entre
# corchetes: [::1]:puerto. Cualquier otro Host se rechaza con 403.
_HOST_PERMITIDOS = ("127.0.0.1", "localhost", "::1")


def host_permitido(host):
    """Devuelve True si el encabezado Host apunta al bucle local.

    host es el valor crudo de la cabecera Host (p. ej. "127.0.0.1:8791",
    "localhost", "[::1]:8791"). Cualquier otro valor, incluido el ausente,
    se considera no permitido.
    """
    if not isinstance(host, str) or not host.strip():
        return False
    host = host.strip()
    if host.startswith("["):
        cierre = host.find("]")
        if cierre == -1:
            return False
        nombre = host[1:cierre]
    else:
        nombre = host.split(":", 1)[0]
    return nombre in _HOST_PERMITIDOS


# Opciones cuyo valor es una ruta de fichero: se contienen en ROOT/datos o
# ROOT/config antes de pasarlas a argv de la CLI (W1). "salida" se trata
# aparte (nombre seguro forzado a datos/).
OPCIONES_RUTA = ("catalogo", "historial", "prerrequisitos", "disponibilidad",
                 "resueltos", "verificaciones", "plan-vigente", "parametros")

RUTAS_POR_DEFECTO = {
    "catalogo": "datos/catalogo.json",
    "prerrequisitos": "datos/prerrequisitos.csv",
    "historial": "datos/historial.csv",
    "resueltos": "datos/resueltos.txt",
    "disponibilidad": "datos/disponibilidad.csv",
    "verificaciones": "datos/verificaciones.csv",
    "parametros": "config/parametros.pl",
}

# Valores por defecto que muestra el formulario de la GUI. Reflejan los
# parámetros del proyecto (horizonte N = 14 días; dificultad de problemas
# nuevos entre nivel+100 y nivel+200) y se publican en /api/defaults porque
# es lo que consume el frontend al cargar.
DEFAULTS_GUI = {
    "dias_por_defecto": 14,
    "banda_nivel_min": 100,
    "banda_nivel_max": 200,
}

# Techo de ejecucion de la CLI: la mayoria de subcomandos acaba en segundos
# y el plan sobre el catalogo completo necesita holgura, pero 900 s dejaba al
# navegador colgado; 120 s corta antes y devuelve 504.
TIMEOUT_CLI_S = 120

# Lock global: la CLI ejecuta swipl sobre un solo árbol de datos y no es
# segura para concurrencia; serializa las ejecuciones de _ejecutar_cli.
_CLI_LOCK = threading.Lock()

# Umbral: por encima de estos bytes un JSON de datos/ no se deserializa
# entero al listar planes; se lee solo lo suficiente para detectar la
# clave "dias".
TAMANIO_LIMITE_PLANES = 2 * 1024 * 1024  # 2 MB

# Caché de resúmenes de _listar_planes: nombre -> (mtime, resumen).
# Evita volver a leer o deserializar archivos que no cambiaron.
_CACHE_LISTAR_PLANES = {}


def ruta_proyecto(relativa):
    """Resuelve una ruta relativa del proyecto y la fija dentro de ROOT."""
    full = os.path.abspath(os.path.join(ROOT, relativa))
    if not (full == ROOT or full.startswith(ROOT + os.sep)):
        raise ValueError("ruta fuera del proyecto: %s" % relativa)
    return full


EXTENSIONES_DATOS = (".csv", ".txt", ".json", ".pl")


def ruta_datos_permitida(relativa, escritura=False):
    """Valida una ruta de datos: dentro de datos/ o config/ y con extensión conocida.
    Si escritura es True, rechaza cualquier archivo de config/ con extensión .pl:
    esos archivos solo se leen, nunca se escriben desde la GUI."""
    if not isinstance(relativa, str) or not relativa.strip():
        return None
    try:
        full = ruta_proyecto(relativa.strip())
    except ValueError:
        return None
    base_datos = ruta_proyecto("datos") + os.sep
    base_config = ruta_proyecto("config") + os.sep
    if not (full.startswith(base_datos) or full.startswith(base_config)):
        return None
    if not full.endswith(EXTENSIONES_DATOS):
        return None
    if escritura and full.startswith(base_config) and full.endswith(".pl"):
        return None
    return full


def escritura_atomica(ruta, contenido_bytes):
    """Escribe un archivo vía temporal + rename, para nunca dejarlo a medias."""
    directorio = os.path.dirname(ruta)
    os.makedirs(directorio, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=directorio, prefix=".gui-", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(contenido_bytes)
        os.replace(tmp, ruta)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


class _TipoNoAdmitido(Exception):
    """La petición no indica Content-Type: application/json."""


# Estado de la CLI (swipl) detectado una vez al arrancar el servidor.
# /api/defaults lo reutiliza: no se ejecuta `swipl --version` por petición.
_ESTADO_CLI = None


def _estado_cli_detectar():
    exe = shutil.which("swipl")
    if not exe:
        return {"ok": False, "ruta": None, "version": None}
    version = None
    try:
        salida = subprocess.run([exe, "--version"], capture_output=True,
                                text=True, timeout=5)
        version = (salida.stdout or salida.stderr).strip().splitlines()
        version = version[0] if version else None
    except Exception:
        pass
    return {"ok": True, "ruta": exe, "version": version}


class Handler(BaseHTTPRequestHandler):
    server_version = "CPTrainPlan-GUI/1.0"
    protocol_version = "HTTP/1.1"

    # --- utilidades -----------------------------------------------------

    def _json(self, obj, code=200):
        cuerpo = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(cuerpo)

    def _error(self, code, mensaje):
        self._json({"error": mensaje}, code)

    def _cuerpo_json(self):
        tipo = (self.headers.get("Content-Type") or "").split(";", 1)[0].strip().lower()
        if tipo != "application/json":
            raise _TipoNoAdmitido("415 Unsupported Media Type: se espera Content-Type: application/json")
        longitud = int(self.headers.get("Content-Length") or 0)
        if longitud == 0:
            return {}
        if longitud > 32 * 1024 * 1024:  # 32 MB: cabe un catálogo grande
            raise ValueError("cuerpo demasiado grande")
        bruto = self.rfile.read(longitud)
        return json.loads(bruto.decode("utf-8"))

    def _comprueba_host(self):
        """Valida el encabezado Host en cada peticion (anti DNS rebinding).

        Solo se acepta el bucle local (127.0.0.1, localhost, ::1), con o
        sin puerto. Cualquier otro Host devuelve 403 con JSON y se detiene
        la peticion antes de tocar la ruta o la CLI.
        """
        host = self.headers.get("Host")
        if not host_permitido(host):
            self._error(403, "host no permitido: %s" % (host or ""))
            return False
        return True

    def log_message(self, fmt, *args):
        sys.stderr.write("[gui] %s - %s\n" % (self.address_string(), fmt % args))

    # --- GET --------------------------------------------------------------

    def do_GET(self):
        if not self._comprueba_host():
            return
        try:
            ruta = self.path.split("?", 1)[0]
            if ruta == "/" or ruta == "/index.html":
                return self._servir_estatico("index.html")
            if ruta.startswith("/static/"):
                return self._servir_estatico(ruta[len("/static/"):])
            if ruta == "/api/defaults":
                # defaults anidado (contrato documentado en web/README.md) y,
                # además, las tres claves planas: la GUI lee
                # S.defaults.dias_por_defecto y S.defaults.banda_nivel_min/max
                # directamente desde la raíz de la respuesta.
                return self._json({"rutas": RUTAS_POR_DEFECTO,
                                   "subcomandos": SUBCOMANDOS,
                                   "opciones": OPCIONES,
                                   "defaults": DEFAULTS_GUI,
                                   "dias_por_defecto": DEFAULTS_GUI["dias_por_defecto"],
                                   "banda_nivel_min": DEFAULTS_GUI["banda_nivel_min"],
                                   "banda_nivel_max": DEFAULTS_GUI["banda_nivel_max"],
                                   "cli": self._estado_cli()})
            if ruta == "/api/planes":
                return self._listar_planes()
            if ruta == "/api/plan":
                return self._leer_plan()
            if ruta == "/api/existe":
                return self._existe_archivo()
            if ruta == "/api/leer":
                return self._leer_ruta()
            if ruta == "/api/fixtures":
                return self._listar_fixtures()
            if ruta == "/api/meta":
                return self._json({"archivos_datos": ARCHIVOS_DATOS,
                                   "destinos_demo": sorted(DESTINOS_DEMO),
                                   "defaults": DEFAULTS_GUI})
            return self._error(404, "ruta desconocida: %s" % ruta)
        except Exception as e:  # la GUI muestra el error, no se cae
            return self._error(500, "%s: %s" % (type(e).__name__, e))

    def _servir_estatico(self, nombre):
        if not nombre or nombre in (".", "..") or ".." in nombre.split("/"):
            return self._error(400, "nombre de archivo inválido")
        full = os.path.abspath(os.path.join(STATIC, nombre))
        if not full.startswith(STATIC + os.sep):
            return self._error(400, "nombre de archivo inválido")
        if not os.path.isfile(full):
            return self._error(404, "no existe: %s" % nombre)
        tipos = {".html": "text/html", ".css": "text/css",
                 ".js": "text/javascript", ".svg": "image/svg+xml",
                 ".woff2": "font/woff2", ".woff": "font/woff",
                 ".png": "image/png", ".ico": "image/x-icon"}
        ext = os.path.splitext(nombre)[1]
        with open(full, "rb") as f:
            cuerpo = f.read()
        self.send_response(200)
        self.send_header("Content-Type",
                         tipos.get(ext, "application/octet-stream") + "; charset=utf-8")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)

    def _estado_cli(self):
        """Estado de swipl detectado al arrancar el servidor (caché)."""
        return _ESTADO_CLI

    def _existe_archivo(self):
        params = self._query()
        relativa = params.get("ruta") or ""
        full = ruta_datos_permitida(relativa)
        if not full:
            return self._error(400, "ruta no permitida")
        if not os.path.isfile(full):
            return self._json({"ruta": relativa, "existe": False, "bytes": 0})
        return self._json({"ruta": relativa, "existe": True,
                           "bytes": os.path.getsize(full)})

    def _leer_ruta(self):
        params = self._query()
        relativa = params.get("ruta") or ""
        full = ruta_datos_permitida(relativa)
        if not full:
            return self._error(400, "ruta no permitida")
        if not os.path.isfile(full):
            return self._json({"ruta": relativa, "existe": False,
                               "contenido": "", "bytes": 0})
        if os.path.getsize(full) > 4 * 1024 * 1024:
            return self._error(413, "archivo demasiado grande para el editor")
        with open(full, "r", encoding="utf-8", errors="replace") as f:
            contenido = f.read()
        return self._json({"ruta": relativa, "existe": True,
                           "contenido": contenido,
                           "bytes": os.path.getsize(full)})

    def _query(self):
        consulta = self.path.split("?", 1)[1] if "?" in self.path else ""
        params = {}
        for trozo in consulta.split("&"):
            if "=" in trozo:
                k, v = trozo.split("=", 1)
                params[unquote(k)] = unquote(v)
        return params

    def _listar_planes(self):
        """Lista los planes de datos/ sin deserializar los archivos que
        no contienen un plan.

        Lee cada JSON de datos/ y extrae un resumen solo cuando contiene
        la clave "dias". Los archivos mayores al umbral de tamaño se leen
        solo parcialmente: si la lectura parcial no trae la clave "dias",
        no se deserializan. Los archivos que no cambiaron desde la
        última petición se sirven desde la caché (nombre, mtime).
        """
        base = ruta_proyecto("datos")
        planes = []
        if os.path.isdir(base):
            for nombre in sorted(os.listdir(base)):
                if not nombre.endswith(".json"):
                    continue
                full = os.path.join(base, nombre)
                if not os.path.isfile(full):
                    continue
                tamaño = os.path.getsize(full)
                mtime = int(os.path.getmtime(full))
                entrada = {"archivo": "datos/" + nombre, "nombre": nombre,
                           "bytes": tamaño,
                           "mtime": mtime}
                previo = _CACHE_LISTAR_PLANES.get(nombre)
                if previo is not None and previo[0] == mtime:
                    entrada.update(previo[1])
                    planes.append(entrada)
                    continue
                resumen = _resumen_plan(full, tamaño)
                _CACHE_LISTAR_PLANES[nombre] = (mtime, resumen)
                if not resumen:
                    # No es un plan: falta la clave "dias" (p. ej.
                    # datos/catalogo.json). No se lista en /api/planes;
                    # el frontend lo filtra con p.dias, pero el servidor
                    # puede excluirlo antes y no servir nunca los 2,3 MB
                    # del catálogo por /api/plan.
                    continue
                entrada.update(resumen)
                planes.append(entrada)
        planes.sort(key=lambda p: p["mtime"], reverse=True)
        return self._json({"planes": planes})

    def _leer_plan(self):
        nombre = self._query().get("archivo") or ""
        if "/" in nombre:
            nombre = nombre.rsplit("/", 1)[-1]
        if not NOMBRE_SEGURO.match(nombre) or not nombre.endswith(".json"):
            return self._error(400, "archivo de plan inválido: %s" % nombre)
        full = ruta_proyecto(os.path.join("datos", nombre))
        if not os.path.isfile(full):
            return self._error(404, "no existe: datos/%s" % nombre)
        with open(full, "r", encoding="utf-8", errors="replace") as f:
            return self._json({"archivo": "datos/" + nombre, "contenido": f.read()})

    def _listar_fixtures(self):
        fixtures = []
        base = os.path.join(ROOT, "tests", "fixtures")
        if os.path.isdir(base):
            for n in sorted(os.listdir(base)):
                full = os.path.join(base, n)
                if os.path.isfile(full):
                    fixtures.append({
                        "nombre": n,
                        "bytes": os.path.getsize(full),
                    })
        return self._json({"fixtures": fixtures})

    # --- POST -------------------------------------------------------------

    def do_POST(self):
        if not self._comprueba_host():
            return
        try:
            ruta = self.path.split("?", 1)[0]
            if ruta == "/api/run":
                return self._ejecutar_cli()
            if ruta == "/api/data":
                return self._guardar_dato()
            if ruta == "/api/catalogo":
                return self._subir_catalogo()
            if ruta == "/api/fixture-usar":
                return self._usar_fixture()
            return self._error(404, "ruta desconocida: %s" % ruta)
        except _TipoNoAdmitido as e:
            return self._error(415, str(e))
        except (json.JSONDecodeError, ValueError) as e:
            return self._error(400, "%s: %s" % (type(e).__name__, e))
        except Exception as e:
            return self._error(500, "%s: %s" % (type(e).__name__, e))

    def _ejecutar_cli(self):
        """Lanza la CLI real y devuelve su salida tal cual (sin interpretarla)."""
        pet = self._cuerpo_json()
        sub = pet.get("subcommand")
        if sub not in SUBCOMANDOS:
            return self._error(400, "subcomando desconocido: %r" % (sub,))
        opciones = pet.get("options") or {}
        if not isinstance(opciones, dict):
            return self._error(400, "options debe ser un objeto")

        argv = [self._swipl(), "-q", "src/main.pl", sub]
        salida_pedida = None
        for clave in OPCIONES[sub]:
            if clave not in opciones:
                continue
            valor = opciones[clave]
            if valor is None:
                continue
            valor = str(valor).strip()
            if valor == "":
                continue  # la CLI usa entonces su valor por defecto
            if clave == "salida":
                # Se fuerzan las salidas dentro de datos/ con nombre seguro.
                # "." y ".." pasan NOMBRE_SEGURO pero apuntan a directorios: se rechazan.
                if valor in (".", "..") or not NOMBRE_SEGURO.match(valor) or "/" in valor or ".." in valor:
                    return self._error(400, "nombre de salida inválido: %s" % valor)
                salida_pedida = "datos/" + valor
                valor = salida_pedida
            elif clave in OPCIONES_RUTA:
                # Contencion de rutas (W1): dentro de ROOT/datos o ROOT/config.
                # Acepta relativas a ROOT (p. ej. "datos/x.csv") y absolutas
                # dentro de las raices permitidas; cualquier otra cosa -> 400.
                full = ruta_datos_permitida(valor)
                if not full:
                    return self._error(400, "ruta no permitida: %s" % valor)
                valor = full
            argv.extend(["--" + clave, valor])
        if sub in SUBCOMANDOS_JSON:
            argv.extend(["--json", "true"])

        t0 = time.monotonic()
        try:
            with _CLI_LOCK:
                proc = subprocess.run(
                    argv, cwd=ROOT, capture_output=True, text=True,
                    timeout=TIMEOUT_CLI_S, encoding="utf-8", errors="replace",
                )
        except subprocess.TimeoutExpired:
            return self._error(504, "la CLI tardó más de %d s" % TIMEOUT_CLI_S)
        ms = int((time.monotonic() - t0) * 1000)

        respuesta = {
            "subcommand": sub,
            "argv": argv,
            "exit_code": proc.returncode,
            "stdout": proc.stdout,
            "stderr": proc.stderr,
            "ms": ms,
        }
        if salida_pedida and proc.returncode == 0:
            full = ruta_proyecto(salida_pedida)
            if os.path.isfile(full):
                with open(full, "r", encoding="utf-8", errors="replace") as f:
                    respuesta["salida_contenido"] = f.read()
                respuesta["salida_ruta"] = salida_pedida
        elif sub in SUBCOMANDOS_JSON and proc.returncode == 0:
            # --json: la CLI emite un único documento JSON en stdout.
            respuesta["salida_contenido"] = proc.stdout
        self.log_message("run %s exit=%s ms=%d", sub, proc.returncode, ms)
        return self._json(respuesta)

    def _swipl(self):
        exe = shutil.which("swipl")
        if not exe:
            raise RuntimeError("swipl no está en el PATH")
        return exe

    def _guardar_dato(self):
        pet = self._cuerpo_json()
        nombre = pet.get("nombre")
        contenido = pet.get("contenido")
        if not isinstance(contenido, str):
            return self._error(400, "contenido debe ser texto")
        ruta = pet.get("ruta")
        if ruta:
            full = ruta_datos_permitida(ruta, escritura=True)
            if not full:
                return self._error(403, "escritura no permitida: %s" % ruta)
            nombre = ruta
        else:
            if nombre not in ARCHIVOS_DATOS:
                return self._error(400, "archivo no permitido: %s" % nombre)
            full = ruta_proyecto(ARCHIVOS_DATOS[nombre])
        # Vuelve a comprobar justo antes de escribir: config/*.pl es de solo
        # lectura desde la interfaz, aunque llegue por nombre (ARCHIVOS_DATOS).
        base_config = ruta_proyecto("config") + os.sep
        if full.startswith(base_config) and full.endswith(".pl"):
            return self._error(403, "escritura no permitida: %s" % (nombre or ruta))
        escritura_atomica(full, contenido.encode("utf-8"))
        self.log_message("data escrito %s (%d bytes)", nombre, len(contenido))
        return self._json({"ok": True, "nombre": nombre,
                           "bytes": len(contenido.encode("utf-8"))})

    def _subir_catalogo(self):
        pet = self._cuerpo_json()
        contenido = pet.get("contenido")
        if not isinstance(contenido, str) or not contenido.strip():
            return self._error(400, "contenido vacío")
        try:
            datos = json.loads(contenido)  # el catálogo es JSON de la API de Codeforces
        except ValueError as e:
            return self._error(400, "no es JSON válido: %s" % e)
        # Esquema mínimo (B16): objeto con result.problems lista, como
        # devuelve https://codeforces.com/api/problemset.problems. Se
        # valida antes de guardar para no persistir un JSON que la CLI no
        # pueda leer.
        if (not isinstance(datos, dict)
                or not isinstance(datos.get("result"), dict)
                or not isinstance(datos["result"].get("problems"), list)):
            return self._error(400, "esquema de catálogo inválido: se espera un objeto con result.problems (lista)")
        ruta = pet.get("ruta") or DESTINOS_CATALOGO[0]
        full = ruta_datos_permitida(ruta)
        if not full or not full.endswith(".json"):
            return self._error(400, "destino de catálogo no permitido")
        escritura_atomica(full, contenido.encode("utf-8"))
        self.log_message("catálogo subido (%d bytes)", len(contenido))
        return self._json({"ok": True, "ruta": ruta})

    def _usar_fixture(self):
        """Copia una fixture de tests/ a un archivo de datos real (demo)."""
        pet = self._cuerpo_json()
        nombre = pet.get("fixture")
        destino = pet.get("destino")  # ruta relativa, p. ej. datos/catalogo.json
        if not nombre or not NOMBRE_SEGURO.match(nombre):
            return self._error(400, "fixture inválida")
        if (destino not in ARCHIVOS_DATOS.values()
                and destino not in DESTINOS_CATALOGO
                and destino not in DESTINOS_DEMO):
            return self._error(400, "destino no permitido: %s" % destino)
        origen = ruta_proyecto(os.path.join("tests", "fixtures", nombre))
        if not os.path.isfile(origen):
            return self._error(404, "fixture no encontrada: %s" % nombre)
        destino_full = ruta_proyecto(destino)
        os.makedirs(os.path.dirname(destino_full), exist_ok=True)
        with open(origen, "rb") as f:
            escritura_atomica(destino_full, f.read())
        self.log_message("fixture %s -> %s", nombre, destino)
        return self._json({"ok": True, "fixture": nombre, "destino": destino})


def _tiene_clave_parcial(ruta, clave, tamano_max=64 * 1024):
    """Lee los primeros tamano_max caracteres de ruta y dice si contiene
    la clave JSON clave, sin deserializar el archivo."""
    try:
        with open(ruta, "r", encoding="utf-8", errors="replace") as f:
            parcial = f.read(tamano_max)
    except OSError:
        return False
    return '"%s"' % clave in parcial


def _resumen_plan(full, tamaño):
    """Devuelve el resumen de plan de full si contiene la clave "dias"
    y {}, en caso contrario. Archivos mayores al umbral de tamaño se
    leen solo parcialmente: sin la clave "dias" no se deserializan."""
    if tamaño >= TAMANIO_LIMITE_PLANES and not _tiene_clave_parcial(full, "dias"):
        return {}
    try:
        with open(full, "r", encoding="utf-8", errors="replace") as f:
            datos = json.load(f)
    except Exception:
        return {}
    if isinstance(datos, dict) and isinstance(datos.get("dias"), list):
        dias = datos["dias"]
        return {
            "hoy": datos.get("hoy"),
            "nivel": datos.get("nivel"),
            "dias": len(dias),
            "items": sum(len(d.get("items") or []) for d in dias
                         if isinstance(d, dict)),
            "avisos": len(datos.get("avisos") or []),
        }
    return {}


def main():
    ap = argparse.ArgumentParser(description="GUI web de CPTrainPlan")
    ap.add_argument("--port", type=int,
                    default=int(os.environ.get("CPTRAIN_GUI_PORT", "8791")))
    args = ap.parse_args()
    global _ESTADO_CLI
    _ESTADO_CLI = _estado_cli_detectar()
    servidor = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print("CPTrainPlan GUI en http://127.0.0.1:%d  (raíz: %s)" % (args.port, ROOT))
    print("Ctrl+C para parar. La CLI se ejecuta sobre este mismo árbol.")
    try:
        servidor.serve_forever()
    except KeyboardInterrupt:
        print("\nparado")


if __name__ == "__main__":
    main()
