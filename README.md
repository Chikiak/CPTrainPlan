# CPTrainPlan

Proyecto de Programación Declarativa: una aplicación que crea planes de entrenamiento de programación competitiva a partir de un perfil que se va actualizando (historial de intentos y disponibilidad) y de un catálogo de problemas de Codeforces con sus etiquetas y dificultad. El catálogo guarda solo metadatos y enlaces, no los enunciados.

El núcleo está en Prolog (SWI-Prolog, con un algoritmo voraz determinista por pases) y funciona sin conexión una vez descargado el catálogo.

## Documentos

- `docs.local/PROYECTO_BASE.md`: ideas y requisitos del proyecto base.
- `plan.local/MASTER.md`: plan de implementación por fases.

> `docs.local/` y `plan.local/` están cubiertos por `*.local` en `.gitignore`, así que **no se versionan** en el repo.

## Ejecutar

El núcleo está en SWI-Prolog. Desde la raíz del proyecto:

- Pruebas unitarias (plunit), termina con código 0 si todo pasa:
  `swipl -q -g run_tests -t halt tests/all.pl`
- Subcomando `catalogo`: lee el catálogo, excluye problemas sin rating y resume:
  `swipl src/main.pl catalogo [--catalogo datos/catalogo.json] [--problema <id>] [--parametros config/parametros.pl]`

Sin `--problema` imprime el resumen (con rating, excluidos sin rating, rating min/max). Con `--problema <id>` imprime nombre, rating, tags, enlace y límite de ese problema. Las rutas de `config/` y `datos/` se resuelven desde la raíz del proyecto. Todo error escribe en stderr una línea que empieza por `error:` y termina con código 1.

- Subcomando `intentos`: lee el catálogo y el historial, deduce el veredicto de cada intento y lo imprime:
  `swipl src/main.pl intentos --catalogo <archivo> --historial <archivo> [--parametros <archivo>]`
- Subcomando `temas`: lee el catálogo, prerrequisitos e historial, deduce el estado de cada tema e imprime si es trabajable:
  `swipl src/main.pl temas --catalogo <archivo> --prerrequisitos <archivo> --historial <archivo> [--parametros <archivo>]`
- Subcomando `candidatos`: selecciona problemas candidatos acotados para el plan:
  `swipl src/main.pl candidatos --catalogo <archivo> --prerrequisitos <archivo> --historial <archivo> --nivel <nivel> [--resueltos <archivo>] [--parametros <archivo>]`
- Subcomando `plan`: genera un plan de N días válido con reparto voraz por pases con desempate por día menor:
  `swipl src/main.pl plan --catalogo <archivo> --prerrequisitos <archivo> --historial <archivo> [--resueltos <archivo>] --disponibilidad <archivo> [--nivel <nivel>] --hoy <fecha> [--dias <N>] [--parametros <archivo>] [--verificaciones <archivo>] [--salida <archivo>]`
  `--nivel` es opcional: si se omite, se deduce del historial (mediana de aciertos nuevos o `nivel_inicial`, F1-01). El campo `tipo` de cada ítem vale `nuevo`, `repaso`, `simulacro` o `verificacion` (RF-3.9), cada ítem lleva `estado` (`hecho` o `pendiente`, RF-8.6) y el documento lleva `avisos` (lista de avisos, vacía si todo cabe; RF-6.4). La generación respeta `repaso_pct_max` de `config/parametros.pl` (cupo máximo de minutos de repaso por día) y las filas de eventos de la Fase 3 (`simulacro_*`, `verificacion_*`, ver más abajo). Si un evento no cabe en ningún día de su período, se avisa por stderr (`aviso: ...`) y el evento queda sin asignar, con código 0.
- Subcomando `replanificar` (Fase 3): a partir de un plan vigente, recalcula desde `--hoy` conservando los días pasados:
  `swipl src/main.pl replanificar --plan-vigente <plan.json> [--catalogo <archivo>] [--prerrequisitos <archivo>] [--historial <archivo>] [--resueltos <archivo>] [--disponibilidad <archivo>] [--verificaciones <archivo>] [--parametros <archivo>] [--nivel <nivel>] [--dias <N>] --hoy <fecha> [--salida <archivo>]`
  `--plan-vigente` y `--hoy` son obligatorios. Los días con fecha anterior a `--hoy` se copian tal cual (son registro, con su `estado` real) y los ítems `pendiente` se reasignan a los días restantes respetando las restricciones duras, las preferencias y el anclaje de eventos; si no caben todos, se priorizan temas débiles y repasos y el resto se lista en `avisos`.

  > Duplicación intencionada de los pendientes (F3-05 AC2 + D8): los ítems `pendiente` de los días anteriores a `--hoy` se conservan como registro en su día original **y** se reasignan al futuro si siguen pendientes, así un problema puede aparecer dos veces en el JSON tras replanificar. Los días pasados son registro intacto: su `estado` no se recalcula contra un historial nuevo. Esto es por diseño y entra en tensión literal con RF-8.4 «ningún problema se repite»; el registro de días pasados se trata como historial, no como planificación activa. Para evitar la duplicación, marcar los ítems como `hecho` antes de replanificar.

