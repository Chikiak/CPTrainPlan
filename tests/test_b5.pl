% Pruebas del issue B5: las cabeceras CSV deben aceptarse tras comentarios
% o líneas en blanco iniciales en disponibilidad e historial.
% Arquitectura TDD: pruebas primero, luego el cambio mínimo inspirado en
% HeaderSeen de prerrequisitos.pl.
:- use_module(library(plunit)).
:- begin_tests(b5, [cleanup(limpiar_temporales)]).

:- dynamic tmp_archivo/1.

limpiar_temporales :-
    (   tmp_archivo(F), retract(tmp_archivo(F)), delete_file(F), fail
    ;   true
    ).

registrar_tmp(F) :- assertz(tmp_archivo(F)).

% Escribe Líneas (lista de strings) en un archivo temporal y devuelve su ruta.
tmp_csv(F, Líneas) :-
    tmp_file_stream(utf8, F, Out),
    registrar_tmp(F),
    maplist(escribir_linea(Out), Líneas),
    close(Out).

escribir_linea(Out, Línea) :- format(Out, '~s~n', [Línea]).

% Lee todo el contenido de un archivo temporal en una cadena.
leer_archivo(F, Texto) :-
    open(F, read, In),
    read_string(In, _, Texto),
    close(In).

% Ruta base del CLI de plan (sin --disponibilidad).
plan_base(Cmd) :-
    atomic_list_concat([
        'swipl -q src/main.pl plan --nivel 1 --hoy 2026-11-20 --dias 1',
        ' --catalogo tests/fixtures/catalogo_mini.json',
        ' --prerrequisitos tests/fixtures/prerrequisitos_mini.csv',
        ' --historial tests/fixtures/historial_casos.csv',
        ' --resueltos tests/fixtures/resueltos_mini.txt'
    ], Cmd).

% ---- Disponibilidad: cabecera válida en la primera línea significativa ----
test(disp_cabecera_despues_de_comentario_y_blanco) :-
    Líneas = ['# comentario inicial', '', 'fecha,minutos', '2026-11-20,30', '2026-11-21,45'],
    tmp_csv(F, Líneas),
    leer_disponibilidad(F, D),
    assertion(member('2026-11-20'-30, D)),
    assertion(member('2026-11-21'-45, D)),
    length(D, 2).

test(disp_cabecera_en_linea_1_sin_prefijos) :-
    Líneas = ['fecha,minutos', '2026-11-20,30'],
    tmp_csv(F, Líneas),
    leer_disponibilidad(F, D),
    assertion(member('2026-11-20'-30, D)),
    length(D, 1).

test(disp_fecha_no_iso_mantiene_linea_fisica_real) :-
    Líneas = ['# c1', '# c2', '', 'fecha,minutos', 'no-fecha,30'],
    tmp_csv(F, Líneas),
    plan_base(Base),
    tmp_file_stream(utf8, Ef, OE), close(OE),
    registrar_tmp(Ef),
    atomic_list_concat([Base, ' --disponibilidad ', F, ' 2>', Ef], Completo),
    shell(Completo, Código),
    assertion(Código = 1),
    leer_archivo(Ef, Err),
    ( sub_string(Err, _, _, _, 'línea 5') -> true ; assertion(false) ).

test(disp_sin_cabecera_se_rechaza) :-
    Líneas = ['2026-11-20,30'],
    tmp_csv(F, Líneas),
    plan_base(Base),
    tmp_file_stream(utf8, Ef, OE), close(OE),
    registrar_tmp(Ef),
    atomic_list_concat([Base, ' --disponibilidad ', F, ' 2>', Ef], Completo),
    shell(Completo, Código),
    assertion(Código = 1),
    leer_archivo(Ef, Err),
    ( sub_string(Err, _, _, _, 'cabecera de disponibilidad invalida') -> true ; assertion(false) ).

% ---- Historial: cabecera válida en la primera línea significativa ----
test(hist_cabecera_despues_de_comentario_y_blanco) :-
    Líneas = ['# comentario', '', 'problema,fecha,minutos,ayuda,resuelto', '1850A,2026-11-20,15,no,si'],
    tmp_csv(F, Líneas),
    leer_historial(F, Intentos),
    assertion(length(Intentos, 1)),
    (   member(I, Intentos), intento_problema(I, '1850A') -> true
    ;   assertion(false)
    ).

test(hist_cabecera_en_linea_1_sin_prefijos) :-
    Líneas = ['problema,fecha,minutos,ayuda,resuelto', '1850A,2026-11-20,15,no,si'],
    tmp_csv(F, Líneas),
    leer_historial(F, Intentos),
    assertion(length(Intentos, 1)).

test(hist_sin_cabecera_se_rechaza) :-
    Líneas = ['1850A,2026-11-20,15,no,si'],
    tmp_csv(F, Líneas),
    tmp_file_stream(utf8, Ef, OE), close(OE),
    registrar_tmp(Ef),
    atomic_list_concat([
        'swipl -q src/main.pl intentos --catalogo tests/fixtures/catalogo_mini.json --historial ',
        F, ' 2>', Ef
    ], Completo),
    shell(Completo, Código),
    assertion(Código = 1),
    leer_archivo(Ef, Err),
    ( sub_string(Err, _, _, _, 'cabecera de historial invalida') -> true ; assertion(false) ).

% ---- F4: EOF sin cabecera / fichero vacío ----
test(disp_fichero_vacio_sin_cabecera_se_rechaza) :-
    tmp_file_stream(utf8, F, Out), close(Out),
    registrar_tmp(F),
    tmp_file_stream(utf8, Ef, OE), close(OE),
    registrar_tmp(Ef),
    plan_base(Base),
    atomic_list_concat([Base, ' --disponibilidad ', F, ' 2>', Ef], Completo),
    shell(Completo, Código),
    assertion(Código = 1),
    leer_archivo(Ef, Err),
    ( sub_string(Err, _, _, _, 'cabecera de disponibilidad faltante') -> true ; assertion(false) ),
    delete_file(Ef).

test(hist_fichero_vacio_sin_cabecera_se_rechaza) :-
    tmp_file_stream(utf8, F, Out), close(Out),
    registrar_tmp(F),
    tmp_file_stream(utf8, Ef, OE), close(OE),
    registrar_tmp(Ef),
    atomic_list_concat([
        'swipl -q src/main.pl intentos --catalogo tests/fixtures/catalogo_mini.json --historial ',
        F, ' 2>', Ef
    ], Completo),
    shell(Completo, Código),
    assertion(Código = 1),
    leer_archivo(Ef, Err),
    ( sub_string(Err, _, _, _, 'cabecera de historial faltante') -> true ; assertion(false) ),
    delete_file(Ef).

:- end_tests(b5).
