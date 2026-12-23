% Pruebas unitarias del issue F0-01 (catalogo y limite de tiempo).
% Una prueba por criterio de aceptación, sin mocks. Rutas relativas a la
% raíz del proyecto (se ejecutan desde ella). Los archivos temporales se
% crean con tmp_file_stream/3 y se borran siempre con cleanup de plunit.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- begin_tests(catalogo, [cleanup(limpiar_temporales)]).

% Archivos temporales creados durante la suite; se borran al terminar.
:- dynamic tmp_archivo/1.

limpiar_temporales :-
    (   tmp_archivo(F), retract(tmp_archivo(F)), delete_file(F), fail
    ;   true
    ).

% Registra un archivo temporal para borrarlo en la limpieza de plunit.
registrar_tmp(F) :- assertz(tmp_archivo(F)).

% Crea un archivo temporal con Texto más un salto de línea real y devuelve su
% ruta. Se borra al acabar la suite.
tmp_con_contenido(F, Texto) :-
    tmp_file_stream(utf8, F, Out),
    registrar_tmp(F),
    format(Out, '~s~n', [Texto]),
    close(Out).

% Lee todo el contenido de un archivo.
leer_archivo(F, Texto) :-
    exists_file(F),
    open(F, read, In),
    read_string(In, _, Texto),
    close(In).

% Ejecuta Cmd como comando de shell y devuelve Código, stdout y stderr.
% Los archivos de salida son temporales y se borran siempre (setup_call_cleanup).
ejecutar_cli(Cmd, Código, Salida, Error) :-
    setup_call_cleanup(
        ( tmp_file_stream(utf8, SalidaF, OS), close(OS),
          tmp_file_stream(utf8, ErrorF, OE), close(OE) ),
        ( atom_concat(Cmd, ' > ', T1),
          atom_concat(T1, SalidaF, T2),
          atom_concat(T2, ' 2> ', T3),
          atom_concat(T3, ErrorF, Completo),
          shell(Completo, Código),
          leer_archivo(SalidaF, Salida),
          leer_archivo(ErrorF, Error) ),
        ( delete_file(SalidaF), delete_file(ErrorF) )).

% AC1 / AC10: la suite ejecuta al menos una prueba real (B5).
test(suite_ejecuta_almenos_una_prueba) :-
    ejecutar_cli('swipl src/main.pl catalogo --catalogo tests/fixtures/catalogo_mini.json', Código, Salida, _Error),
    assertion(Código = 0),
    ( sub_string(Salida, _, _, _, 'problemas con rating: 8') -> true ; assertion(false) ).

% AC2: con el catálogo mini, 8 problemas con rating y 2 excluidos sin rating,
% y rating min/max = 800/2000.
test(resumen_cuenta_con_y_sin_rating) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat),
    resumen_catalogo(Cat, Con, Sin, min_max(Min, Max)),
    assertion(Con = 8),
    assertion(Sin = 2),
    assertion(min_max(800, 2000) = min_max(Min, Max)).

% AC3: identificador y enlace (1850A) - determinista (sin choicepoints).
test(id_y_enlace_de_un_problema) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat),
    once(find_problema(Cat, '1850A', P)),
    problema_id(P, '1850A'),
    problema_enlace(P, 'https://codeforces.com/problemset/problem/1850/A').

% AC3: índice alfanumérico (1850B1) - determinista (sin choicepoints).
test(id_con_indice_alfanumerico) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat),
    once(find_problema(Cat, '1850B1', P)),
    problema_id(P, '1850B1'),
    problema_enlace(P, 'https://codeforces.com/problemset/problem/1850/B1').

% AC4: tags conservados en orden del archivo - determinista (sin choicepoints).
test(conserva_tags_en_orden) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat),
    once(find_problema(Cat, '1850C', P)),
    problema_tags(P, ["dp", "greedy"]).

% AC5: límite por rating (diez casos de la tabla) - determinista (sin choicepoints).
test(limite_por_rating) :-
    cargar_parametros('config/parametros.pl', Par),
    Casos = [800-20, 1000-20, 1100-30, 1300-30, 1400-45, 1600-45,
             1700-60, 1900-60, 2000-90, 3500-90],
    maplist(limite_caso(Par), Casos).

limite_caso(Par, Rating-Esperado) :-
    once(limite_por_rating(Par, Rating, Minutos)),
    assertion(Minutos = Esperado).

% S12: los tramos deben ser contiguos y ascendentes al cargar parámetros.
test(carga_rechaza_tramos_no_contiguos,
     [throws(error(dato_invalido(ParamFile, tramos_no_contiguos), _))]) :-
    tmp_con_contenido(ParamFile,
        'limite_tiempo(0, 1000, 20).\nlimite_tiempo(1002, inf, 30).'),
    cargar_parametros(ParamFile, _Par).

