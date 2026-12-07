# CPTrainPlan

Proyecto de Programación Declarativa: una aplicación que crea planes de entrenamiento de programación competitiva a partir de un perfil que se va actualizando (historial de intentos y disponibilidad) y de un catálogo de problemas de Codeforces con sus etiquetas y dificultad. El catálogo guarda solo metadatos y enlaces, no los enunciados.

El núcleo está en Prolog (SWI-Prolog, con CLP(FD)) y funciona sin conexión una vez descargado el catálogo.

## Documentos

- `PROYECTO_BASE.md`: ideas y requisitos del proyecto base.
- `MEJORAS.md`: ideas para después de terminar el base.
- `plan/MASTER.md`: plan de implementación por fases.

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
  `swipl src/main.pl candidatos --catalogo <archivo> --prerrequisitos <archivo> --historial <archivo> --nivel <nivel> [--parametros <archivo>]`
- Subcomando `plan`: genera un plan de N días válido con restricciones CLP(FD):
  `swipl src/main.pl plan --catalogo <archivo> --prerrequisitos <archivo> --historial <archivo> --disponibilidad <archivo> [--nivel <nivel>] --hoy <fecha> [--dias <N>] [--parametros <archivo>] [--salida <archivo>]`
  `--nivel` es opcional: si se omite, se deduce del historial (mediana de aciertos nuevos o `nivel_inicial`, F1-01). La salida incluye el campo `tipo` (`nuevo` o `repaso` según el día) y respeta `repaso_pct_max` de `config/parametros.pl` (cupo máximo de minutos de repaso por día; las filas de repaso que lo superan se dejan de asignar).

> `datos/catalogo.json` no se versiona en el repo (está en `.gitignore`). Si lo necesitas, descárgalo manualmente cuando haya conexión, por ejemplo:
> `curl -sSL https://codeforces.com/api/problemset.problems -o datos/catalogo.json`
> No se añade ningún script de descarga al repositorio.

## Cómo usar

1. Descarga `datos/catalogo.json` desde la API de Codeforces:
   `https://codeforces.com/api/problemset.problems`
2. Edita `datos/prerrequisitos.csv` con las relaciones tema → prerrequisito (cabecera: `tema,prerrequisito`; comentarios con `#`).
3. Anota intentos en `datos/historial.csv` con las cinco columnas: `problema,fecha,minutos,ayuda,resuelto`.
4. Declara `datos/disponibilidad.csv` con las columnas `fecha,minutos` (una por día del plan).
5. Ejecuta el plan:
   `swipl src/main.pl plan [--nivel <nivel>] --hoy <fecha> [--dias <N>] [--salida <archivo.json>]`
