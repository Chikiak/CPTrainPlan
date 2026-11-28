% Punto de entrada del proyecto CPTrainPlan.
% Uso: swipl src/main.pl <subcomando> <opciones>
% Subcomando F0: catalogo (--catalogo, --problema, --parametros).
% Las rutas de config/ y datos/ se resuelven desde la raíz del proyecto.
% Todo error escribe en stderr una línea que empieza por 'error:' y termina con código 1.
% Éxito termina con código 0, sin dejar el intérprete interactivo.

:- use_module(library(lists)).
:- use_module(library(json)).

% Carga únicamente los módulos de F0-01 y F0-02 (catalogo, limites,
% historial y fallo).
:- initialization((
    project_root(Root),
    atom_concat(Root, "/", Pre),
    atom_concat(Pre, "src/catalogo.pl", CatSrc),
    atom_concat(Pre, "src/limites.pl", LimSrc),
    atom_concat(Pre, "src/historial.pl", HisSrc),
    atom_concat(Pre, "src/fallo.pl", FalSrc),
    consult(CatSrc),
    consult(LimSrc),
    consult(HisSrc),
    consult(FalSrc)
)).

:- initialization(main, main).

main :-
    current_prolog_flag(argv, Argv),
    (   catch(dispatch(Argv), E,
              (   (E = unwind(halt(_)) ; E = abort) -> throw(E)
              ;   format(user_error, 'error: ~w~n', [E]), fail
              ))
    -> true
    ;   halt(1)
    ).

dispatch([]) :-
    format(user_error, 'error: se espera un subcomando: catalogo~n'),
    halt(1).
dispatch([catalogo|Opts]) :-
    cmd_catalogo(Opts).
dispatch([intentos|Opts]) :-
    cmd_intentos(Opts).
dispatch([Sub|_]) :-
    format(user_error, 'error: subcomando desconocido: ~s~n', [Sub]),
    halt(1).

% Raíz del proyecto: directorio que contiene src/ (padre del directorio de este archivo).
project_root(Root) :-
    source_file(dummy, SrcFile),
    absolute_file_name(SrcFile, AbsFile),
    file_directory_name(AbsFile, SrcDir),
    file_directory_name(SrcDir, Root).

dummy.

% Resuelve Path contra la raíz del proyecto, salvo que ya sea absoluta.
% Usa is_absolute_file_name/1 para ser portable entre Linux y Windows.
resolve(Path, Full) :-
    project_root(Root),
    (   is_absolute_file_name(Path) -> Full = Path
    ;   atom_concat(Root, "/", Prefix),
        atom_concat(Prefix, Path, Full)
    ).

% Analiza opciones. Solo --catalogo, --problema y --parametros.
% Cualquier opción desconocida o bandera sin valor emite 'error:' en user_error
% y termina con halt(1) (no se ignora silenciosamente).
parse_opts([], []).
parse_opts(['--catalogo', V|R], [catalogo=V|KV]) :- parse_opts(R, KV).
parse_opts(['--problema', V|R], [problema=V|KV]) :- parse_opts(R, KV).
parse_opts(['--parametros', V|R], [parametros=V|KV]) :- parse_opts(R, KV).
parse_opts(['--historial', V|R], [historial=V|KV]) :- parse_opts(R, KV).
parse_opts([Flag|_], _) :-
    (   atom(Flag), sub_atom(Flag, 0, 1, _, '-') ->
        format(user_error, 'error: opción desconocida o bandera sin valor: ~s~n', [Flag]),
        halt(1)
    ;   format(user_error, 'error: argumento inesperado: ~s~n', [Flag]),
        halt(1)
    ).

opt_default(Key, KV, Def, Value) :-
    (   member(Key=Value, KV) -> true
    ;   Value = Def
    ).

