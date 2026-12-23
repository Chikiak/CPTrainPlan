% Pruebas de punta a punta del issue F1-05 (una prueba por preferencia,
% determinismo y camino feliz con preferencias).
%
% Seis de las siete pruebas llaman directamente a cmd_plan/1 (antes lanzaban
% swipl como subproceso) y leen el JSON de --salida. La prueba de humo
% camino_feliz_con_preferencias conserva la ejecucion real del CLI por
% subproceso.
%
% Sin get_time/1, fechas del sistema ni aleatoriedad: --hoy es el unico origen
% de fecha (RNF-5). Ninguna prueba se salta con `\+` ni se comenta.
%
% Notas de implementacion:
%   - preferencia_debil requiere un tema 'debil' en el historial; los fixtures
%     compartidos de F0 no tienen ninguno (todos son sin_datos o en_progreso),
%     por lo que la prueba genera un catalogo/historial sintetico minimo dentro
%     del test (no modifica src/ ni los fixtures compartidos).
%   - preferencia_variedad: la comprobacion sobre los fixtures compartidos NO
%     es discriminatoria para el componente `variedad`, porque los IDs de los
%     candidatos de cada tema ordenan 2011B < 2018B < 2022B < 2027B y el
%     desempate alfabetico ya evita repetir tema en dias consecutivos. La
%     prueba suma un caso E2E sintetico minimo (igual que preferencia_debil)
%     donde dos temas compiten con el mismo rating en el dia 2 y el orden
%     alfabetico/de entrada daria el que REPITE el tema del dia 1 si
%     `variedad` no actuara: sin ese caso la prueba pasaria con variedad
%     inerte.
%   - No se toca ninguna prueba de F1-03 ni F1-04.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).

:- begin_tests(f1_e2e).

% ---------------------------------------------------------------------------
% Helpers
% ---------------------------------------------------------------------------

% ejecutar_plan(+Args, -Code, -Stdout, -Stderr)
%   Ejecuta `swipl -q src/main.pl plan <Args...>` como proceso real y devuelve
%   el codigo de salida numerico real y el texto real de stdout y stderr.
%   Lo usa unicamente la prueba de humo camino_feliz_con_preferencias.
ejecutar_plan(Args, Code, Stdout, Stderr) :-
    tmp_file(f1e2e_out, OutPath),
    tmp_file(f1e2e_err, ErrPath),
    setup_call_cleanup(open(OutPath, write, OutStream),
        setup_call_cleanup(open(ErrPath, write, ErrStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl','plan'|Args],
                               [stdout(stream(OutStream)),
                                stderr(stream(ErrStream)),
                                process(PID)]),
                process_wait(PID, Estado),
                codigo_de_estado(Estado, Code)
            ),
            cerrar(ErrStream)),
        cerrar(OutStream)),
    leer_texto(OutPath, Stdout),
    leer_texto(ErrPath, Stderr),
    borrar_si_existe(OutPath),
    borrar_si_existe(ErrPath).

% codigo_de_estado(+Estado, -Code): codigo numerico real del proceso.
codigo_de_estado(exit(Code), Code) :- !.
codigo_de_estado(_, 1).

% cierra un flujo sin romper la limpieza: si la apertura fallo a mitad, el
% cierre no debe ocultar el error real.
cerrar(Stream) :- catch(close(Stream), _, true).

% borra un archivo temporal sin que un fallo previo quede oculto.
borrar_si_existe(F) :- ( exists_file(F) -> delete_file(F) ; true ).

borrar_temporales(Files) :- forall(member(F, Files), borrar_si_existe(F)).

% Lee un archivo de texto; "" si no existe (el texto de stdout/stderr).
leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        open(Path, read, In),
        read_string(In, _, Texto),
        close(In)
    ;   Texto = "" ).

% Texto vacio: read_string/3 da una cadena SWI "".
texto_vacio(Texto) :- Texto == "".

% Lee el archivo en modo binario. Dos ejecuciones son identicas byte a byte.
leer_bytes(Path, Bytes) :-
    (   exists_file(Path) ->
        open(Path, read, In, [type(binary)]),
        read_string(In, _, Bytes),
        close(In)
    ;   Bytes = "" ).

