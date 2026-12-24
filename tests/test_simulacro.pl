% Pruebas unitarias del issue F3-01 (simulacro: parámetros y selección).
% Una prueba por criterio de aceptación (AC1-AC5), sin mocks, sin red.
% Los catálogos sintéticos se generan dentro de la prueba.
% Ejecutado dentro de tests/all.pl, que ya carga src/ (incluido src/eventos.pl).
:- use_module(library(plunit)).
:- use_module(library(process)).

:- begin_tests(simulacro).

% ---------------------------------------------------------------------------
% Helpers
% ---------------------------------------------------------------------------

% Construye un catálogo dict sintético a partir de una lista de problemas.
catalogo_sintetico(Ps, Cat) :-
    Cat = catalogo{result: resultado{problems: Ps}}.

% Ejecuta swipl en subproceso con un Goal y devuelve (Code, Stdout, Stderr).
swipl_goal(Goal, Code, Stdout, Stderr) :-
    process_create(path(swipl),
                   ['-q', '-g', Goal, '-t', halt],
                   [stdout(pipe(Out)), stderr(pipe(Err)), stdin(null), process(PID)]),
    process_wait(PID, Estado),
    (   Estado = exit(Code0) -> Code = Code0
    ;   Code = 1
    ),
    read_string(Out, _, Stdout),
    read_string(Err, _, Stderr),
    close(Out),
    close(Err).

% Extrae los identificadores (átomo) de una lista de candidato/5.
ids_de(Probs, Ids) :- maplist(arg(1), Probs, Ids).

% ---------------------------------------------------------------------------
% AC1 / RNF-3: simulacro_tamanyo_configurable
% ---------------------------------------------------------------------------
test(simulacro_tamanyo_configurable) :-
    % Lee config/parametros.pl y sustituye simulacro_problemas(3) por (2).
    read_file_to_string('config/parametros.pl', Original, [encoding(utf8)]),
    once(sub_string(Original, Antes, Len, Despues, "simulacro_problemas(3).")),
    sub_string(Original, 0, Antes, _, ParteAntes),
    Antes1 is Antes + Len,
    sub_string(Original, Antes1, Despues, 0, ParteDespues),
    atom_concat(ParteAntes, "simulacro_problemas(2).", T1),
    atom_concat(T1, ParteDespues, Modificada),
    % Escribe el parámetro modificado en un temporal.
    tmp_file_stream(utf8, TmpParam, ParamStream),
    format(ParamStream, '~s', [Modificada]),
    flush_output(ParamStream),
    close(ParamStream),
    % Goal del subproceso: consulta el temporal y los src/, construye un
    % catálogo con 4 problemas rating 1200 tag ["math"] y comprueba que
    % devuelve exactamente 2 (simulacro_problemas(2)).
    format(atom(Goal),
           "consult('~w'),consult('src/parametros.pl'),consult('src/catalogo.pl'),consult('src/limites.pl'),consult('src/historial.pl'),consult('src/fallo.pl'),consult('src/prerrequisitos.pl'),consult('src/temas.pl'),consult('src/candidatos.pl'),consult('src/eventos.pl'),cargar_parametros('~w',Par),Cat=catalogo{result:resultado{problems:[problem{contestId:9004,index:'A',name:'P1',rating:1200,tags:[math]},problem{contestId:9004,index:'B',name:'P2',rating:1200,tags:[math]},problem{contestId:9004,index:'C',name:'P3',rating:1200,tags:[math]},problem{contestId:9004,index:'D',name:'P4',rating:1200,tags:[math]}]}},problemas_simulacro(Par,Cat,[],[],[estado(math,en_progreso)],[],1200,Probs),length(Probs,2),halt",
           [TmpParam, TmpParam]),
    swipl_goal(Goal, Code, _Stdout, Stderr),
    assertion(Code =:= 0),
    assertion(Stderr == ""),
    (   exists_file(TmpParam) -> delete_file(TmpParam)
    ;   true
    ).

% ---------------------------------------------------------------------------
% AC2: simulacro_banda_nivel
% ---------------------------------------------------------------------------
test(simulacro_banda_nivel) :-
    cargar_parametros('config/parametros.pl', Par),
    catalogo_sintetico([
        problema{contestId: 9001, index: 'A', name: 'P1', rating: 1050, tags: [math]},  % fuera por abajo
        problema{contestId: 9001, index: 'B', name: 'P2', rating: 1100, tags: [math]},  % borde inferior
        problema{contestId: 9001, index: 'C', name: 'P3', rating: 1200, tags: [math]},  % centro
        problema{contestId: 9001, index: 'D', name: 'P4', rating: 1300, tags: [math]},  % borde superior
        problema{contestId: 9001, index: 'E', name: 'P5', rating: 1350, tags: [math]}   % fuera por arriba
    ], Cat),
    problemas_simulacro(Par, Cat, [], [], [estado(math, en_progreso)], [], 1200, Probs),
    length(Probs, 3),
    ids_de(Probs, Ids),
    assertion(Ids = ['9001C', '9001B', '9001D']).

