:- encoding(utf8).
% Tabla de parámetros del proyecto CPTrainPlan.
% Cada fila es editable y es usada por los issues que la crean.
% F0-01 crea la tabla limite_tiempo.
% Filas: rating_min, rating_max, minutos. La última fila no tiene tope superior (inf).

limite_tiempo(0, 1000, 20).       % hasta 1000 -> 20
limite_tiempo(1001, 1399, 30).    % 1001-1399 -> 30
limite_tiempo(1400, 1699, 45).    % 1400-1699 -> 45
limite_tiempo(1700, 1999, 60).    % 1700-1999 -> 60
limite_tiempo(2000, inf, 90).     % desde 2000 sin tope -> 90

% F0-03: estados de tema y prerrequisitos.
% ventana_estado: últimos N intentos del tema que se miran.
ventana_estado(5).
% debil_min_intentos: intentos mínimos para considerar débil.
debil_min_intentos(2).
% debil_pct_fallos: porcentaje de fallos en la ventana para ser débil.
debil_pct_fallos(50).
% dominado_min_intentos: intentos mínimos para considerar dominado.
dominado_min_intentos(5).
% dominado_max_fallos: fallos máximos en la ventana para ser dominado.
dominado_max_fallos(1).
% temas_ignorados: tags que no generan estado de tema (cadenas, como en el JSON).
temas_ignorados("implementation").
temas_ignorados("*special").
temas_ignorados("interactive").
temas_ignorados("communication").

% F0-04: banda de nivel y seleccion acotada de candidatos.
banda_nivel_min(100).
banda_nivel_max(200).
tope_por_tema(5).
tope_total_candidatos(200).

% F0-05: plan de N días.
% dias_por_defecto: número de días del plan cuando --dias no se indica.
dias_por_defecto(14).

% F1-01: nivel deducido del historial.
% nivel_inicial: rating aproximado declarado por el usuario; se usa de fallback
% cuando el historial tiene menos de 5 aciertos nuevos.
nivel_inicial(1200).

% F1-02: pesos de preferencia editables (orden de importancia: debil > banda > progresiva > variedad).
peso_debil(40).
peso_banda(30).
peso_progresiva(20).
peso_variedad(10).

% F2-02: cupo diario de repasos (% de la disponibilidad del día).
% Valor inicial 40: los repasos de un día no superan el 40 % de su disponibilidad.
% Editable sin tocar src/ (RNF-3): se lee desde el archivo de parámetros en uso.
repaso_pct_max(40).

% F3-01: simulacro de concurso (frecuencia, tamaño y banda alrededor de nivel).
simulacro_cada_dias(7).
simulacro_problemas(3).
simulacro_banda_min(100).
simulacro_banda_max(100).

% F3-02: verificación de dominio (frecuencia, porcentaje de X y racha de recuperación).
verificacion_cada_dias(7).
verificacion_pct_x(70).
verificacion_racha(2).

objetivo_dificultad_delta(150).
nivel_min_aciertos(5).
nivel_ventana(10).
