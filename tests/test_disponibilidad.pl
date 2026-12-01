% Pruebas unitarias del issue B4: disponibilidad.pl no acepta minutos
% negativos ni entradas no numericas; cualquier error escribe una linea
% 'error:' en stderr con archivo y linea y termina con codigo 1, sin
% excepciones crudas. Contrato alineado con src/historial.pl (validar_minutos).
:- use_module(library(plunit)).
:- begin_tests(disponibilidad, [cleanup(limpiar_temporales_disp)]).

% Archivos temporales propios de esta suite; se borran al terminar.
:- dynamic tmp_disp/1.

limpiar_temporales_disp :-
    (   tmp_disp(F), retract(tmp_disp(F)), delete_file(F), fail
    ;   true
    ).

registrar_tmp_disp(F) :- assertz(tmp_disp(F)).

% Crea un archivo de disponibilidad temporal con cabecera y una linea de
% datos; devuelve su ruta.
tmp_disp_csv(Linea, Path) :-
    tmp_file_stream(utf8, Path, Out),
    registrar_tmp_disp(Path),
    format(Out, 'fecha,minutos~n', []),
    format(Out, '~s~n', [Linea]),
    close(Out).

% Ejecuta el subcomando plan sobre un archivo de disponibilidad temporal y
% devuelve codigo, stdout y stderr (un solo dia para no exigir el rango entero).
plan_con_disp(Path, Código, Salida, Error) :-
    atom_concat('swipl -q src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad ', Path, Cmd1),
    atom_concat(Cmd1, ' --nivel 1200 --hoy 2026-11-23 --dias 1', Cmd),
    ejecutar_plan_cli(Cmd, Código, Salida, Error).

% Ejecuta Cmd como comando de shell y devuelve Código, stdout y stderr. Los
% archivos de salida son temporales y se borran siempre (setup_call_cleanup).
ejecutar_plan_cli(Cmd, Código, Salida, Error) :-
    setup_call_cleanup(
        ( tmp_file_stream(utf8, SalidaF, OS), close(OS),
          tmp_file_stream(utf8, ErrorF, OE), close(OE) ),
        ( atom_concat(Cmd, ' > ', T1),
          atom_concat(T1, SalidaF, T2),
          atom_concat(T2, ' 2> ', T3),
          atom_concat(T3, ErrorF, Completo),
          shell(Completo, Código),
          leer_archivo_plain(SalidaF, Salida),
          leer_archivo_plain(ErrorF, Error) ),
        ( delete_file(SalidaF), delete_file(ErrorF) )).

% Lee todo el contenido de un archivo.
leer_archivo_plain(F, Texto) :-
    exists_file(F),
    open(F, read, In),
    read_string(In, _, Texto),
    close(In).

% ---- minutos validos (cero y positivos) se leen sin error ----
test(minutos_cero_es_valido) :-
    tmp_disp_csv('2026-11-23,0', Path),
    leer_disponibilidad(Path, D),
    assertion(member('2026-11-23'-0, D)).

test(minutos_positivo_es_valido) :-
    tmp_disp_csv('2026-11-23,45', Path),
    leer_disponibilidad(Path, D),
    assertion(member('2026-11-23'-45, D)).

% ---- minutos negativos: rechazo con 'error:' en stderr y salida 1 ----
test(minutos_negativos_rechazados_con_error_y_salida_1) :-
    Casos = ['-50', '-1', '-000', '-5'],
    maplist(minuto_negativo_rechazado, Casos).

minuto_negativo_rechazado(MinStr) :-
    atom_concat('2026-11-23,', MinStr, Linea),
    tmp_disp_csv(Linea, Path),
    plan_con_disp(Path, Código, _Salida, Error),
    assertion(Código =:= 1),
    (   sub_string(Error, _, _, _, 'error:') -> true ; assertion(false) ),
    (   sub_string(Error, _, _, _, 'ERROR:') -> assertion(false) ; true ).

% ---- entradas no numericas: rechazo con 'error:' en stderr y salida 1 ----
test(minutos_no_numericos_rechazados_con_error_y_salida_1) :-
    Casos = ['abc', '12x', ' 5', '+5', '3.5', '-'],
    maplist(minuto_no_numerico_rechazado, Casos).

minuto_no_numerico_rechazado(MinStr) :-
    atom_concat('2026-11-23,', MinStr, Linea),
    tmp_disp_csv(Linea, Path),
    plan_con_disp(Path, Código, _Salida, Error),
    assertion(Código =:= 1),
    (   sub_string(Error, _, _, _, 'error:') -> true ; assertion(false) ),
    (   sub_string(Error, _, _, _, 'ERROR:') -> assertion(false) ; true ).

:- end_tests(disponibilidad).
