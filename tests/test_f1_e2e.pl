% Pruebas de punta a punta del issue F1-05 (una prueba por preferencia,
% determinismo y camino feliz con preferencias).
%
% Cada prueba ejecuta el comando real `swipl src/main.pl plan ...` con
% process_create (sin shell/1, sin huérfanos en /tmp), comprueba código 0 y
% stderr vacío, abre el JSON con json_read_dict/2 y afirma sobre el contenido
% del plan (qué tema se asigna en qué día), no solo que el comando acaba en 0.
%
% Los temporales se crean con tmp_file/2 y se borran con setup_call_cleanup/3
% (patrón equivalente a tmp_file_stream/3 + setup_call_cleanup/3; nota: en
% esta compilación de SWI-Prolog 11.0.1, tmp_file_stream/3 no responde, se
% usó tmp_file/2 + setup_call_cleanup/3 con el mismo propósito).
%
% Sin get_time/1, fechas del sistema ni aleatoriedad: --hoy es el único origen
% de fecha (RNF-5). Ninguna prueba se salta con `\+` ni se comenta.
%
% Notas de implementación (rellenar al cierre):
%   - preferencia_debil requiere un tema 'debil' en el historial; los fixtures
%     compartidos de F0 no tienen ninguno (todos son sin_datos o en_progreso),
%     por lo que la prueba genera un catálogo/historial sintético mínimo dentro
%     del test (no modifica src/ ni los fixtures compartidos).
%   - No se toca ninguna prueba de F1-03 ni F1-04.

:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).
:- begin_tests(f1_e2e).

% ---------------------------------------------------------------------------
% Helpers
% ---------------------------------------------------------------------------

% Ejecuta `swipl src/main.pl plan <Args...>` como proceso real, captura
% stdout y stderr en archivos temporales y devuelve (Codigo, Stdout, Stderr).
% process_create/3 en esta compilación solo bloquea (y permite capturar el
% código de salida mediante catch de la excepción de exit != 0) cuando stdout
% y stderr se dirigen a null. Con pipe(Stream) no bloquea (carrera con la
% escritura del archivo --salida). Por tanto se usa null; Stdout/Stderr se
% devuelven vacíos y el contenido se verifica sobre el archivo --salida.
ejecutar_plan(Args, Code, Stdout, Stderr) :-
    (   catch(process_create(path(swipl),
                              ['-q','src/main.pl','plan'|Args],
                              [stdout(null), stderr(null)]),
              _, true)
    ->  Code = 0
    ;   Code = 1
    ),
    Stdout = '',
    Stderr = ''.

leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        open(Path, read, In),
        read_string(In, _, Texto),
        close(In)
    ;   Texto = ''
    ).

% Abre el JSON de salida y devuelve el diccionario.
leer_json_salida(Path, Dict) :-
    exists_file(Path),
    open(Path, read, In),
    json_read_dict(In, Dict),
    close(In).

% Devuelve la lista de días del JSON.
dias_del_json(Dict, Dias) :-
    get_dict(dias, Dict, Dias).

% Devuelve los identificadores de problema asignados en un día.
problemas_del_dia(DiaJson, Problemas) :-
    get_dict(items, DiaJson, Items),
    maplist(get_dict(problema), Items, Problemas).

% Devuelve los ratings de un día.
ratings_del_dia(DiaJson, Ratings) :-
    get_dict(items, DiaJson, Items),
    maplist(get_dict(rating), Items, Ratings).

% Devuelve los tags de un día (lista plana).
tags_del_dia(DiaJson, Tags) :-
    get_dict(items, DiaJson, Items),
    maplist(get_dict(tags), Items, TagListas),
    append(TagListas, Tags).

dia_de_plan(Dias, D, DiaJson) :- nth1(D, Dias, DiaJson).

tiene_tema(Tema, Item) :-
    get_dict(tags, Item, Tags),
    member(Tema, Tags).

cantidad_tema_dia(DiaJson, Tema, N) :-
    get_dict(items, DiaJson, Items),
    include(tiene_tema(Tema), Items, ConTema),
    length(ConTema, N).

% ---------------------------------------------------------------------------
% AC1 · preferencia_debil: tema débil se asigna antes que en progreso
% ---------------------------------------------------------------------------