> `datos/catalogo.json` no se versiona en el repo (está en `.gitignore`). Si lo necesitas, descárgalo manualmente cuando haya conexión, por ejemplo:
> `curl -sSL https://codeforces.com/api/problemset.problems -o datos/catalogo.json`
> No se añade ningún script de descarga al repositorio.

## Eventos, verificaciones y replanificación (Fase 3)

Además de problemas nuevos y repasos, el plan ancla **simulacros** de concurso y **verificaciones de dominio** al calendario:

- Un **simulacro** cae en los días `k · simulacro_cada_dias` (con los valores por defecto, los días 7 y 14 de un plan de 14 días) y agrupa `simulacro_problemas` problemas de rating en `nivel ± banda` (`simulacro_banda_min`/`simulacro_banda_max`), de temas en progreso o dominados (RF-6.1-6.4).
- Una **verificación** cae en un día distinto al de cualquier simulacro (`k · verificacion_cada_dias − (verificacion_cada_dias // 2)`, por defecto los días 4 y 11) y asigna un problema de un tema **dominado** que no se haya intentado antes, con `minutos = verificacion_pct_x` % del límite normal de su rating (RF-7.1-7.3).

Todas esas filas viven en `config/parametros.pl` (RNF-3), junto a las anteriores:

| Fila | Por defecto | Para qué |
|------|-------------|----------|
| `simulacro_cada_dias` | 7 | cada cuántos días se ancla un simulacro |
| `simulacro_problemas` | 3 | problemas por bloque de simulacro (entran todos o ninguno, D11) |
| `simulacro_banda_min` / `simulacro_banda_max` | 100 / 100 | rating mínimo y máximo alrededor del nivel |
| `verificacion_cada_dias` | 7 | cada cuántos días se verifica un tema |
| `verificacion_pct_x` | 70 | porcentaje del límite normal que dura la verificación |
| `verificacion_racha` | 2 | aciertos seguidos necesarios para volver a `dominado` tras un fallo |

`--verificaciones <archivo>` (opcional, tanto en `plan` como en `replanificar`) lee los resultados de verificaciones: CSV con cabecera `fecha,tema,problema,resultado`, donde `resultado` es `acierto` o `fallo`, con la misma mecánica de opcional que `--resueltos`. Un `acierto` mantiene el tema `dominado` (RF-7.4); un `fallo` cuenta como fallo del tema y lo deja `debil` hasta `verificacion_racha` aciertos seguidos posteriores (RF-7.5). Sin la bandera todo funciona igual y el estado de los temas solo depende del historial.

El JSON del plan es determinista (RNF-5): dos ejecuciones con las mismas entradas producen el mismo archivo byte a byte, para `plan` y para `replanificar`.

## Interfaz web (GUI)

Hay una GUI local sobre la CLI, sin tocar la lógica del núcleo: `python3 web/server.py --port 8791` y se abre en `http://127.0.0.1:8791`. Solo escucha en `127.0.0.1` (herramienta personal) y no necesita dependencias externas ni conexión a internet. Nueve pantallas cubren todo el flujo: resumen del plan vigente, generación del plan, replanificación, temas, intentos, candidatos, catálogo, parámetros y edición de los CSV de entrada (incluye `datos/verificaciones.csv`), además de la carga de fixtures de prueba. Cada ítem del plan muestra su `tipo` (`nuevo`, `repaso`, `simulacro`, `verificación`) y su `estado` (`hecho`/`pendiente`); los `avisos` del JSON y de stderr se destacan. Véase `web/README.md` para la guía de uso y la API.

## Cómo usar (inicio rápido)

Los archivos de entrada ya vienen incluidos en la raíz de `datos/` con un **perfil de prueba listo para usar**, así que puedes probar todo de inmediato sin configurar rutas.

### Requisitos
- SWI-Prolog instalado (`swipl --version`)
- Python 3 para la GUI web
- Conexión a internet solo la primera vez para bajar el catálogo de Codeforces

### 1. Bajar el catálogo de Codeforces
El catálogo no se versiona en el repo. Bajalo una vez:
```bash
curl -sSL "https://codeforces.com/api/problemset.problems" -o datos/catalogo.json
```

### 2. Ver el resumen del catálogo
```bash
swipl src/main.pl catalogo --catalogo datos/catalogo.json
```

