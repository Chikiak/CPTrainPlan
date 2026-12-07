% Pruebas del issue F2-05: B6 (fechas imposibles), opci�n repetida y
% determinismo de los helpers de fecha. Sin mocks, sin red.
:- use_module(library(plunit)).
:- consult('../src/historial.pl').
:- consult('../src/disponibilidad.pl').

:- begin_tests(fechas).

% Escribe un CSV de historial con una fecha imposible en la primera fila de datos.
bad_hist_csv(Path, BadFecha) :-
    open(Path, write, Out),
    format(Out, 'problema,fecha,minutos,ayuda,resuelto~n', []),
    format(Out, 'P1,~s,10,no,no~n', [BadFecha]),
    close(Out).

% Escribe un CSV de disponibilidad con una fecha imposible.
bad_disp_csv(Path, BadFecha) :-
    open(Path, write, Out),
    format(Out, 'fecha,minutos~n', []),
    format(Out, '~s,60~n', [BadFecha]),
    close(Out).

% Ejecuta 'plan' con un historial malo; espera c�digo de salida 1.
plan_con_historial_malo(BadFecha) :-
    once(tmp_file(hist_bad, HistBad)),
    bad_hist_csv(HistBad, BadFecha),
    once(tmp_file(salida, Salida)),
    format(atom(Comando),
      'swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial ~s --disponibilidad tests/fixtures/disponibilidad_plan.csv --nivel 1200 --hoy 2026-11-23 --dias 2 --salida ~s',
      [HistBad, Salida]),
    setup_call_cleanup(
        true,
        shell(Comando, Code),
        true
    ),
    Code =:= 1,
    !.

% Ejecuta 'plan' con un disponibilidad malo; espera c�digo de salida 1.
plan_con_disponibilidad_malo(BadFecha) :-
    once(tmp_file(disp_bad, DispBad)),
    bad_disp_csv(DispBad, BadFecha),
    once(tmp_file(salida, Salida)),
    format(atom(Comando),
      'swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad ~s --nivel 1200 --hoy 2026-11-23 --dias 2 --salida ~s',
      [DispBad, Salida]),
    setup_call_cleanup(
        true,
        shell(Comando, Code),
        true
    ),
    Code =:= 1,
    !.

% ---- AC1: fecha imposible rechazada en el historial ----
test(fecha_imposible_rechazada_historial) :-
    plan_con_historial_malo('2026-02-31').

% ---- AC1: fecha imposible rechazada en la disponibilidad ----
test(fecha_imposible_rechazada_disponibilidad) :-
    plan_con_disponibilidad_malo('2026-04-31').

% ---- AC3: opci�n repetida en CLI --nivel N --nivel M ----
test(opcion_repetida_error_claro) :-
    once(tmp_file(salida, Salida)),
    format(atom(Comando),
      'swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --nivel 1200 --nivel 999 --hoy 2026-11-23 --dias 2 --salida ~s',
      [Salida]),
    setup_call_cleanup(
        true,
        shell(Comando, Code),
        true
    ),
    Code =:= 1,
    !.

% ---- AC2: determinismo de los helpers de fecha (bisiesto/dia_valido_mes) ----
test(suite_sin_warnings_determinismo) :-
    bisiesto(2024),
    dia_valido_mes(2024, 2, 29),
    \+ dia_valido_mes(2026, 2, 29),
    \+ bisiesto(2026).

:- end_tests(fechas).