% ---------------------------------------------------------------------------
% AC3 + RF-3.1: simulacro_solo_temas_trabajados
% ---------------------------------------------------------------------------
test(simulacro_solo_temas_trabajados) :-
    cargar_parametros('config/parametros.pl', Par),
    Estados = [estado(math, dominado),
               estado(dp, en_progreso),
               estado(greedy, debil),
               estado(trees, sin_datos),
               estado(graphs, en_progreso)],
    Pares = [graphs-trees],
    catalogo_sintetico([
        problema{contestId: 9002, index: 'A', name: 'P1', rating: 1200, tags: [math]},           % entra (dominado)
        problema{contestId: 9002, index: 'B', name: 'P2', rating: 1200, tags: [dp]},              % entra (en_progreso)
        problema{contestId: 9002, index: 'C', name: 'P3', rating: 1200, tags: [greedy]},          % NO (debil)
        problema{contestId: 9002, index: 'D', name: 'P4', rating: 1200, tags: [trees]},           % NO (sin_datos)
        problema{contestId: 9002, index: 'E', name: 'P5', rating: 1200, tags: [implementation]},  % NO (ignorado -> sin_tema)
        problema{contestId: 9002, index: 'F', name: 'P6', rating: 1200, tags: [graphs]},          % NO (trees sin cubrir)
        problema{contestId: 9002, index: 'G', name: 'P7', rating: 1200, tags: [math, greedy]}   % entra (al menos uno trabajado)
    ], Cat),
    problemas_simulacro(Par, Cat, [], [], Estados, Pares, 1200, Probs),
    ids_de(Probs, Ids),
    assertion(Ids = ['9002A', '9002B', '9002G']).

% ---------------------------------------------------------------------------
% AC4 + AC6: simulacro_sin_resueltos_ni_historial
% ---------------------------------------------------------------------------
test(simulacro_sin_resueltos_ni_historial) :-
    cargar_parametros('config/parametros.pl', Par),
    catalogo_sintetico([
        problema{contestId: 9003, index: 'A', name: 'P1', rating: 1200, tags: [math]},
        problema{contestId: 9003, index: 'B', name: 'P2', rating: 1200, tags: [math]},
        problema{contestId: 9003, index: 'C', name: 'P3', rating: 1200, tags: [math]},
        problema{contestId: 9003, index: 'D', name: 'P4', rating: 1200, tags: [math]}
    ], Cat),
    Intentos = [intento('9003A', '2026-11-20', 10, no, si, 1)],
    Resueltos = ['9003B'],
    problemas_simulacro(Par, Cat, Intentos, Resueltos, [estado(math, en_progreso)], [], 1200, Probs),
    ids_de(Probs, Ids),
    assertion(Ids = ['9003C', '9003D']).

% ---------------------------------------------------------------------------
% AC5: simulacro_determinista
% ---------------------------------------------------------------------------
test(simulacro_determinista) :-
    cargar_parametros('config/parametros.pl', Par),
    catalogo_sintetico([
        problema{contestId: 9005, index: 'A', name: 'P1', rating: 1200, tags: [math]},
        problema{contestId: 9005, index: 'B', name: 'P2', rating: 1200, tags: [math]},
        problema{contestId: 9005, index: 'C', name: 'P3', rating: 1200, tags: [math]},
        problema{contestId: 9005, index: 'D', name: 'P4', rating: 1200, tags: [math]}
    ], Cat),
    Estados = [estado(math, en_progreso)],
    problemas_simulacro(Par, Cat, [], [], Estados, [], 1200, Probs1),
    problemas_simulacro(Par, Cat, [], [], Estados, [], 1200, Probs2),
    assertion(Probs1 == Probs2),
    ids_de(Probs1, Ids),
    sort(Ids, SinDups),
    length(Ids, N),
    length(SinDups, N).

% ---------------------------------------------------------------------------
% AC6: simulacro con problemas elegibles insuficientes -> devuelve los que hay
%      y nunca falla.
% ---------------------------------------------------------------------------
test(simulacro_problemas_insuficientes_devuelve_los_que_hay) :-
    cargar_parametros('config/parametros.pl', Par),
    catalogo_sintetico([
        problema{contestId: 9006, index: 'A', name: 'P1', rating: 1200, tags: [math]},
        problema{contestId: 9006, index: 'B', name: 'P2', rating: 1200, tags: [math]},
        problema{contestId: 9006, index: 'C', name: 'P3', rating: 1200, tags: [math]}
    ], Cat),
    % Ningún tema trabajado => no hay problemas elegibles. La selección nunca
    % falla: devuelve los que hay (ninguno) en lugar de lanzar un error.
    problemas_simulacro(Par, Cat, [], [], [estado(math, sin_datos)], [], 1200, Probs),
    assertion(Probs == []).

:- end_tests(simulacro).