% Abre el JSON de salida y devuelve el diccionario.
leer_json_salida(Path, Dict) :-
    exists_file(Path),
    open(Path, read, In),
    json_read_dict(In, Dict),
    close(In).

% Devuelve la lista de dias del JSON.
dias_del_json(Dict, Dias) :-
    get_dict(dias, Dict, Dias).

% Devuelve los identificadores de problema asignados en un dia.
problemas_del_dia(DiaJson, Problemas) :-
    get_dict(items, DiaJson, Items),
    maplist(get_dict(problema), Items, Problemas).

% Devuelve los ratings de un dia.
ratings_del_dia(DiaJson, Ratings) :-
    get_dict(items, DiaJson, Items),
    maplist(get_dict(rating), Items, Ratings).

% Devuelve los tags de un dia (lista plana).
tags_del_dia(DiaJson, Tags) :-
    get_dict(items, DiaJson, Items),
    maplist(get_dict(tags), Items, TagListas),
    append(TagListas, Tags).

dia_de_plan(Dias, D, DiaJson) :- nth1(D, Dias, DiaJson).

% El dia lleva ese problema (el JSON da cadenas: se comparan como cadenas).
dia_lleva_problema(DiaJson, Id) :-
    problemas_del_dia(DiaJson, Problemas),
    atom_string(Id, IdStr),
    memberchk(IdStr, Problemas).

% ---------------------------------------------------------------------------
% AC1 · preferencia_debil: tema debil se asigna antes que en progreso
% ---------------------------------------------------------------------------

% preferencia_debil: un problema de tema 'math' debil (historial con un
% problema antiguo de math con 2 fallos) compite contra un problema de tema
% 'dp' (sin_datos), mismo rating y cupo para uno por dia. El debil debe
% asignarse el dia 1 y el otro el dia 2.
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
                   '{"status":"OK","result":{"problems":[{"contestId":4001,"index":"A","name":"Math viejo","rating":1000,"tags":["math"]},{"contestId":5001,"index":"A","name":"DP nuevo","rating":1300,"tags":["dp"]},{"contestId":5002,"index":"A","name":"Math nuevo","rating":1300,"tags":["math"]}]}}',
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
            once(cmd_plan(['--catalogo', CatPath,
                      '--prerrequisitos', PrePath,
                      '--historial', HistPath,
                      '--disponibilidad', DispPath,
                      '--nivel', '1200',
                      '--hoy', '2026-11-23',
                      '--dias', '2',
                      '--salida', SalidaPath])),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            length(Dias, 2),
            dia_de_plan(Dias, 1, Dia1),
            dia_de_plan(Dias, 2, Dia2),
            dia_lleva_problema(Dia1, '5002A'),
            dia_lleva_problema(Dia2, '5001A')
        ),
        borrar_temporales([CatPath, HistPath, PrePath, DispPath,
                           SalidaPath])).

% ---------------------------------------------------------------------------
% AC1 · preferencia_banda: ratings dentro de [nivel+100, nivel+200]
% ---------------------------------------------------------------------------

test(preferencia_banda) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   once(cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                       '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                       '--historial', 'tests/fixtures/historial_plan.csv',
                       '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                       '--nivel', '1200',
                       '--hoy', '2026-11-23',
                       '--dias', '14',
                       '--salida', SalidaPath])),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            maplist(ratings_en_banda(1200, 100, 200), Dias)
        ),
        borrar_si_existe(SalidaPath)).

ratings_en_banda(Nivel, Min, Max, DiaJson) :-
    Lo is Nivel + Min,
    Hi is Nivel + Max,
    ratings_del_dia(DiaJson, Ratings),
    forall(member(R, Ratings), (R >= Lo, R =< Hi)).

% ---------------------------------------------------------------------------
% AC1 · preferencia_progresiva: dificultad creciente a lo largo del plan
% ---------------------------------------------------------------------------

promedios_por_dia([], []).
promedios_por_dia([Dia|Rest], [Prom|RProms]) :-
    ratings_del_dia(Dia, Ratings),
    (   Ratings = [] -> Prom = sin_items
    ;   sumlist(Ratings, S),
        length(Ratings, L),
        Prom is S / L
    ),
    promedios_por_dia(Rest, RProms).