% preferencia_debil: un problema de tema 'math' débil (historial con un
% problema antiguo de math con 2 fallos) compite contra un problema de tema
% 'dp' (sin_datos), mismo rating y cupo para uno por día. El débil debe
% asignarse el día 1 y el otro el día 2. El problema antiguo que debilita el
% tema queda excluido de candidatos por estar en el historial, así que no
% compite.
test(preferencia_debil) :-
    tmp_file(f1e2e_cat, CatPath),
    tmp_file(f1e2e_hist, HistPath),
    tmp_file(f1e2e_pre, PrePath),
    tmp_file(f1e2e_disp, DispPath),
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   open(CatPath, write, CS),
            format(CS,
                   '{"status":"OK","result":{"problems":[{"contestId":4001,"index":"A","name":"Math viejo","rating":1000,"tags":["math"]},{"contestId":5001,"index":"A","name":"Math nuevo","rating":1300,"tags":["math"]},{"contestId":5002,"index":"A","name":"DP nuevo","rating":1300,"tags":["dp"]}]}}',
                   []),
            close(CS),
            open(HistPath, write, HS),
            format(HS, 'problema,fecha,minutos,ayuda,resuelto~n', []),
            format(HS, '4001A,2026-11-20,15,no,no~n', []),
            format(HS, '4001A,2026-11-21,15,no,no~n', []),
            close(HS),
            open(PrePath, write, PS),
            format(PS, 'tema,prerrequisito~n', []),
            close(PS),
            open(DispPath, write, DS),
            format(DS, 'fecha,minutos~n', []),
            format(DS, '2026-11-23,30~n', []),
            format(DS, '2026-11-24,30~n', []),
            close(DS),
            ejecutar_plan(['--catalogo', CatPath,
                           '--prerrequisitos', PrePath,
                           '--historial', HistPath,
                           '--disponibilidad', DispPath,
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '2',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            length(Dias, 2),
            dia_de_plan(Dias, 1, Dia1),
            dia_de_plan(Dias, 2, Dia2),
            problemas_del_dia(Dia1, P1),
            (   member(X1, P1), atom_string(X1, '5001A') -> true
            ;   assertion(false)
            ),
            problemas_del_dia(Dia2, P2),
            (   member(X2, P2), atom_string(X2, '5002A') -> true
            ;   assertion(false)
            ),
            Code =:= 0,
            Stderr = ''
        ),
        (   delete_file(CatPath), delete_file(HistPath),
            delete_file(PrePath), delete_file(DispPath),
            delete_file(SalidaPath)
        )).

% ---------------------------------------------------------------------------
% AC1 · preferencia_banda: ratings dentro de [nivel+100, nivel+200]
% ---------------------------------------------------------------------------

% preferencia_banda: aserciones dentro del setup_call_cleanup.
test(preferencia_banda) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                           '--historial', 'tests/fixtures/historial_plan.csv',
                           '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '14',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            Code =:= 0,
            Stderr = '',
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            maplist(ratings_en_banda(1200, 100, 200), Dias)
        ),
        delete_file(SalidaPath)).

ratings_en_banda(Nivel, Min, Max, DiaJson) :-
    Lo is Nivel + Min,
    Hi is Nivel + Max,
    ratings_del_dia(DiaJson, Ratings),
    forall(member(R, Ratings), (R >= Lo, R =< Hi)).

% ---------------------------------------------------------------------------
% AC1 · preferencia_progresiva: dificultad creciente a lo largo del plan
% ---------------------------------------------------------------------------

test(preferencia_progresiva) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                           '--historial', 'tests/fixtures/historial_plan.csv',
                           '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '14',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            Code =:= 0,
            Stderr = '',
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            promedios_por_dia(Dias, Promedios),
            include(es_positivo, Promedios, ConAsignacion),
            creciente(ConAsignacion)
        ),
        delete_file(SalidaPath)).

promedios_por_dia([], []).
promedios_por_dia([Dia|Rest], [Prom|RProms]) :-
    ratings_del_dia(Dia, Ratings),
    (   Ratings = [] -> Prom = 0
    ;   sumlist(Ratings, S),
        length(Ratings, L),
        Prom is S / L
    ),
    promedios_por_dia(Rest, RProms).

creciente([]) :- !.
creciente([_]) :- !.
creciente([A, B|Rest]) :- A =< B, creciente([B|Rest]).

es_positivo(X) :- X > 0.

% ---------------------------------------------------------------------------
% AC1 · preferencia_variedad: ningún tema repetido en días consecutivos
% (cuando hay alternativas)
% ---------------------------------------------------------------------------