### 3. Ver los intentos del perfil de prueba
```bash
swipl src/main.pl intentos --catalogo datos/catalogo.json --historial datos/historial.csv
```

### 4. Ver el estado de los temas
```bash
swipl src/main.pl temas \
  --catalogo datos/catalogo.json \
  --prerrequisitos datos/prerrequisitos.csv \
  --historial datos/historial.csv
```

### 5. Generar un plan de entrenamiento
```bash
swipl src/main.pl plan \
  --catalogo datos/catalogo.json \
  --prerrequisitos datos/prerrequisitos.csv \
  --historial datos/historial.csv \
  --disponibilidad datos/disponibilidad.csv \
  --hoy 2026-11-24 --dias 14 \
  --salida datos/plan.json
```
El nivel se deduce solo del historial. El plan queda guardado en `datos/plan.json`.

### 6. Probar la interfaz web (GUI)
```bash
python3 web/server.py --port 8791
# Abre http://127.0.0.1:8791
```
La GUI lee automáticamente los archivos de `datos/` (catálogo, prerrequisitos, historial, disponibilidad), así que no tienes que configurar rutas. Ve a la pantalla **Plan**, elige `hoy` y `días`, y genera.

---

## Crear tu propio perfil y dejarlo por defecto

Si quieres usar tus propios datos en lugar del perfil de prueba, solo tienes que editar los archivos que ya están en `datos/`:

| Archivo | Qué contiene | Cómo editarlo |
|---------|--------------|---------------|
| `datos/prerrequisitos.csv` | Relaciones tema → prerrequisito | Cabecera `tema,prerrequisito`; comentarios con `#` |
| `datos/historial.csv` | Historial de intentos | Cabecera `problema,fecha,minutos,ayuda,resuelto` |
| `datos/disponibilidad.csv` | Minutos disponibles por día | Cabecera `fecha,minutos` (una fila por día) |

Pasos:
1. Edita los CSV en `datos/` con tus propios datos.
2. Descarga el catálogo si no lo tienes: `curl -sSL "https://codeforces.com/api/problemset.problems" -o datos/catalogo.json`.
3. Ejecuta los subcomandos como se muestra arriba, o abre la GUI con `python3 web/server.py --port 8791`.

Si prefieres guardar varios perfiles en carpetas aparte (por ejemplo `datos/perfil_juan/`), solo tienes que pasar las rutas con los flags `--catalogo`, `--prerrequisitos`, `--historial`, `--disponibilidad` en la CLI, o cambiarlas en el panel **"Archivos de trabajo"** de la GUI.

---

## Comandos listos para copiar y pegar

Desde la raíz del proyecto:

```bash
# 1. Catálogo
curl -sSL "https://codeforces.com/api/problemset.problems" -o datos/catalogo.json

# 2. Resumen del catálogo
swipl src/main.pl catalogo --catalogo datos/catalogo.json

# 3. Intentos
swipl src/main.pl intentos --catalogo datos/catalogo.json --historial datos/historial.csv

# 4. Temas
swipl src/main.pl temas \
  --catalogo datos/catalogo.json \
  --prerrequisitos datos/prerrequisitos.csv \
  --historial datos/historial.csv

# 5. Plan de 14 días (nivel deducido del historial)
swipl src/main.pl plan \
  --catalogo datos/catalogo.json \
  --prerrequisitos datos/prerrequisitos.csv \
  --historial datos/historial.csv \
  --disponibilidad datos/disponibilidad.csv \
  --hoy 2026-11-24 --dias 14 \
  --salida datos/plan.json

# 6. Pruebas unitarias
swipl -q -g run_tests -t halt tests/all.pl

# 7. GUI web
python3 web/server.py --port 8791
# Abre http://127.0.0.1:8791
```

Cada subcomando escribe en `stderr` una línea que empieza por `error:` y termina con código `1` si algo falla.

## Límites conocidos

- Replanificación y días pasados (B19, D8): el `estado` de los días anteriores a `--hoy` se conserva tal cual y no se recalcula contra un historial nuevo. Si un intento nuevo marcaría un día pasado como `hecho`, el plan sigue reflejando el estado viejo de ese día. Es por diseño (los pasados son registro intacto, «tal cual»); no se corrige automáticamente al replanificar.
- Problemas sin temas rastreados (B8): un problema cuyo único tag es `*special` no tiene temas en el seguimiento de temas, entra al plan como `(sin_tema)` y su regla de prerrequisitos es vacuamente cierta. Se documenta solo el comportamiento conservador actual; no hay cambio de política.
- Arranque en frío (B11): con historial vacío, `sin_datos` no cuenta como prerrequisito cubierto, el pool de candidatos es amplio y los días finales pueden quedar vacíos sin aviso. Se documenta solo el comportamiento conservador actual; no hay cambio de política.
