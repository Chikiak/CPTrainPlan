# GUI web de CPTrainPlan

Interfaz local sobre el núcleo Prolog: el servidor
lanza `swipl src/main.pl <subcomando> …` como subproceso y la interfaz presenta
su salida (texto o JSON). Todo lo que hace la GUI se puede hacer en la
terminal; ella añade formularios, tablas, validación de rutas y una lectura
visual del plan.

```bash
python3 web/server.py --port 8791
# abre http://127.0.0.1:8791
```

Requiere `swipl` en el `PATH` y Python 3. Sin dependencias externas ni acceso a
internet: las tipografías se sirven desde `web/static/fonts/`. Solo escucha en
`127.0.0.1`.

## Pantallas

| Pantalla | Qué hace | CLI que invoca |
|---|---|---|
| **Resumen** | Estado del plan vigente, KPIs, ítems de hoy, carga de los 14 días, avance, entradas y actividad reciente. Detecta planes terminados y ofrece replanificar. | — (lee el JSON y los CSV) |
| **Plan** | Genera el plan con fecha, días, nivel, disponibilidad y banderas opcionales; muestra KPIs, tira de carga, filtros por tipo, ledger por día con estado y avisos. Descarga o copia el JSON y abre planes guardados. | `plan` |
| **Replanificar** | Conserva los días anteriores a `hoy` y recoloca los pendientes desde un plan guardado. Marca los días preservados como «Registro». | `replanificar` |
| **Temas** | Distribución de estados, búsqueda, filtro por estado y «solo trabajables», intentos y prerrequisitos por tema. | `temas` |
| **Intentos** | Historial con KPIs de acierto, filtros por resultado y enlaces a Codeforces. | `intentos` |
| **Candidatos** | Problemas elegibles para un nivel (presets 800, 1000, 1200, 1400, 1600 y 1900, o valor libre), con banda, total y tiempo de cómputo. | `candidatos` |
| **Catálogo** | Resumen del catálogo (con y sin rating, rango) y ficha de un problema concreto con enlace y límite de tiempo. | `catalogo` |
| **Parámetros** | Lectura agrupada de `config/parametros.pl` con descripción en español de cada clave. Solo lectura. | — |
| **Datos** | Editor de los CSV de entrada con estado de cambios, subida o pegado del catálogo, y copia de fixtures de `tests/`. | — |

Un panel lateral («Archivos de trabajo») permite reasignar la ruta de cada
entrada, comprobar si existe y recargar todo sin reiniciar el servidor. Las
rutas se guardan en `localStorage`.

## Primera ejecución

1. Descarga el catálogo de Codeforces y súbelo desde **Datos** (o colócalo en
   `datos/catalogo.json`).
2. Revisa `prerrequisitos`, `historial` y `disponibilidad` en el editor.
3. Abre **Plan**, elige `hoy` y `días`, y genera. El nivel se deduce del
   historial si no lo fijas.
4. Marca «Guardar el JSON» para conservar el plan y poder replanificar después.

Si falta alguna entrada, el **Resumen** lo dice y enlaza al panel de rutas; las
banderas opcionales (`--verificaciones`, `--resueltos`) se desactivan solas
cuando su archivo no existe.

## Juego de prueba

`datos/catalogo.json` no se versiona. El botón **«Cargar juego de prueba»**
copia las fixtures de `tests/fixtures` a archivos con nombre propio
(`datos/catalogo_demo.json`, `datos/prerrequisitos_demo.csv`,
`datos/historial_demo.csv`, `datos/disponibilidad_demo.csv`), nunca sobre
archivos versionados, apunta las rutas de la sesión ahí y genera con `hoy` = fecha de hoy y
`dias=14` (`todayISO()` en la GUI, no una fecha fija). Así las nueve
pantallas funcionan de inmediato.

## API del servidor

Todas las respuestas son JSON. El servidor no autentica: es una herramienta
personal en `127.0.0.1`.

| Endpoint | Uso |
|---|---|
| `GET /api/defaults` | Rutas por defecto, banderas válidas por subcomando, valores por defecto del formulario (`defaults`) y estado de la CLI (`swipl --version`). |
| `POST /api/run` | `{subcommand, options}`. Ejecuta la CLI y devuelve `exit_code`, `stdout`, `stderr`, `ms` y el JSON de `--salida` si se pidió. |
| `GET /api/planes` | Planes `.json` de `datos/` ordenados por fecha de modificación, con `hoy`, `nivel`, `dias`, `items` y `avisos`. |
| `GET /api/plan?archivo=` | Contenido de un plan guardado (solo nombre seguro dentro de `datos/`). |
| `GET /api/existe?ruta=` | `{existe, bytes}` para una ruta permitida. |
| `GET /api/leer?ruta=` | Contenido de un archivo permitido (máx. 4 MB). |
| `POST /api/data` | Escritura atómica de un archivo permitido (`ruta` opcional; sin ella, el nombre canónico). No hay `GET /api/data`: se lee con `GET /api/leer?ruta=`. |
| `GET /api/meta` | `archivos_datos` con los nombres canónicos de las entradas, `destinos_demo` y los `defaults` del formulario. Lo consume la GUI al cargar (app.js:99-134) para resolver rutas y etiquetas. |
| `POST /api/catalogo` | Guarda el JSON de Codeforces validando su esquema (`result.problems`), en `datos/catalogo.json` o en la `ruta` indicada. |
| `GET /api/fixtures` | Lista las fixtures de `tests/` con nombre y bytes (sin contenido). |
| `POST /api/fixture-usar` | Copia una fixture a `datos/`. |

Rutas permitidas: `datos/**` y `config/**` con extensión `.csv`, `.txt`, `.json`
o `.pl`. El modelo es contención tras normalizar la ruta, no rechazo ciego de
`..`: `datos/../config/x` se resuelve dentro de `config/` (200) mientras que
`datos/../src/y` sale del árbol de datos (400). Seguro, pero mal descrito como
«se rechazan `..`». Se rechazan rutas absolutas y nombres fuera de esos
directorios. Las escrituras usan archivo temporal + `os.replace`.

## Estructura

```
web/
├── server.py            # http.server de la stdlib, sin dependencias
└── static/
    ├── index.html       # una página, nueve secciones y un sprite de iconos
    ├── styles.css       # consola de entrenamiento en oscuro
    ├── app.js           # estado, router por hash y render de cada pantalla
    └── fonts/           # Public Sans y JetBrains Mono (locales)
```

La interfaz consume JSON canónico del núcleo y no reimplementa reglas de negocio.

## Interfaz

Tema oscuro denso: superficies más oscuras que el fondo, cifras tabulares en
JetBrains Mono, color reservado a los datos y al estado. Los dos elementos
firma son la **tira de carga** (14 columnas con minutos apilados por tipo) y el
**ledger por día** (fecha, problemas, minutos). Layout adaptable a 1100, 860 y
560 px; en móvil el ledger se apila y las tablas pasan a filas.

## Límites conocidos

- Sin autenticación: pensado para `127.0.0.1`.
- El editor no interpreta los CSV: guarda texto. La validación real la hace la
  CLI al ejecutar.
- `config/parametros.pl` es de solo lectura desde la interfaz.
- Los planes se leen de `datos/`; no hay explorador de archivos arbitrario.
