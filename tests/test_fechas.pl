% Pruebas del issue F2-05: B6 (fechas imposibles), opción repetida y
% determinismo de los helpers de fecha. Sin mocks, sin red.
%
% Este fichero se ejecuta dentro de tests/all.pl, que ya carga src/ y
% config/ (incluido src/historial.pl, de donde salen bisiesto/1 y
% dia_valido_mes/3).
%
% Las pruebas de error llaman directamente a cmd_plan/1 y comprueban con
% plUnit throws/2 que lanza dato_invalido; ya no lanzan swipl como
% subproceso.
:- use_module(library(plunit)).
:- use_module(library(json)).

:- begin_tests(fechas).

% ---------------------------------------------------------------------------
% AC1: fecha imposible rechazada en el historial (B6)
% ---------------------------------------------------------------------------
% Cada fecha imposible del historial hace que cmd_plan/1 lance
% dato_invalido(_, _, fecha_inexistente(_)), con archivo y linea fisica.
test(fecha_imposible_rechazada_historial_02_31,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_historial('2026-02-31').
test(fecha_imposible_rechazada_historial_04_31,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_historial('2026-04-31').
test(fecha_imposible_rechazada_historial_13_01,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_historial('2026-13-01').
test(fecha_imposible_rechazada_historial_11_00,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_historial('2026-11-00').

fecha_mala_en_historial(BadFecha) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, HistPath, HistStream),
        (   format(HistStream, 'problema,fecha,minutos,ayuda,resuelto~n', []),
            format(HistStream, 'P1,~s,10,no,no~n', [BadFecha]),
            flush_output(HistStream),
            close(HistStream),
            cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                      '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                      '--historial', HistPath,
                      '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                      '--nivel', '1200',
                      '--hoy', '2026-11-23',
                      '--dias', '2'])
        ),
        (   catch(close(HistStream), _, true),
            (   exists_file(HistPath) -> delete_file(HistPath)
            ;   true
            )
        )).

% ---------------------------------------------------------------------------
% AC1: fecha imposible rechazada en la disponibilidad (B6)
% ---------------------------------------------------------------------------
test(fecha_imposible_rechazada_disponibilidad_02_31,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_disponibilidad('2026-02-31').
test(fecha_imposible_rechazada_disponibilidad_04_31,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_disponibilidad('2026-04-31').
test(fecha_imposible_rechazada_disponibilidad_13_01,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_disponibilidad('2026-13-01').
test(fecha_imposible_rechazada_disponibilidad_11_00,
     [throws(error(dato_invalido(_, _, fecha_inexistente(_)), _))]) :-
    fecha_mala_en_disponibilidad('2026-11-00').

fecha_mala_en_disponibilidad(BadFecha) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, DispPath, DispStream),
        (   format(DispStream, 'fecha,minutos~n', []),
            format(DispStream, '~s,60~n', [BadFecha]),
            flush_output(DispStream),
            close(DispStream),
            cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                      '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                      '--historial', 'tests/fixtures/historial_plan.csv',
                      '--disponibilidad', DispPath,
                      '--nivel', '1200',
                      '--hoy', '2026-11-23',
                      '--dias', '2'])
        ),
        (   catch(close(DispStream), _, true),
            (   exists_file(DispPath) -> delete_file(DispPath)
            ;   true
            )
        )).

% ---------------------------------------------------------------------------
% AC3: opción repetida en el CLI (--nivel N --nivel M): mensaje claro
% ---------------------------------------------------------------------------
test(opcion_repetida_error_claro,
     [throws(error(dato_invalido(argumentos, opcion_repetida('--nivel')), _))]) :-
    cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
              '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
              '--historial', 'tests/fixtures/historial_plan.csv',
              '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
              '--nivel', '1200',
              '--nivel', '999',
              '--hoy', '2026-11-23',
              '--dias', '2']).

% ---------------------------------------------------------------------------
% AC4: --hoy con fecha imposible rechazada desde el CLI (B6)
% ---------------------------------------------------------------------------
test(hoy_imposible_rechazado,
     [throws(error(dato_invalido(argumentos, hoy_no_es_fecha_iso('2026-02-31')), _))]) :-
    cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
              '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
              '--historial', 'tests/fixtures/historial_plan.csv',
              '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
              '--nivel', '1200',
              '--hoy', '2026-02-31',
              '--dias', '2']).

% ---------------------------------------------------------------------------
% AC2: determinismo de los helpers de fecha (bisiesto/dia_valido_mes)
% ---------------------------------------------------------------------------
test(suite_sin_warnings_determinismo) :-
    bisiesto(2024),
    dia_valido_mes(2024, 2, 29),
    \+ dia_valido_mes(2026, 2, 29),
    \+ bisiesto(2026).

:- end_tests(fechas).