% Subcomando `catalogo`. Sin --problema imprime el resumen; con --problema <id>
% imprime nombre, rating, tags, enlace y límite de ese problema.
cmd_catalogo(Opts) :-
    parse_opts(Opts, KV),
    opt_default(catalogo, KV, 'datos/catalogo.json', CatPath0),
    opt_default(problema, KV, none, Problema),
    opt_default(parametros, KV, 'config/parametros.pl', ParamPath0),
    resolve(CatPath0, CatPath),
    resolve(ParamPath0, ParamPath),
    % Carga la tabla de límites desde el archivo de parámetros elegido.
    (   exists_file(ParamPath) ->
        consult(ParamPath)
    ;
        format(user_error, 'error: no se encuentra el archivo de parámetros: ~s~n', [ParamPath]),
        halt(1)
    ),
    % Carga el catálogo.
    cargar_catalogo(CatPath, Cat),
    (   Problema \== none ->
        % 1) Búsqueda del problema (separada de rating/límite).
        (   find_problema(Cat, Problema, P) ->
            % 2) Consulta de rating del problema encontrado.
            (   problema_rating(P, Rating) ->
                % 3) Consulta de límite para ese rating.
                (   limite_por_rating(Rating, Limite) ->
                    problema_nombre(P, Nombre),
                    problema_tags(P, Tags),
                    problema_enlace(P, Enlace),
                    format('nombre: ~s~nrating: ~w~ntags: ~w~nenlace: ~s~nlimite: ~w~n', [Nombre, Rating, Tags, Enlace, Limite]),
                    halt(0)
                ;
                    format(user_error, 'error: no existe límite para el rating ~w~n', [Rating]),
                    halt(1)
                )
            ;
                format(user_error, 'error: problema sin rating (excluido): ~s~n', [Problema]),
                halt(1)
            )
        ;
            format(user_error, 'error: problema no encontrado en el catálogo: ~s~n', [Problema]),
            halt(1)
        )
    ;
        resumen_catalogo(Cat, ConRating, SinRating, min_max(Min, Max)),
        format('problemas con rating: ~w~nexcluidos sin rating: ~w~nrating min: ~w~nrating max: ~w~n', [ConRating, SinRating, Min, Max]),
        halt(0)
    ).

% Subcomando `intentos` (F0-02). Lee un historial de intentos y, para cada
% intento, imprime una línea con fecha, problema, veredicto y motivos.
% Requiere --catalogo y --historial. Todo error escribe en stderr y sale con
% código 1.
cmd_intentos(Opts) :-
    parse_opts(Opts, KV),
    (   member(catalogo=CatPath0, KV) -> true
    ;   format(user_error, 'error: se espera --catalogo <archivo>~n'), halt(1)
    ),
    (   member(historial=HistPath0, KV) -> true
    ;   format(user_error, 'error: se espera --historial <archivo>~n'), halt(1)
    ),
    resolve(CatPath0, CatPath),
    resolve(HistPath0, HistPath),
    opt_default(parametros, KV, 'config/parametros.pl', ParamPath0),
    resolve(ParamPath0, ParamPath),
    (   exists_file(ParamPath) ->
        consult(ParamPath)
    ;
        format(user_error, 'error: no se encuentra el archivo de parámetros: ~s~n', [ParamPath]),
        halt(1)
    ),
    (   exists_file(HistPath) ->
        true
    ;
        format(user_error, 'error: no se encuentra el archivo de historial: ~s~n', [HistPath]),
        halt(1)
    ),
    cargar_catalogo(CatPath, Cat),
    leer_historial(HistPath, Intentos),
    veredictos_de_intentos(Intentos, Cat, Veredictos),
    maplist(imprimir_veredicto, Veredictos),
    halt(0).

imprimir_veredicto(veredicto(Fecha, Problema, Veredicto, Motivos)) :-
    (   Motivos = [] ->
        format('~w, ~s, ~w~n', [Fecha, Problema, Veredicto])
    ;
        motivos_string(Motivos, S),
        format('~w, ~s, ~w, ~s~n', [Fecha, Problema, Veredicto, S])
    ).