es_sin_items(sin_items).

creciente([]) :- !.
creciente([_]) :- !.
creciente([A, B|Rest]) :- A =< B, creciente([B|Rest]).

test(preferencia_progresiva) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   once(cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                       '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                       '--historial', 'tests/fixtures/historial_plan.csv',
                       '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                       '--nivel', '1200',
                       '--hoy', '2026-11-23',
                       '--dias', '14',
                       '--salida', SalidaPath])),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            promedios_por_dia(Dias, Promedios),
            exclude(es_sin_items, Promedios, ConAsignacion),
            length(ConAsignacion, K),
            K >= 2,
            creciente(ConAsignacion)
        ),
        borrar_si_existe(SalidaPath)).

% ---------------------------------------------------------------------------
% AC1 · preferencia_variedad: ningun tema repetido en dias consecutivos
% (cuando hay alternativas)
% ---------------------------------------------------------------------------

no_repete_tema_consecutivo(TemasPorDia) :-
    include(temas_no_vacios, TemasPorDia, NoVacios),
    length(NoVacios, K),
    K >= 2,
    parear_consecutivos(NoVacios).

parear_consecutivos([T1, T2|Rest]) :-
    !,
    (   (T1 == [] ; T2 == []) -> true
    ;   \+ comparten_tema(T1, T2)
    ),
    parear_consecutivos([T2|Rest]).
parear_consecutivos([_]) :- !.

comparten_tema(T1, T2) :- member(T, T1), member(T, T2).

temas_no_vacios([_|_]).

temas_por_dia([], []).
temas_por_dia([Dia|Rest], [Temas|RestTemas]) :-
    tags_del_dia(Dia, Tags),
    list_to_set(Tags, Temas),
    temas_por_dia(Rest, RestTemas).

test(preferencia_variedad) :-
    variedad_fixtures_compartidos,
    variedad_sintetica_discriminatoria.

variedad_fixtures_compartidos :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   once(cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                       '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                       '--historial', 'tests/fixtures/historial_plan.csv',
                       '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                       '--nivel', '1200',
                       '--hoy', '2026-11-23',
                       '--dias', '14',
                       '--salida', SalidaPath])),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            temas_por_dia(Dias, TemasPorDia),
            no_repete_tema_consecutivo(TemasPorDia)
        ),
        borrar_si_existe(SalidaPath)).

variedad_sintetica_discriminatoria :-
    tmp_file(f1e2e_cat, CatPath),
    tmp_file(f1e2e_hist, HistPath),
    tmp_file(f1e2e_pre, PrePath),
    tmp_file(f1e2e_disp, DispPath),
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   open(CatPath, write, CS),
            format(CS,
                   '{"status":"OK","result":{"problems":[{"contestId":4001,"index":"A","name":"Tema A dia 1","rating":1300,"tags":["temaA"]},{"contestId":5001,"index":"A","name":"Tema A dia 2","rating":1300,"tags":["temaA"]},{"contestId":5002,"index":"B","name":"Tema B dia 2","rating":1300,"tags":["temaB"]}]}}',
                   []),
            close(CS),
            open(HistPath, write, HS),
            format(HS, 'problema,fecha,minutos,ayuda,resuelto~n', []),
            close(HS),
            open(PrePath, write, PS),
            format(PS, 'tema,prerrequisito~n', []),
            close(PS),
            open(DispPath, write, DS),
            format(DS, 'fecha,minutos~n', []),
            format(DS, '2026-11-23,30~n', []),
            format(DS, '2026-11-24,30~n', []),
            close(DS),
            once(cmd_plan(['--catalogo', CatPath,
                      '--prerrequisitos', PrePath,
                      '--historial', HistPath,
                      '--disponibilidad', DispPath,
                      '--nivel', '1200',
                      '--hoy', '2026-11-23',
                      '--dias', '2',
                      '--salida', SalidaPath])),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            length(Dias, 2),
            dia_de_plan(Dias, 1, Dia1),
            dia_de_plan(Dias, 2, Dia2),
            dia_lleva_problema(Dia1, '4001A'),
            dia_lleva_problema(Dia2, '5002B'),
            \+ dia_lleva_problema(Dia2, '5001A'),
            temas_por_dia(Dias, TemasPorDia),
            no_repete_tema_consecutivo(TemasPorDia)
        ),
        borrar_temporales([CatPath, HistPath, PrePath, DispPath,
                           SalidaPath])).

