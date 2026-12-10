# GUI web de CPTrainPlan

Interfaz gráfica local sobre el núcleo Prolog, **sin tocar la lógica**: el
servidor lanza `swipl src/main.pl <subcomando> …` como subproceso y pinta su
salida. Todo lo que la GUI hace lo puedes hacer tú en la terminal; ella solo
añade formularios, tablas y la salida JSON del plan.

## Arrancar

```bash
python3 web/server.py --port 8791
# abre http://127.0.0.1:8791
```

Requiere `swipl` en el PATH (la CLI del proyecto) y Python 3. Sin dependencias
externas. Para pararlo: Ctrl+C.

## Qué conecta

| Pestaña     | Subcomando   | Opciones que expone                                                             |
|-------------|--------------|---------------------------------------------------------------------------------|
| Catálogo    | `catalogo`   | `--catalogo`, `--problema`, `--parametros`                                      |
| Intentos    | `intentos`   | `--catalogo`, `--historial`, `--parametros`                                     |
| Temas       | `temas`      | `--catalogo`, `--prerrequisitos`, `--historial`, `--parametros`                 |
| Candidatos  | `candidatos` | `--nivel` (oblig.), `--catalogo`, `--prerrequisitos`, `--historial`, `--resueltos`, `--parametros` |
| Plan        | `plan`       | `--hoy` (oblig.), `--nivel`, `--dias`, `--catalogo`, `--prerrequisitos`, `--historial`, `--resueltos`, `--disponibilidad`, `--verificaciones`, `--parametros`, `--salida` |
| Replanificar| `replanificar`| `--plan-vigente` (oblig.), `--hoy` (oblig.), `--nivel`, `--dias`, `--catalogo`, `--prerrequisitos`, `--historial`, `--resueltos`, `--disponibilidad`, `--verificaciones`, `--parametros`, `--salida` |
| Datos y demo| —            | edición de los CSV de entrada (incluye `datos/verificaciones.csv`), subida del catálogo, copia de fixtures de `tests/` |

## Probar sin el catálogo real

`datos/catalogo.json` no se versiona (está en `.gitignore`). El botón
**«Cargar juego de prueba de demo»** copia las fixtures de `tests/fixtures`
a archivos con nombre propio (`datos/catalogo_demo.json`,
`datos/prerrequisitos_demo.csv`, `datos/historial_demo.csv`,
`datos/disponibilidad_demo.csv`), nunca sobre archivos versionados, y apunta
las rutas de las pestañas ahí. El Plan queda prefijado con `hoy=2026-11-23`,
`--dias 14`. Con eso las seis pestañas funcionan de inmediato.

## Detalles de implementación

- `web/server.py`: `http.server` de la biblioteca estándar. Endpoints:
  - `POST /api/run` — cuerpo `{subcommand, options}`; ejecuta la CLI y
    devuelve `exit_code`, `stdout`, `stderr`, `ms` y, si se pidió `--salida`,
    el contenido del JSON.
  - `GET/POST /api/data` — lectura/escritura atómica de los archivos de datos
    permitidos (`datos/*.csv`, `datos/resueltos.txt`, `config/parametros.pl`
    en solo lectura desde la interfaz).
  - `POST /api/catalogo` — guarda el JSON de la API de Codeforces en
    `datos/catalogo.json` (validando que sea JSON).
  - `GET /api/fixtures` y `POST /api/fixture-usar` — listar y copiar fixtures.
  - `GET /api/defaults` — rutas por defecto y banderas válidas por subcomando.
- `web/static/`: página única (`index.html`, `app.js`, `styles.css`) que solo
  presenta datos; no hay reglas de negocio duplicadas.
- Solo escucha en `127.0.0.1`: es una herramienta personal.

## Límites conocidos

- El servidor no autentica (red local de confianza, como el resto del proyecto).
- `--salida` acepta únicamente un nombre de archivo seguro dentro de `datos/`.
- Los nombres de fixture con destino ambiguo (p. ej. catálogos de otras
  pruebas) no ofrecen botón de copia directa.

## Fase 3 conectada en la GUI

- **Pestaña «Replanificar»**: ejecuta `swipl src/main.pl replanificar …`
  desde un `plan_vigente.json`, conservando los días anteriores a `--hoy` y
  reasignando los pendientes. Expone `--verificaciones` (opcional) y guarda
  el JSON resultante en `datos/` si se marca «Guardar JSON».
- **Pestaña «Plan»**: además expone `--verificaciones` para cargar el CSV
  `datos/verificaciones.csv` (cabecera `fecha,tema,problema,resultado`) y
  aplicar RF-7.4/RF-7.5 sobre el estado de los temas.
- **Renderizado**: cada ítem del plan muestra su `tipo` (`nuevo`,
  `repaso`, `simulacro`, `verificación`) y su `estado` (`hecho`/`pendiente`);
  los `avisos` del JSON y las líneas `aviso: …` de stderr se destacan en la
  salida.
- `config/parametros.pl` se muestra solo lectura desde la interfaz; las filas
  de Fase 3 (`simulacro_*`, `verificacion_*`) se editan directamente en ese
  archivo y se recargan al ejecutar cada subcomando.