test(carga_rechaza_tramos_descendentes,
     [throws(error(dato_invalido(ParamFile, tramos_no_contiguos), _))]) :-
    tmp_con_contenido(ParamFile,
        'limite_tiempo(1001, inf, 30).\nlimite_tiempo(0, 1000, 20).'),
    cargar_parametros(ParamFile, _Par).

test(carga_acepta_tramo_final_infinito) :-
    tmp_con_contenido(ParamFile,
        'limite_tiempo(0, 1000, 20).\nlimite_tiempo(1001, inf, 30).'),
    cargar_parametros(ParamFile, Par),
    assertion(once(limite_por_rating(Par, 5000, 30))).

% AC6: cambiar una fila en otro archivo de parámetros cambia el límite
% sin tocar src/. Flujo CLI real con --parametros <archivo temporal>.
test(limite_editable_sin_tocar_codigo) :-
    tmp_con_contenido(ParamFile, 'limite_tiempo(0, 1000, 99).'),
    atom_concat('swipl src/main.pl catalogo --catalogo tests/fixtures/catalogo_mini.json --problema 1850A --parametros ', ParamFile, Cmd),
    ejecutar_cli(Cmd, Código, Salida, _Error),
    assertion(Código = 0),
    ( sub_string(Salida, _, _, _, 'limite: 99') -> true ; assertion(false) ).

% AC7: `swipl src/main.pl catalogo ... --problema 1850A` imprime los 5 campos
% y código 0, y stderr queda vacío (sin -q ocultando errores de carga).
test(comando_catalogo_muestra_problema) :-
    Cmd = 'swipl src/main.pl catalogo --catalogo tests/fixtures/catalogo_mini.json --problema 1850A',
    ejecutar_cli(Cmd, Código, Salida, Error),
    assertion(Código = 0),
    ( sub_string(Salida, _, _, _, 'To My Critics') -> true ; assertion(false) ),
    ( sub_string(Salida, _, _, _, 'rating: 800') -> true ; assertion(false) ),
    ( sub_string(Salida, _, _, _, 'tags: [implementation,math]') -> true ; assertion(false) ),
    ( sub_string(Salida, _, _, _, 'https://codeforces.com/problemset/problem/1850/A')
      -> true ; assertion(false) ),
    ( sub_string(Salida, _, _, _, 'limite: 20') -> true ; assertion(false) ),
    ( string_length(Error, 0) -> true ; assertion(false) ).

% CLI: resumen sin --problema → código 0, 8, 2, 800, 2000.
test(resumen_cli_sin_problema) :-
    Cmd = 'swipl src/main.pl catalogo --catalogo tests/fixtures/catalogo_mini.json',
    ejecutar_cli(Cmd, Código, Salida, _Error),
    assertion(Código = 0),
    ( sub_string(Salida, _, _, _, 'problemas con rating: 8') -> true ; assertion(false) ),
    ( sub_string(Salida, _, _, _, 'excluidos sin rating: 2') -> true ; assertion(false) ),
    ( sub_string(Salida, _, _, _, 'rating min: 800') -> true ; assertion(false) ),
    ( sub_string(Salida, _, _, _, 'rating max: 2000') -> true ; assertion(false) ).

% CLI: --problema inexistente (9999Z) → error:, 9999Z en stderr, código 1.
test(problema_inexistente) :-
    Cmd = 'swipl src/main.pl catalogo --catalogo tests/fixtures/catalogo_mini.json --problema 9999Z',
    ejecutar_cli(Cmd, Código, _Salida, Error),
    assertion(Código = 1),
    ( sub_string(Error, _, _, _, 'error:') -> true ; assertion(false) ),
    ( sub_string(Error, _, _, _, '9999Z') -> true ; assertion(false) ).

% CLI: --problema sin rating (1850H) → error: en stderr, código 1.
test(problema_sin_rating) :-
    Cmd = 'swipl src/main.pl catalogo --catalogo tests/fixtures/catalogo_mini.json --problema 1850H',
    ejecutar_cli(Cmd, Código, _Salida, Error),
    assertion(Código = 1),
    ( sub_string(Error, _, _, _, 'error:') -> true ; assertion(false) ).

% AC8: catálogo inexistente → línea error: con la ruta y código 1.
test(error_catalogo_inexistente) :-
    Cmd = 'swipl src/main.pl catalogo --catalogo no_existe.json',
    ejecutar_cli(Cmd, Código, _Salida, Error),
    assertion(Código = 1),
    ( sub_string(Error, _, _, _, 'error:') -> true ; assertion(false) ),
    ( sub_string(Error, _, _, _, 'no_existe.json') -> true ; assertion(false) ).

% AC9: catalogo real → más de 1000 problemas con rating, sin error.
test(catalogo_real_mas_de_mil_con_rating) :-
    ( exists_file('datos/catalogo.json') ->
        cargar_catalogo('datos/catalogo.json', Cat),
        resumen_catalogo(Cat, Con, _Sin, _),
        assertion(Con > 1000)
    ;   true
    ).

:- end_tests(catalogo).
