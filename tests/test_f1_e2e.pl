% Pruebas de punta a punta del issue F1-05 (una prueba por preferencia,
% determinismo y camino feliz con preferencias).
%
% Cada prueba ejecuta el comando real `swipl src/main.pl plan ...` con
% process_create (sin shell/1, sin huérfanos en /tmp) y afirma sobre el
% contenido del plan (qué tema se asigna en qué día), no solo que el
% comando acaba en 0.
%
% ejecutar_plan/4 captura el código de salida REAL y el texto REAL de stdout y
% stderr. Lo hace con tmp_file/2 para los dos temporales y setup_call_cleanup/3
% para borrarlos, con `process(PID)` + `process_wait/2`: así un proceso que
% muere con código != 0 se reporta con ese código y no se "traga" el fallo
% (ver el comentario de ejecutar_plan/4).
%
% Sin get_time/1, fechas del sistema ni aleatoriedad: --hoy es el único origen
% de fecha (RNF-5). Ninguna prueba se salta con `\+` ni se comenta.
%
% Notas de implementación:
%   - preferencia_debil requiere un tema 'debil' en el historial; los fixtures
%     compartidos de F0 no tienen ninguno (todos son sin_datos o en_progreso),
%     por lo que la prueba genera un catálogo/historial sintético mínimo dentro
%     del test (no modifica src/ ni los fixtures compartidos).
%   - preferencia_variedad: la comprobación sobre los fixtures compartidos NO
%     es discriminatoria para el componente `variedad`, porque los IDs de los
%     candidatos de cada tema ordenan 2011B < 2018B < 2022B < 2027B y el
%     desempate alfabético ya evita repetir tema en días consecutivos. La
%     prueba suma un caso E2E sintético mínimo (igual que preferencia_debil)
%     donde dos temas compiten con el mismo rating en el día 2 y el orden
%     alfabético/de entrada daría el que REPITE el tema del día 1 si
%     `variedad` no actuara: sin ese caso la prueba pasaría con variedad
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
%   el código de salida numérico real y el texto real de stdout y stderr.
%
%   Por qué no la versión anterior
%       (   catch(process_create(...), _, true) -> Code = 0
%       ;   Code = 1
%       ),
%       Stdout = '', Stderr = ''
%   : catch(...)/3 SIEMPRE tiene éxito (captura la excepción y devuelve true),
%   de modo que Code valía 0 incluso cuando el comando fallaba: la prueba no
%   podía detectar ningún fallo real (falso positivo por construcción).
%
%   Ahora se pasa `process(PID)`: entonces process_create/3 no espera al
%   proceso y process_wait/2 devuelve exit(Code) con el código REAL sin lanzar
%   excepción cuando es distinto de 0. Los temporales se borran protegidos con
%   exists_file/1 para que un fallo previo no quede oculto por la limpieza.
%
%   Nota de SWI-Prolog 11.0.1: los sinks válidos de stdout/stderr son null,
%   std, pipe(Stream) y stream(Stream); `file(Path)` no está soportado
%   (Type error: process_stream), por eso los temporales se abren con open/3 y
%   se pasan como stream/1. El bloqueo real lo da process_wait/2, no el sink.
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

% codigo_de_estado(+Estado, -Code): código numérico real del proceso.
%   exit(Code) es el caso normal; señal u otra condición cuenta como fallo.
codigo_de_estado(exit(Code), Code) :- !.
codigo_de_estado(_, 1).

% cierra un flujo sin romper la limpieza: si la apertura falló a mitad, el
% cierre no debe ocultar el error real.
cerrar(Stream) :- catch(close(Stream), _, true).

% borra un archivo temporal sin que un fallo previo quede oculto.
borrar_si_existe(F) :- ( exists_file(F) -> delete_file(F) ; true ).

borrar_temporales(Files) :- forall(member(F, Files), borrar_si_existe(F)).