% ---------------------------------------------------------------------------
% AC2 · camino feliz con preferencias  (prueba de humo: CLI real por subproceso)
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
            texto_vacio(Stderr),
            leer_json_salida(SalidaPath, Dict),
            get_dict(hoy, Dict, Hoy),
            atom_string(Hoy, '2026-11-23'),
            get_dict(nivel, Dict, Nivel),
            Nivel =:= 1200,
            dias_del_json(Dict, Dias),
            length(Dias, 14),
            dias_con_cero_vacios(Dias),
            maplist(carga_ok, Dias),
            sin_problemas_repetidos(Dias),
            maplist(ratings_en_banda(1200, 100, 200), Dias),
            promedios_por_dia(Dias, Promedios),
            exclude(es_sin_items, Promedios, ConAsignacion),
            length(ConAsignacion, K),
            K >= 2,
            creciente(ConAsignacion),
            temas_por_dia(Dias, TemasPorDia),
            no_repete_tema_consecutivo(TemasPorDia)
        ),
        borrar_si_existe(SalidaPath)).

dias_con_cero_vacios(Dias) :-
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
        (   once(cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                       '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                       '--historial', 'tests/fixtures/historial_plan.csv',
                       '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                       '--nivel', '1200',
                       '--hoy', '2026-11-23',
                       '--dias', '14',
                       '--salida', Salida1])),
            once(cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                      '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                      '--historial', 'tests/fixtures/historial_plan.csv',
                      '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                      '--nivel', '1200',
                      '--hoy', '2026-11-23',
                      '--dias', '14',
                      '--salida', Salida2])),
            leer_bytes(Salida1, Bytes1),
            leer_bytes(Salida2, Bytes2),
            Bytes1 == Bytes2,
            Bytes1 \== ""
        ),
        borrar_temporales([Salida1, Salida2])).

% ---------------------------------------------------------------------------
% AC4 · suite sin regresiones F0
% ---------------------------------------------------------------------------

test(suite_sin_regresiones_f0) :-
    tmp_file(f1e2e_sal, SalidaPath),
    setup_call_cleanup(
        true,
        (   once(cmd_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                       '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                       '--historial', 'tests/fixtures/historial_plan.csv',
                       '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                       '--nivel', '1200',
                       '--hoy', '2026-11-23',
                       '--dias', '14',
                       '--salida', SalidaPath])),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            assertion(length(Dias, 14)),
            % Fechas consecutivas desde hoy (2026-11-23 .. 2026-12-06).
            % json_read_dict devuelve las fechas como cadenas, no como átomos.
            FechasEsperadas = ["2026-11-23","2026-11-24","2026-11-25","2026-11-26","2026-11-27","2026-11-28","2026-11-29","2026-11-30","2026-12-01","2026-12-02","2026-12-03","2026-12-04","2026-12-05","2026-12-06"],
            maplist(get_dict(fecha), Dias, FechasReales),
            assertion(FechasReales == FechasEsperadas),
            % Cada ítem tiene tipo y estado válidos (constraint dura del contrato).
            maplist(items_tipo_estado_validos, Dias),
            % La carga nunca excede la disponibilidad (constraint dura).
            maplist(carga_ok, Dias),
            % Ningún problema se repite entre días.
            sin_problemas_repetidos(Dias)
        ),
        borrar_si_existe(SalidaPath)).

% Cada ítem del día tiene tipo y estado válidos.
items_tipo_estado_validos(Dia) :-
    get_dict(items, Dia, Items),
    maplist(item_tipo_estado_valido, Items).

item_tipo_estado_valido(Item) :-
    get_dict(tipo, Item, Tipo),
    memberchk(Tipo, ["nuevo","repaso","simulacro","verificacion"]),
    get_dict(estado, Item, Estado),
    memberchk(Estado, ["hecho","pendiente"]).

:- end_tests(f1_e2e).