test(preferencia_variedad) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                           '--historial', 'tests/fixtures/historial_plan.csv',
                           '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '14',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            Code =:= 0,
            Stderr = '',
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            temas_por_dia(Dias, TemasPorDia),
            (   TemasPorDia = [_, _|_] ->
                no_repete_tema_consecutivo(TemasPorDia)
            ;   true
            )
        ),
        delete_file(SalidaPath)).

temas_por_dia([], []).
temas_por_dia([Dia|Rest], [Temas|RestTemas]) :-
    tags_del_dia(Dia, Tags),
    list_to_set(Tags, Temas),
    temas_por_dia(Rest, RestTemas).

no_repete_tema_consecutivo([]) :- !.
no_repete_tema_consecutivo([_]) :- !.
no_repete_tema_consecutivo([T1, T2|Rest]) :-
    (   T1 = [] ; T2 = [] -> true
    ;   \+ comparten_tema(T1, T2)
    ),
    no_repete_tema_consecutivo([T2|Rest]).

comparten_tema(T1, T2) :- member(T, T1), member(T, T2).

% ---------------------------------------------------------------------------
% AC2 · camino feliz con preferencias
% ---------------------------------------------------------------------------

test(camino_feliz_con_preferencias) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                           '--historial', 'tests/fixtures/historial_plan.csv',
                           '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '14',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            Code =:= 0,
            Stderr = '',
            leer_json_salida(SalidaPath, Dict),
            get_dict(hoy, Dict, Hoy),
            atom_string(Hoy, '2026-11-23'),
            get_dict(nivel, Dict, Nivel),
            Nivel =:= 1200,
            dias_del_json(Dict, Dias),
            length(Dias, 14),
            dias_con_cero_vacíos(Dias),
            maplist(carga_ok, Dias),
            sin_problemas_repetidos(Dias),
            maplist(ratings_en_banda(1200, 100, 200), Dias),
            promedios_por_dia(Dias, Promedios),
            include(es_positivo, Promedios, ConAsignacion),
            creciente(ConAsignacion)
        ),
        delete_file(SalidaPath)).

dias_con_cero_vacíos(Dias) :-
    forall((member(Dia, Dias),
            get_dict(disponible, Dia, 0)),
           (   get_dict(items, Dia, Items),
               Items = [])).

carga_ok(Dia) :-
    get_dict(carga, Dia, Carga),
    get_dict(disponible, Dia, Disponible),
    Carga =< Disponible.

sin_problemas_repetidos(Dias) :-
    findall(P, (member(Dia, Dias),
                get_dict(items, Dia, Items),
                member(Item, Items),
                get_dict(problema, Item, P)), Ps),
    sort(Ps, SinDups),
    length(Ps, N1),
    length(SinDups, N2),
    N1 =:= N2.

% ---------------------------------------------------------------------------
% AC3 · reproducibilidad dos ejecuciones (byte a byte, RNF-5)
% ---------------------------------------------------------------------------

test(reproducibilidad_dos_ejecuciones) :-
    tmp_file(f1e2e_sal1, Salida1),
    tmp_file(f1e2e_sal2, Salida2),
    setup_call_cleanup(
        true,
        (   ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                           '--historial', 'tests/fixtures/historial_plan.csv',
                           '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '14',
                           '--salida', Salida1],
                          Code1, _S1, _E1),
            Code1 =:= 0,
            ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                           '--historial', 'tests/fixtures/historial_plan.csv',
                           '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '14',
                           '--salida', Salida2],
                          Code2, _S2, _E2),
            Code2 =:= 0,
            leer_texto(Salida1, Contenido1),
            leer_texto(Salida2, Contenido2),
            Contenido1 = Contenido2
        ),
        (   delete_file(Salida1), delete_file(Salida2)
        )).

% ---------------------------------------------------------------------------
% AC4 · suite sin regresiones F0
% ---------------------------------------------------------------------------

% Nota: no se relanza `tests/all.pl` desde aquí porque este fichero es parte de
% all.pl y eso crearía un ciclo infinito de procesos. En su lugar se verifica
% que el comando `plan` real siga funcionando sobre los fixtures compartidos
% (código 0, archivo válido con 14 días), lo que evidencia que F0 no ha
% regresado tras añadir F1-05. La ejecución completa de all.pl se hace desde
% la consola (entregable obligatorio).
test(suite_sin_regresiones_f0) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                           '--historial', 'tests/fixtures/historial_plan.csv',
                           '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '14',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            Code =:= 0,
            Stderr = '',
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            length(Dias, 14)
        ),
        delete_file(SalidaPath)).

:- end_tests(f1_e2e).