% Lee un archivo de texto; "" si no existe (el texto de stdout/stderr).
% read_string/3 devuelve una CADENA de SWI-Prolog, no un átomo: por eso el
% texto vacío se compara con "" más abajo (comparar con '' nunca acierta y
% hacía fallar toda aserción de stderr/salida vacíos).
leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        open(Path, read, In),
        read_string(In, _, Texto),
        close(In)
    ;   Texto = ""
    ).

% Texto vacío: read_string/3 da una cadena SWI "". Comparar con el átomo ''
% fallaría incluso con la salida vacía, así que se centraliza aquí.
texto_vacio(Texto) :- Texto == "".

% Lee el archivo en modo binario. Dos ejecuciones son idénticas byte a byte:
% comparar strings leídas en modo texto podría esconder una diferencia de
% bytes en los finales de línea o en la codificación.
leer_bytes(Path, Bytes) :-
    (   exists_file(Path) ->
        open(Path, read, In, [type(binary)]),
        read_string(In, _, Bytes),
        close(In)
    ;   Bytes = ""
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

% El día lleva ese problema (el JSON da cadenas: se comparan como cadenas).
dia_lleva_problema(DiaJson, Id) :-
    problemas_del_dia(DiaJson, Problemas),
    atom_string(Id, IdStr),
    memberchk(IdStr, Problemas).

% ---------------------------------------------------------------------------
% AC1 · preferencia_debil: tema débil se asigna antes que en progreso
% ---------------------------------------------------------------------------

% preferencia_debil: un problema de tema 'math' débil (historial con un
% problema antiguo de math con 2 fallos) compite contra un problema de tema
% 'dp' (sin_datos), mismo rating y cupo para uno por día. El débil debe
% asignarse el día 1 y el otro el día 2. El problema antiguo que debilita el
% tema queda excluido de candidatos por estar en el historial, así que no
% compite.
%
% Discriminatorio: los identificadores van al revés de lo que "saldría solo".
% El candidato 'dp' (sin_datos) va PRIMERO en el catálogo con id '5001A' y el
% candidato 'math' (debil) va SEGUNDO con id '5002A', y además
% `tema_orden/2` desempata con el primer tema alfabético ("dp" < "math").
% Si `debil` no funcionara, el desempate por tema y por id daría '5001A' en el
% día 1; por eso se exige '5002A' en el día 1 y '5001A' en el día 2.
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
            ejecutar_plan(['--catalogo', CatPath,
                           '--prerrequisitos', PrePath,
                           '--historial', HistPath,
                           '--disponibilidad', DispPath,
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '2',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            % El código real importa: antes esta aserción no podía fallar.
            Code =:= 0,
            texto_vacio(Stderr),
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
            texto_vacio(Stderr),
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

% promedios_por_dia(+Dias, -Promedios)
%   Promedio de rating de los problemas asignados a cada día. Los días sin
%   asignación llevan el átomo explícito sin_items (un 0 podría confundirse
%   con un promedio real); se filtran con es_sin_items/1.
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

% preferencia_progresiva: los promedios de rating no decrecen de un día con
% asignación al siguiente. Se exigen al menos 2 días con asignación: con un
% solo día la comprobación sería vacua.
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
            texto_vacio(Stderr),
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
% AC1 · preferencia_variedad: ningún tema repetido en días consecutivos
% (cuando hay alternativas)
% ---------------------------------------------------------------------------

% no_repete_tema_consecutivo(+TemasPorDia)
%   Para cada par de días CONSECUTIVOS con contenido, los temas no se
%   solapan. Se exigen al menos 2 días no vacíos (sin vacuo).
no_repete_tema_consecutivo(TemasPorDia) :-
    include(temas_no_vacios, TemasPorDia, NoVacios),
    length(NoVacios, K),
    K >= 2,
    parear_consecutivos(NoVacios).

% Pareja consecutiva: un día sin temas no contradice nada.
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

% Parte 1: los fixtures compartidos de F0. Se conserva la verificación sobre
% ellos, aunque NO sea discriminatoria para `variedad`: los candidatos de los
% dos días con problemas de 1400 ordenan 2011B < 2018B < 2022B < 2027B, así
% que el desempate alfabético ya reparte los temas sin repetirlos. Sin el caso
% sintético de abajo, esta parte pasaría también con `variedad` inerte.
variedad_fixtures_compartidos :-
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
            dias_del_json(Dict, Dias),
            temas_por_dia(Dias, TemasPorDia),
            no_repete_tema_consecutivo(TemasPorDia)
        ),
        borrar_si_existe(SalidaPath)).

% Parte 2: caso E2E sintético mínimo y DISCRIMINATORIO. Historial vacío
% (todos los temas sin_datos) y sin prerrequisitos, para que solo `variedad`
% pueda decidir.
%   Día 1 (30 min, objetivo 1300): 4001A (1300, temaA), el más cercano al
%     objetivo del día.
%   Día 2 (30 min, objetivo 1400): compiten 5001A (1300, temaA) y
%     5002B (1300, temaB) con el MISMO rating (mismo minutos, misma
%     distancia al objetivo, misma banda y misma progresiva): solo
%     `variedad` los separa. 5001A repite temaA del día 1 y 5002B varía.
%     Los identificadores y el orden del catálogo van al revés (el que repite
%     tema es el primero alfabéticamente y tiene el menor tema en
%     `tema_orden/2`), de modo que si `variedad` no actuara el día 2
%     recibiría 5001A y el tema se repetiría.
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
            ejecutar_plan(['--catalogo', CatPath,
                           '--prerrequisitos', PrePath,
                           '--historial', HistPath,
                           '--disponibilidad', DispPath,
                           '--nivel', '1200',
                           '--hoy', '2026-11-23',
                           '--dias', '2',
                           '--salida', SalidaPath],
                          Code, _Stdout, Stderr),
            Code =:= 0,
            texto_vacio(Stderr),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            length(Dias, 2),
            dia_de_plan(Dias, 1, Dia1),
            dia_de_plan(Dias, 2, Dia2),
            dia_lleva_problema(Dia1, '4001A'),
            dia_lleva_problema(Dia2, '5002B'),
            % El que repite el tema del día 1 NO puede estar en el día 2.
            % dia_lleva_problema/2 convierte el átomo a string (el JSON da
            % cadenas) antes de comparar, así que la aserción es ahora
            % realmente discriminatoria frente al valor guardado.
            \+ dia_lleva_problema(Dia2, '5001A'),
            % Y los días del plan no repiten tema entre sí.
            temas_por_dia(Dias, TemasPorDia),
            no_repete_tema_consecutivo(TemasPorDia)
        ),
        borrar_temporales([CatPath, HistPath, PrePath, DispPath,
                           SalidaPath])).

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
            texto_vacio(Stderr),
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
            % Las cuatro preferencias a la vez: banda y progresiva quedan
            % cubiertas arriba; variedad se comprueba también aquí.
            promedios_por_dia(Dias, Promedios),
            exclude(es_sin_items, Promedios, ConAsignacion),
            length(ConAsignacion, K),
            K >= 2,
            creciente(ConAsignacion),
            temas_por_dia(Dias, TemasPorDia),
            no_repete_tema_consecutivo(TemasPorDia)
        ),
        borrar_si_existe(SalidaPath)).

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
            % Comparación byte a byte real (modo binario), no de strings de
            % texto: así no se oculta ninguna diferencia de bytes.
            leer_bytes(Salida1, Bytes1),
            leer_bytes(Salida2, Bytes2),
            Bytes1 == Bytes2,
            Bytes1 \== ""
        ),
        borrar_temporales([Salida1, Salida2])).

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
            texto_vacio(Stderr),
            leer_json_salida(SalidaPath, Dict),
            dias_del_json(Dict, Dias),
            length(Dias, 14)
        ),
        borrar_si_existe(SalidaPath)).

:- end_tests(f1_e2e).
