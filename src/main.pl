:- encoding(utf8).
:- style_check(-singleton).
% Punto de entrada del proyecto CPTrainPlan.
% Uso: swipl src/main.pl <subcomando> <opciones>
% Subcomandos F0: catalogo, intentos, temas y candidatos.
% candidatos requiere --nivel y admite catalogo, prerrequisitos, historial,
% resueltos y parametros, con las rutas por defecto de la fase.
% Las rutas de config/ y datos/ se resuelven desde la raíz del proyecto.
% Todo error escribe en stderr una línea que empieza por 'error:' y termina con código 1.
% Éxito termina con código 0, sin dejar el intérprete interactivo.

:- use_module(library(lists)).
:- use_module(library(json)).
:- use_module(library(error)).

% Carga los módulos de F0-01 a F0-05.
:- initialization((
    project_root(Root),
    atom_concat(Root, "/", Pre),
    atom_concat(Pre, "src/parametros.pl", ParamSrc),
    atom_concat(Pre, "src/catalogo.pl", CatSrc),
    atom_concat(Pre, "src/limites.pl", LimSrc),
    atom_concat(Pre, "src/historial.pl", HisSrc),
    atom_concat(Pre, "src/fallo.pl", FalSrc),
    atom_concat(Pre, "src/repasos.pl", RepasosSrc),
    atom_concat(Pre, "src/prerrequisitos.pl", PreSrc),
    atom_concat(Pre, "src/temas.pl", TemSrc),
    atom_concat(Pre, "src/verificaciones.pl", VerifSrc),
    atom_concat(Pre, "src/candidatos.pl", CandSrc),
    atom_concat(Pre, "src/disponibilidad.pl", DispSrc),
    atom_concat(Pre, "src/plan.pl", PlanSrc),
    atom_concat(Pre, "src/salida.pl", SalSrc),
    atom_concat(Pre, "src/nivel.pl", NivSrc),
    atom_concat(Pre, "src/pesos.pl", PesosSrc),
    atom_concat(Pre, "src/preferencias.pl", PreferenciasSrc),
    atom_concat(Pre, "src/eventos.pl", EventosSrc),
    atom_concat(Pre, "src/replan.pl", ReplanSrc),
    consult(ParamSrc),
    consult(CatSrc),
    consult(LimSrc),
    consult(HisSrc),
    consult(FalSrc),
    consult(RepasosSrc),
    consult(PreSrc),
    consult(TemSrc),
    consult(VerifSrc),
    consult(CandSrc),
    consult(DispSrc),
    consult(PlanSrc),
    consult(SalSrc),
    consult(NivSrc),
    consult(PesosSrc),
    consult(PreferenciasSrc),
    consult(EventosSrc),
    consult(ReplanSrc)
)).

% Al consultarse como biblioteca (tests/all.pl) argv esta vacio y no se
% arranca main/0. Al invocarse como script (`swipl src/main.pl ...`) argv
% lleva el subcomando y main/0 se ejecuta como objetivo principal.
%
% El segundo argumento `main` es el idiom de SWI-Prolog para el objetivo de
% entrada: si main/0 tiene exito el proceso acaba por si solo con codigo 0, y
% si falla o lanza, con codigo distinto de cero. Evita llamar halt/1 dentro
% de initialization/1, que en algunas versiones de SWI-Prolog se propaga como
% excepcion e imprime "ERROR: ... Initialization goal raised exception:" en
% stderr incluso cuando la ejecucion es correcta.
:- initialization((   current_prolog_flag(argv, Argv),
                    Argv = [_|_]
                ->  main
                ;   true
            ), main).

main :-
    catch(main_, Error, reportar_y_salir(Error)).

main_ :-
    current_prolog_flag(argv, Argv),
    dispatch(Argv).

reportar_y_salir(Error) :-
    mensaje_error(Error, Msg),
    format(user_error, 'error: ~w~n', [Msg]),
    halt(1).

mensaje_error(error(dato_invalido(Origen, Linea, Detalle), _), Msg) :- !,
    format(atom(Msg), '~w:~w: ~w', [Origen, Linea, Detalle]).
% El origen del error es el archivo (o su rol) que falta: se nombra tal cual,
% porque el mismo termino lo lanza el catalogo, el historial, la
% disponibilidad, los parametros o el plan vigente.
mensaje_error(error(dato_invalido(Origen, archivo_no_encontrado), _), Msg) :- !,
    format(atom(Msg), 'no se encuentra el archivo: ~w', [Origen]).
mensaje_error(error(dato_invalido(Origen, Detalle), _), Msg) :- !,
    format(atom(Msg), '~w: ~w', [Origen, Detalle]).
mensaje_error(error(sintaxis_archivo(Ruta, Detalle), _), Msg) :- !,
    format(atom(Msg), 'archivo mal formado en ~w: ~w', [Ruta, Detalle]).
mensaje_error(Error, Msg) :-
    with_output_to(string(Msg), print_message(error, Error)).

dispatch([]) :-
    throw(error(dato_invalido(argumentos, subcomando_faltante), _)).
dispatch([catalogo|Opts]) :-
    !,
    cmd_catalogo(Opts).
dispatch([intentos|Opts]) :-
    !,
    cmd_intentos(Opts).
dispatch([temas|Opts]) :-
    !,
    cmd_temas(Opts).
dispatch([candidatos|Opts]) :-
    !,
    cmd_candidatos(Opts).
dispatch([parametros|Opts]) :-
    !,
    cmd_parametros(Opts).
dispatch([plan|Opts]) :-
    !,
    cmd_plan(Opts).
dispatch([replanificar|Opts]) :-
    !,
    cmd_replanificar(Opts).
dispatch([Sub|_]) :-
    throw(error(dato_invalido(argumentos, subcomando_desconocido(Sub)), _)).

% Raíz del proyecto: directorio que contiene src/ (padre del directorio de este archivo).
project_root(Root) :-
    source_file(dummy, SrcFile),
    absolute_file_name(SrcFile, AbsFile),
    file_directory_name(AbsFile, SrcDir),
    file_directory_name(SrcDir, Root).

dummy.

% Resuelve Path contra el directorio de trabajo, salvo que ya sea absoluta.
% Las rutas absolutas se devuelven tal cual.
resolve(Path, Full) :-
    (   is_absolute_file_name(Path)
    ->  Full = Path
    ;   working_directory(CWD, CWD),
        directory_file_path(CWD, Path, Full)
    ).

% Nombres de rutas que forma el contexto.
nombre_ruta(historial). nombre_ruta(disponibilidad). nombre_ruta(prerrequisitos).
nombre_ruta(verificaciones). nombre_ruta(plan_vigente). nombre_ruta(salida).
nombre_ruta(catalogo). nombre_ruta(parametros).

%% cargar_contexto(+Opciones, +Requeridos, -Ctx)
%% Ctx = ctx{parametros:Par, catalogo:Cat, indice:Idx,
%%           rutas:rutas{historial:R1, disponibilidad:R2,
%%                        prerrequisitos:R3, verificaciones:R4,
%%                        plan_vigente:R5, salida:R6}}
%% Donde cada R es la ruta resuelta o el átomo none si no aplica. Requeridos
%% es la lista de nombres de rutas obligatorias; si falta alguna, lanza
%% error(dato_invalido(Ruta, archivo_no_encontrado), _).
cargar_contexto(Opciones, Requeridos, Ctx) :-
    rutas_resueltas(Opciones, Rutas),
    maplist(chequear_requerido(Rutas), Requeridos),
    ruta_de(Rutas, parametros, ParamPath),
    (   ParamPath = none ->
        throw(error(dato_invalido(parametros, archivo_no_encontrado), _))
    ;   cargar_parametros(ParamPath, Par)
    ),
    ruta_de(Rutas, catalogo, CatPath),
    (   CatPath = none ->
        throw(error(dato_invalido(catalogo, archivo_no_encontrado), _))
    ;   cargar_catalogo(CatPath, Cat)
    ),
    (   problemas_lista(Cat, Lista) -> true
    ;   Lista = []
    ),
    indice_catalogo(Lista, Idx),
    ruta_de(Rutas, historial, Historial),
    ruta_de(Rutas, disponibilidad, Disponibilidad),
    ruta_de(Rutas, prerrequisitos, Prerrequisitos),
    ruta_de(Rutas, verificaciones, Verificaciones),
    ruta_de(Rutas, plan_vigente, PlanVigente),
    ruta_de(Rutas, salida, Salida),
    dict_create(Ctx, ctx, [parametros:Par, catalogo:Cat, indice:Idx,
        rutas:rutas{historial:Historial, disponibilidad:Disponibilidad,
                    prerrequisitos:Prerrequisitos, verificaciones:Verificaciones,
                    plan_vigente:PlanVigente, salida:Salida}]).

rutas_resueltas([], []).
rutas_resueltas(Opciones, Rutas) :-
    include(nombre_ruta_opcion, Opciones, SoloRutas),
    maplist(resolver_una_ruta, SoloRutas, Rutas).

nombre_ruta_opcion(Nombre=_) :- nombre_ruta(Nombre).

resolver_una_ruta(Nombre=none, Nombre=none) :- true.
resolver_una_ruta(Nombre=Ruta0, Nombre=Camino) :-
    Ruta0 \== none,
    resolve(Ruta0, Camino).

chequear_requerido(Rutas, Nombre) :-
    (   member(Nombre=Ruta, Rutas) ->
        (   Ruta = none ->
            throw(error(dato_invalido(Nombre, archivo_no_encontrado), _))
        ;   exists_file(Ruta) -> true
        ;   throw(error(dato_invalido(Ruta, archivo_no_encontrado), _))
        )
    ;   throw(error(dato_invalido(Nombre, archivo_no_encontrado), _))
    ).

ruta_de(Rutas, Nombre, Camino) :-
    (   member(Nombre=Camino, Rutas) -> true ; Camino = none ).



% Analiza las opciones de los subcomandos de F0. Cualquier opción desconocida,
% bandera sin valor o bandera repetida emite 'error:' en user_error y termina
% con halt(1). Una bandera repetida (p. ej. --nivel 1200 --nivel 999) no gana
% la primera en silencio: produce 'error: opción repetida: --<bandera>'.
parse_opts(Opts, KV) :- parse_opts(Opts, [], KV).

parse_opts([], _, []).
parse_opts([Flag, V|R], Seen, KV) :-
    atom(Flag), sub_atom(Flag, 0, 1, _, '-'),
    option_name(Flag, Name), !,
    (   member(Name, Seen) ->
        throw(error(dato_invalido(argumentos, opcion_repetida(Flag)), _))
    ;   true
    ),
    parse_opts(R, [Name|Seen], KV1),
    KV = [Name=V|KV1].
parse_opts([Flag|_], _, _) :-
    (   atom(Flag), sub_atom(Flag, 0, 1, _, '-') ->
        throw(error(dato_invalido(argumentos, opcion_desconocida_o_bandera_sin_valor(Flag)), _))
    ;   throw(error(dato_invalido(argumentos, argumento_inesperado(Flag)), _))
    ).

option_name('--catalogo', catalogo).
option_name('--problema', problema).
option_name('--parametros', parametros).
option_name('--historial', historial).
option_name('--prerrequisitos', prerrequisitos).
option_name('--resueltos', resueltos).
option_name('--nivel', nivel).
option_name('--disponibilidad', disponibilidad).
option_name('--salida', salida).
option_name('--hoy', hoy).
option_name('--dias', dias).
option_name('--verificaciones', verificaciones).
option_name('--plan-vigente', plan_vigente).
option_name('--json', json).

opt_default(Key, KV, Def, Value) :-
    (   member(Key=Value, KV) -> true
    ;   Value = Def
    ).

% Subcomando `catalogo`. Sin --problema imprime el resumen; con --problema <id>
% imprime nombre, rating, tags, enlace y límite de ese problema.
cmd_catalogo(Opts) :-
    parse_opts(Opts, KV),
    project_root(Root),
    atom_concat(Root, "/", Prefix),
    opt_default(catalogo, KV, 'datos/catalogo.json', CatPath0),
    opt_default(problema, KV, none, Problema),
    opt_default(parametros, KV, 'config/parametros.pl', ParamPath0),
    (   member(catalogo=_, KV) -> KV1 = KV
    ;   atom_concat(Prefix, CatPath0, CatPath),
        KV1 = [catalogo=CatPath|KV]
    ),
    (   member(parametros=_, KV1) -> KV2 = KV1
    ;   atom_concat(Prefix, ParamPath0, ParamPath),
        KV2 = [parametros=ParamPath|KV1]
    ),
    cargar_contexto(KV2, [catalogo, parametros], Ctx),
    get_dict(parametros, Ctx, Par),
    get_dict(catalogo, Ctx, Cat),
    (   problemas_lista(Cat, _) -> true
    ;
        throw(error(dato_invalido(CatPath0, catalogo_sin_result_problems), _))
    ),
    (   Problema \== none ->
        % 1) Búsqueda del problema (separada de rating/límite).
        problema_o_error(Cat, Problema, P),
        % 2) Consulta de rating del problema encontrado.
        (   problema_rating(P, Rating) ->
            % 3) Consulta de límite para ese rating.
            (   limite_por_rating(Par, Rating, Limite) ->
                problema_nombre(P, Nombre),
                problema_tags(P, Tags),
                problema_enlace(P, Enlace),
                format('nombre: ~s~nrating: ~w~ntags: ~w~nenlace: ~s~nlimite: ~w~n', [Nombre, Rating, Tags, Enlace, Limite]),
                true
            ;
                throw(error(dato_invalido(parametros, rating_sin_tramo(Rating)), _))
            )
        ;
            throw(error(dato_invalido(catalogo, problema_sin_rating(Problema)), _))
        )
    ;
        resumen_catalogo(Cat, ConRating, SinRating, min_max(Min, Max)),
        format('problemas con rating: ~w~nexcluidos sin rating: ~w~nrating min: ~w~nrating max: ~w~n', [ConRating, SinRating, Min, Max]),
        true
    ).

% Subcomando `intentos` (F0-02). Lee un historial de intentos y, para cada
% intento, imprime una línea con fecha, problema, veredicto y motivos.
% Requiere --catalogo y --historial. Todo error escribe en stderr y sale con
% código 1.
cmd_intentos(Opts) :-
    parse_opts(Opts, KV),
    (   member(catalogo=CatPath0, KV) -> true
    ;   throw(error(dato_invalido(argumentos, falta_catalogo), _))
    ),
    (   member(historial=HistPath0, KV) -> true
    ;   throw(error(dato_invalido(argumentos, falta_historial), _))
    ),
    (   member(catalogo=_, KV) -> KV1 = KV ; KV1 = [catalogo=CatPath0|KV] ),
    project_root(Root),
    atom_concat(Root, "/", Prefix),
    (   member(historial=_, KV1) -> KV2 = KV1 ; KV2 = [historial=HistPath0|KV1] ),
    (   member(parametros=_, KV2) -> KV3 = KV2
    ;   atom_concat(Prefix, 'config/parametros.pl', ParamPath),
        KV3 = [parametros=ParamPath|KV2]
    ),
    opt_default(json, KV3, none, Json0),
    cargar_contexto(KV3, [catalogo, historial, parametros], Ctx),
    get_dict(parametros, Ctx, Par),
    get_dict(indice, Ctx, Idx),
    get_dict(rutas, Ctx, Rutas),
    get_dict(historial, Rutas, HistPath),
    leer_historial(HistPath, Intentos),
    veredictos_de_intentos(Par, Intentos, Idx, Veredictos),
    (   Json0 = none ->
        maplist(imprimir_veredicto, Veredictos)
    ;
        maplist(intento_a_json, Veredictos, Objs),
        json_write(user_output, Objs, [width(0)]),
        format('~n')
    ),
    true.

imprimir_veredicto(veredicto(Fecha, Problema, Veredicto, Motivos)) :-
    (   Motivos = [] ->
        format('~w, ~s, ~w~n', [Fecha, Problema, Veredicto])
    ;
        motivos_string(Motivos, S),
        format('~w, ~s, ~w, ~s~n', [Fecha, Problema, Veredicto, S])
    ).

% Subcomando `temas` (F0-03). Para cada tema del catálogo imprime su estado
% (sin_datos, debil, en_progreso, dominado) y si es trabajable (todos sus
% ancestros de prerrequisitos cubiertos). Requiere --catalogo,
% --prerrequisitos y --historial.
cmd_temas(Opts) :-
    parse_opts(Opts, KV),
    (   member(catalogo=CatPath0, KV) -> true
    ;   throw(error(dato_invalido(argumentos, falta_catalogo), _))
    ),
    (   member(prerrequisitos=PrePath0, KV) -> true
    ;   throw(error(dato_invalido(argumentos, falta_prerrequisitos), _))
    ),
    (   member(historial=HistPath0, KV) -> true
    ;   throw(error(dato_invalido(argumentos, falta_historial), _))
    ),
    (   member(catalogo=_, KV) -> KV1 = KV ; KV1 = [catalogo=CatPath0|KV] ),
    (   member(prerrequisitos=_, KV1) -> KV2 = KV1 ; KV2 = [prerrequisitos=PrePath0|KV1] ),
    project_root(Root),
    atom_concat(Root, "/", Prefix),
    (   member(historial=_, KV2) -> KV3 = KV2 ; KV3 = [historial=HistPath0|KV2] ),
    (   member(parametros=_, KV3) -> KV4 = KV3
    ;   atom_concat(Prefix, 'config/parametros.pl', ParamPath),
        KV4 = [parametros=ParamPath|KV3]
    ),
    opt_default(json, KV4, none, Json0),
    cargar_contexto(KV4, [catalogo, prerrequisitos, historial, parametros], Ctx),
    get_dict(parametros, Ctx, Par),
    get_dict(catalogo, Ctx, Cat),
    get_dict(indice, Ctx, Idx),
    get_dict(rutas, Ctx, Rutas),
    get_dict(prerrequisitos, Rutas, PrePath),
    get_dict(historial, Rutas, HistPath),
    leer_prerrequisitos(PrePath, Pares),
    ciclo_prerrequisitos(Pares, Ciclo),
    (   Ciclo \= [] ->
        atomic_list_concat(Ciclo, ' -> ', CicloStr),
        throw(error(dato_invalido(PrePath, ciclo_en_prerrequisitos(CicloStr)), _))
    ;   true
    ),
    leer_historial(HistPath, Intentos),
    temas_del_catalogo(Par, Cat, Temas),
    (   Json0 = none ->
        maplist(imprimir_estado_tema(Par, Intentos, Idx, Pares), Temas)
    ;
        maplist(tema_a_json(Par, Intentos, Idx, Pares), Temas, Objs),
        json_write(user_output, Objs, [width(0)]),
        format('~n')
    ),
    true.

imprimir_estado_tema(Par, Intentos, Idx, Pares, Tema) :-
    veredictos_por_tema(Par, Tema, Intentos, Idx, Veredictos),
    length(Veredictos, NumIntentos),
    estado_tema(Par, Veredictos, Estado),
    (   tema_es_trabajable(Par, Tema, Pares, Intentos, Idx) -> Trabajable = si
    ;   Trabajable = no
    ),
    format('tema: ~s estado: ~w intentos: ~w trabajable: ~w~n', [Tema, Estado, NumIntentos, Trabajable]).

% Un tema es trabajable si todos sus ancestros (prerrequisitos directos e
% indirectos) tienen un estado cubierto (dominado o en_progreso).
tema_es_trabajable(Par, Tema, Pares, Intentos, Idx) :-
    tema_ancestros(Tema, Pares, Ancestros),
    (   Ancestros = [] -> true
    ;   maplist(ancestro_estado_cubierto(Par, Intentos, Idx), Ancestros)
    ).

ancestro_estado_cubierto(Par, Intentos, Idx, Ancestro) :-
    veredictos_por_tema(Par, Ancestro, Intentos, Idx, AV),
    estado_tema(Par, AV, AE),
    tema_cubierto(AE).

% Subcomando `candidatos` (F0-04). --nivel es obligatorio; el resto de rutas
% usa los valores por defecto de la fase. El tiempo empieza con los datos ya
% cargados y termina al obtener la lista seleccionada.
cmd_candidatos(Opts) :-
    parse_opts(Opts, KV),
    project_root(Root),
    atom_concat(Root, "/", Prefix),
    (   member(nivel=NivelAtom, KV) -> true
    ;   throw(error(dato_invalido(argumentos, falta_nivel), _))
    ),
    (   atom_string(NivelAtom, NivelString),
        number_string(Nivel, NivelString),
        integer(Nivel),
        must_be(integer, Nivel),
        Nivel >= 0 -> true
    ;   throw(error(dato_invalido(argumentos, nivel_no_entero_o_negativo(NivelAtom)), _))
    ),
    opt_default(catalogo, KV, 'datos/catalogo.json', CatPath0),
    opt_default(prerrequisitos, KV, 'datos/prerrequisitos.csv', PrePath0),
    opt_default(historial, KV, 'datos/historial.csv', HistPath0),
    opt_default(resueltos, KV, 'datos/resueltos.txt', ResPath0),
    opt_default(json, KV, none, Json0),
    (   member(catalogo=_, KV) -> KV1 = KV
    ;   atom_concat(Prefix, CatPath0, CatPath),
        KV1 = [catalogo=CatPath|KV]
    ),
    (   member(prerrequisitos=_, KV1) -> KV2 = KV1
    ;   atom_concat(Prefix, PrePath0, PrePath),
        KV2 = [prerrequisitos=PrePath|KV1]
    ),
    (   member(historial=_, KV2) -> KV3 = KV2
    ;   atom_concat(Prefix, HistPath0, HistPath),
        KV3 = [historial=HistPath|KV2]
    ),
    (   member(parametros=_, KV3) -> KV4 = KV3
    ;   atom_concat(Prefix, 'config/parametros.pl', ParamPath),
        KV4 = [parametros=ParamPath|KV3]
    ),
    % El default de --resueltos se ancla a la raiz del proyecto como los
    % demas defaults; si el usuario lo pasa explicito se usa tal cual. Antes
    % se resolvia contra el directorio de trabajo: desde otro directorio el
    % archivo no se encontraba y la exclusion se perdia en silencio.
    (   member(resueltos=_, KV4) -> ResPath = ResPath0
    ;   atom_concat(Prefix, ResPath0, ResPath)
    ),
    cargar_contexto(KV4, [catalogo, prerrequisitos, historial, parametros], Ctx),
    get_dict(parametros, Ctx, Par),
    get_dict(catalogo, Ctx, Cat),
    get_dict(indice, Ctx, Idx),
    get_dict(rutas, Ctx, Rutas),
    get_dict(prerrequisitos, Rutas, PrePath),
    get_dict(historial, Rutas, HistPath),
    leer_prerrequisitos(PrePath, Pares),
    ciclo_prerrequisitos(Pares, Ciclo),
    (   Ciclo = [] -> true
    ;   atomic_list_concat(Ciclo, ' -> ', CicloStr),
        throw(error(dato_invalido(PrePath, ciclo_en_prerrequisitos(CicloStr)), _))
    ),
    leer_historial(HistPath, Intentos),
    leer_resueltos_opcional(ResPath, Resueltos),
    get_time(T0),
    temas_del_catalogo(Par, Cat, Temas),
    maplist(estado_de_tema_candidatos(Par, Intentos, Idx), Temas, Estados),
    problemas_candidatos(Par, Cat, Intentos, Resueltos, Pares, Estados, Nivel, Candidatos),
    get_time(T1),
    Ms is round((T1 - T0) * 1000),
    (   Json0 = none ->
        maplist(imprimir_candidato, Candidatos),
        length(Candidatos, Total),
        format('total: ~w~nmilisegundos: ~w~n', [Total, Ms])
    ;
        maplist([C,O]>>candidato_a_json(Par,C,O), Candidatos, Objs),
        json_write(user_output, Objs, [width(0)]),
        format('~n')
    ),
    true.

estado_de_tema_candidatos(Par, Intentos, Idx, Tema, estado(Tema, Estado)) :-
    veredictos_por_tema(Par, Tema, Intentos, Idx, Veredictos),
    estado_tema(Par, Veredictos, Estado).

estado_de_tema_con_verifs(Par, Intentos, Idx, Verificaciones, Tema, estado(Tema, Estado)) :-
    estado_tema_con_verificaciones(Par, Tema, Intentos, Idx, Verificaciones, Estado).
% Subcomando `plan`: genera un plan de N días válido con restricciones CLP(FD).
% Opciones: --catalogo, --prerrequisitos, --historial, --resueltos,
%           --disponibilidad, --parametros, --nivel (opcional; se deduce si se omite),
%           --hoy (obligatorio), --dias (opcional, usa dias_por_defecto).
cmd_plan(Opts) :-
    parse_opts(Opts, KV),
    project_root(Root),
    atom_concat(Root, "/", Prefix),
    opt_default(nivel, KV, none, NivelStr0),
    (   NivelStr0 = none ->
        true
    ;
        (   atom_number(NivelStr0, Nivel),
            integer(Nivel) ->
            (   Nivel < 0 ->
                throw(error(dato_invalido(argumentos, nivel_negativo(NivelStr0)), _))
            ;   true
            )
        ;   throw(error(dato_invalido(argumentos, nivel_no_entero(NivelStr0)), _))
        )
    ),
    (   member(hoy=Hoy, KV) ->
        validar_fecha_iso(Hoy)
    ;
        throw(error(dato_invalido(argumentos, falta_hoy_en_plan), _))
    ),
    opt_default(catalogo, KV, 'datos/catalogo.json', CatPath0),
    opt_default(prerrequisitos, KV, 'datos/prerrequisitos.csv', PrePath0),
    opt_default(historial, KV, 'datos/historial.csv', HisPath0),
    opt_default(resueltos, KV, 'datos/resueltos.txt', ResPath0),
    opt_default(disponibilidad, KV, 'datos/disponibilidad.csv', DispPath0),
    opt_default(dias, KV, none, DiasStr0),
    opt_default(json, KV, none, Json0),
    % Validar --días explícito antes de cargar_contexto (mantiene el orden
    % de errores original: días se comprueba antes de disponibilidad).
    (   DiasStr0 \== none ->
        (   atom_number(DiasStr0, Dias),
            integer(Dias),
            Dias > 0 -> true
        ;   throw(error(dato_invalido(argumentos, dias_invalidos(DiasStr0)), _))
        )
    ;   true
    ),
    (   member(catalogo=_, KV) -> KV1 = KV
    ;   atom_concat(Prefix, CatPath0, CatPath),
        KV1 = [catalogo=CatPath|KV]
    ),
    (   member(prerrequisitos=_, KV1) -> KV2 = KV1
    ;   atom_concat(Prefix, PrePath0, PrePath),
        KV2 = [prerrequisitos=PrePath|KV1]
    ),
    (   member(historial=_, KV2) -> KV3 = KV2
    ;   atom_concat(Prefix, HisPath0, HisPath),
        KV3 = [historial=HisPath|KV2]
    ),
    (   member(disponibilidad=_, KV3) -> KV4 = KV3
    ;   atom_concat(Prefix, DispPath0, DispPath),
        KV4 = [disponibilidad=DispPath|KV3]
    ),
    atom_concat(Prefix, 'config/parametros.pl', ParamPath),
    (   member(parametros=_, KV4) -> KV5 = KV4
    ;   atom_concat(Prefix, 'config/parametros.pl', ParamPath),
        KV5 = [parametros=ParamPath|KV4]
    ),
    % El default de --resueltos se ancla a la raiz del proyecto como los
    % demas defaults; si el usuario lo pasa explicito se usa tal cual.
    (   member(resueltos=_, KV5) -> ResPath = ResPath0
    ;   atom_concat(Prefix, ResPath0, ResPath)
    ),
    cargar_contexto(KV5, [catalogo, prerrequisitos, historial, disponibilidad, parametros], Ctx),
    get_dict(parametros, Ctx, Par),
    get_dict(catalogo, Ctx, Cat),
    get_dict(indice, Ctx, Idx),
    get_dict(rutas, Ctx, Rutas),
    get_dict(prerrequisitos, Rutas, PrePath),
    get_dict(historial, Rutas, HisPath),
    get_dict(disponibilidad, Rutas, DispPath),
    opt_default(salida, KV, none, SalidaStr0),
    opt_default(verificaciones, KV, none, VerifPath0),
    (   DiasStr0 = none ->
        dias_por_defecto(Par, Dias)
    ;
        (   atom_number(DiasStr0, Dias),
            integer(Dias),
            Dias > 0 -> true
        ;   throw(error(dato_invalido(argumentos, dias_invalidos(DiasStr0)), _))
        )
    ),
    leer_prerrequisitos(PrePath, Pares),
    (   ciclo_prerrequisitos(Pares, Ciclo),
        Ciclo \== [] ->
        throw(error(dato_invalido(PrePath, ciclo_en_prerrequisitos(Ciclo)), _))
    ;   true
    ),
    leer_historial(HisPath, Intentos),
    leer_resueltos_opcional(ResPath, Resueltos),
    % Lectura opcional de verificaciones de dominio (F3-02). Sin la bandera,
    % Verificaciones = [] y todo funciona como hasta ahora. Si se pasa una
    % ruta inexistente, error: y halt(1) (a diferencia de --resueltos, que es
    % opcional silencioso).
    (   VerifPath0 == none ->
        Verificaciones = []
    ;   resolve(VerifPath0, VerifPath),
        leer_verificaciones(VerifPath, Verificaciones)
    ),
    % Nivel: --nivel se respeta (override compatible con F0); si no se pasa,
    % se deduce del historial (mediana de aciertos nuevos o nivel_inicial).
    (   NivelStr0 = none ->
        nivel_del_historial(Par, Intentos, Idx, Nivel)
    ;
        true
    ),
    leer_disponibilidad(DispPath, DisponibilidadLista),
    fechas_de_plan(Hoy, Dias, Fechas),
    maplist(verificar_fecha_disponible(DisponibilidadLista), Fechas),
    obtener_disponibles(Fechas, DisponibilidadLista, Disponibles),
    temas_del_catalogo(Par, Cat, TodosTemas),
    maplist(estado_de_tema_con_verifs(Par, Intentos, Idx, Verificaciones), TodosTemas, Estados),
    problemas_candidatos(Par, Cat, Intentos, Resueltos, Pares, Estados, Nivel, Candidatos),
    % Puente A (F2-03): los problemas ya resueltos no entran como repaso por
    % fallos antiguos (AC1.4). lista_repasos/3 no se toca.
    excluir_resueltos(Intentos, Resueltos, IntentosFiltrados),
    lista_repasos(Par, IntentosFiltrados, Cat, Repasos0),
    predsort(orden_repaso_fecha, Repasos0, RepasosOrdenados),
    maplist(repaso_a_candidato(Par), RepasosOrdenados, RepasosCand),
    CtxEventos = ctx_eventos(Cat, Intentos, Resueltos, Estados, Pares, Nivel, Verificaciones),
    eventos_de_plan_avisos(Par, Dias, Fechas, Disponibles, CtxEventos, Idx,
                           Eventos, Avisos, EventosMeta),
    asignar_por_preferencia_eventos(Par, Dias, Fechas, Disponibles, Candidatos,
                                    RepasosCand, RepasosOrdenados, Eventos,
                                    Estados, Pares, Nivel, PlanDias),
    % M5: avisos de los repasos del plan que nunca se asignaron (falta de hueco).
    avisos_repasos_no_asignados(RepasosCand, PlanDias, AvisosRepasos),
    append(Avisos, AvisosRepasos, AvisosTotales),
    % RF-8.6: lista de problemas hechos (intento Fecha >= Hoy o --resueltos),
    % calculada con los datos ya leídos (sin releer archivos).
    problemas_hechos(Intentos, Resueltos, Hoy, Hechos),
    Ctx0 = salida_ctx{hoy:Hoy, nivel:Nivel, plan_dias:PlanDias, candidatos:Candidatos, cat:Cat, estados:Estados, par:Par,
                      repasos_completos:RepasosOrdenados, eventos_meta:EventosMeta, avisos:AvisosTotales, hechos:Hechos},
    % --json: un único documento JSON canónico por stdout; sin él, la salida
    % humana de siempre. Son ortogonales: --salida escribe el archivo en ambos
    % casos (la GUI pide --json para leer stdout y --salida para guardar).
    (   Json0 = none ->
        maplist(imprimir_aviso, AvisosTotales),
        maplist(imprimir_dia(Par, Cat, Estados, EventosMeta), PlanDias)
    ;
        plan_a_json(Ctx0, JsonTerm),
        json_write(user_output, JsonTerm, [width(0)]),
        format('~n')
    ),
    (   SalidaStr0 = none ->
        true
    ;
        resolve(SalidaStr0, SalidaPath),
        escribir_plan(Ctx0, SalidaPath)
    ),
    true.

% ===========================================================================
% Subcomando `replanificar` (RF-8.1-8.5, RF-8.7) - issue F3-05.
% Lee el plan vigente, conserva los dias pasados y reasigna los pendientes
% a los dias restantes desde --hoy.
% ===========================================================================

cmd_replanificar(Opts) :-
    parse_opts(Opts, KV),
    project_root(Root),
    atom_concat(Root, "/", Prefix),
    % --plan-vigente obligatorio.
    (   member(plan_vigente=PlanVigPath0, KV) -> true
    ;   throw(error(dato_invalido(argumentos, falta_plan_vigente), _))
    ),
    % --hoy obligatorio y validado (fecha ISO completa).
    (   member(hoy=HoyRaw, KV) ->
        validar_fecha_iso(HoyRaw),
        atom_string(HoyAtom, HoyRaw)
    ;   throw(error(dato_invalido(argumentos, falta_hoy_en_replan), _))
    ),
    % --dias opcional (none por defecto). Si se pasa, entero >= 1.
    opt_default(dias, KV, none, DiasStr0),
    (   DiasStr0 = none -> DiasLimit = none
    ;   (   atom_number(DiasStr0, DiasLimit),
            integer(DiasLimit),
            DiasLimit >= 1
        ->  true
        ;   throw(error(dato_invalido(argumentos, dias_invalidos(DiasStr0)), _))
        )
    ),
    opt_default(nivel, KV, none, NivelStr0),
    opt_default(resueltos, KV, none, ResPath0),
    opt_default(salida, KV, none, SalidaStr0),
    opt_default(verificaciones, KV, none, VerifPath0),
    opt_default(json, KV, none, Json0),
    (   member(catalogo=_, KV) -> KV1 = KV
    ;   atom_concat(Prefix, 'datos/catalogo.json', CatPath),
        KV1 = [catalogo=CatPath|KV]
    ),
    (   member(prerrequisitos=_, KV1) -> KV2 = KV1
    ;   atom_concat(Prefix, 'datos/prerrequisitos.csv', PrePath),
        KV2 = [prerrequisitos=PrePath|KV1]
    ),
    (   member(plan_vigente=_, KV2) -> KV3 = KV2 ; KV3 = [plan_vigente=PlanVigPath0|KV2] ),
    (   member(parametros=_, KV3) -> KV4 = KV3
    ;   atom_concat(Prefix, 'config/parametros.pl', ParamPath),
        KV4 = [parametros=ParamPath|KV3] ),
    (   member(historial=_, KV4) -> KV5 = KV4 ; KV5 = [historial=HisPath0|KV4] ),
    (   member(disponibilidad=_, KV5) -> KV6 = KV5 ; KV6 = [disponibilidad=none|KV5] ),
    % El default de --resueltos se ancla a la raiz del proyecto como los
    % demas defaults; si el usuario lo pasa explicito se usa tal cual.
    (   member(resueltos=_, KV6) -> ResPath = ResPath0
    ;   atom_concat(Prefix, ResPath0, ResPath)
    ),
    cargar_contexto(KV6, [catalogo, prerrequisitos, plan_vigente, parametros], Ctx),
    get_dict(parametros, Ctx, Par),
    get_dict(catalogo, Ctx, Cat),
    get_dict(indice, Ctx, Idx),
    get_dict(rutas, Ctx, Rutas),
    get_dict(prerrequisitos, Rutas, PrePath),
    get_dict(historial, Rutas, HisPath),
    get_dict(disponibilidad, Rutas, DispPath),
    get_dict(verificaciones, Rutas, VerifPath),
    get_dict(plan_vigente, Rutas, PlanVigPath),
    leer_prerrequisitos(PrePath, Pares),
    (   ciclo_prerrequisitos(Pares, Ciclo),
        Ciclo \== [] ->
        throw(error(dato_invalido(PrePath, ciclo_en_prerrequisitos(Ciclo)), _))
    ;   true
    ),
    % Historial opcional (none -> []).
    (   HisPath = none ->
        Intentos = []
    ;   (   exists_file(HisPath) ->
            leer_historial(HisPath, Intentos)
        ;
            throw(error(dato_invalido(HisPath, archivo_no_encontrado), _))
        )
    ),
    % Resueltos opcional (silencioso si no existe).
    (   ResPath0 = none ->
        Resueltos = []
    ;   leer_resueltos_opcional(ResPath, Resueltos)
    ),
    % Verificaciones opcional (si se pasa ruta inexistente -> error).
    (   VerifPath = none ->
        Verificaciones = []
    ;   leer_verificaciones(VerifPath, Verificaciones)
    ),
    % Disponibilidad opcional para el plan vigente (none -> DispPares = []).
    (   DispPath = none ->
        DispPares = []
    ;   (   exists_file(DispPath) ->
            leer_disponibilidad(DispPath, DispPares)
        ;
            throw(error(dato_invalido(DispPath, archivo_no_encontrado), _))
        )
    ),
    % Leer el plan vigente.
    leer_plan_vigente(PlanVigPath, plan_vigente(PlanVigHoyAtom, NivelPlanVig, DiasVig, AvisosOrig)),
    % Nivel: --nivel se respeta; si none, usa el del plan vigente.
    (   NivelStr0 = none -> NivelReplan = NivelPlanVig
    ;   (   atom_number(NivelStr0, NivelReplan),
            integer(NivelReplan),
            NivelReplan >= 0
        ->  true
        ;   throw(error(dato_invalido(argumentos, nivel_no_entero_o_negativo(NivelStr0)), _))
        )
    ),
    % Separar dias pasados / restantes y construir pendientes.
    excluir_resueltos(Intentos, Resueltos, IntentosFiltrados),
    construir_pendientes(Par, DiasVig, IntentosFiltrados, Resueltos, Cat,
                         HoyAtom, PlanVigHoyAtom,
                         DiasPasados, DiasRestantesVig,
                         PendRepasosIds, PendNuevosIds, HechosTotal, AvisosDup),
    % Si no quedan dias restantes desde Hoy -> error (RF-8.7).
    (   DiasRestantesVig = [] ->
        throw(error(dato_invalido(argumentos, plan_sin_dias_restantes(HoyAtom)), _))
    ;   true
    ),
    % Aplicar --dias: recortar a los primeros min(D, length) dias restantes.
    % tomar_primeros/3 (src/candidatos.pl) es determinista y conserva el orden.
    (   DiasLimit = none ->
        DiasRestantes = DiasRestantesVig
    ;   length(DiasRestantesVig, LRest),
        (   DiasLimit =< LRest ->
            tomar_primeros(DiasRestantesVig, DiasLimit, DiasRestantes)
        ;   DiasRestantes = DiasRestantesVig
        )
    ),
    % Disponibilidad por dia restante.
    dias_restantes_con_disp(DiasRestantes, DispPares, DiasRestantesDisp),
    % Fechas y disponibles para la ventana restante (ordenadas por fecha).
    maplist(dia_restante_fecha, DiasRestantesDisp, FechasRest),
    maplist(dia_restante_disp, DiasRestantesDisp, DispRest),
    length(FechasRest, NRest),
    % Estados actuales con verificaciones (como cmd_plan).
    temas_del_catalogo(Par, Cat, TodosTemas),
    maplist(estado_de_tema_con_verifs(Par, Intentos, Idx, Verificaciones), TodosTemas, Estados),
    % Paso A: eventos regenerados para la ventana restante (D10).
    % Los problemas ya hechos (historial o resueltos) nunca entran en un evento.
    append(Resueltos, HechosTotal, ExclEv0),
    sort(ExclEv0, ExclEv),
    CtxEventos = ctx_eventos(Cat, Intentos, ExclEv, Estados, Pares, NivelReplan, Verificaciones),
    eventos_de_plan_avisos(Par, NRest, FechasRest, DispRest, CtxEventos, Idx,
                           Eventos, AvisosEv, EventosMeta),
    % Un problema no puede salir a la vez dentro de un evento y como nuevo
    % pendiente: se quitan de los pendientes los ids ya elegidos en los eventos.
    items_de_eventos(Eventos, ProbsEventos),
    excluir_ids(PendNuevosIds, ProbsEventos, PendNuevosSinEv),
    % Asigna los pendientes (repasos y nuevos) en la ventana restante,
    % respetando los eventos anclados, los cupos y la prioridad de debiles.
    replan_ventana(Par, NRest, FechasRest, DispRest, Cat, Intentos, Resueltos, HechosTotal,
                   Estados, Pares, NivelReplan,
                   PendRepasosIds, PendNuevosSinEv, Eventos,
                   PlanRestFinal, RepasosCompletos, _AvisosInt, AvisosPend),
    % Ajustar numeros de dia de PlanRestFinal a los DiaNum originales.
    % PlanRestFinal usa dia 1..NRest; mapear al D-esimo dia de DiasRestantesDisp.
    ajustar_dias_plan(PlanRestFinal, DiasRestantesDisp, PlanRestAjustado),
    % RF-8.6: estado de los items nuevos/reasignados (intento Fecha >= HoyAtom).
    problemas_hechos(Intentos, Resueltos, HoyAtom, HechosRest),
    % Combinar dias pasados (exactos del plan vigente) + dias restantes (JSON).
    dias_pasados_json(DiasPasados, DiasPasadosJson),
    dias_restantes_json(Par, Cat, Estados, EventosMeta, RepasosCompletos, HechosRest,
                        PlanRestAjustado, HoyAtom, DiasRestantesJson),
    append(DiasPasadosJson, DiasRestantesJson, DiasTodosJson),
    % Avisos combinados (incluye los del plan vigente original).
    append(AvisosOrig, AvisosDup, AvisosTmp1),
    append(AvisosTmp1, AvisosEv, AvisosTmp2),
    append(AvisosTmp2, AvisosPend, Avisos),
    % Salida: sin --json, avisos por stderr y dias por stdout (salida humana);
    % con --json, un único documento JSON canónico por stdout. --salida
    % escribe el archivo en ambos casos (ortogonal a --json, como en plan).
    plan_replanificado_dict(HoyAtom, NivelReplan, DiasTodosJson, Avisos, DictPlan),
    (   Json0 = none ->
        maplist(imprimir_aviso, Avisos),
        maplist(imprimir_dia(Par, Cat, Estados, EventosMeta), PlanRestAjustado)
    ;
        json_write(user_output, DictPlan, [width(0)]),
        format('~n')
    ),
    (   SalidaStr0 = none ->
        true
    ;
        resolve(SalidaStr0, SalidaPath),
        escribir_json_dict(DictPlan, SalidaPath)
    ),
    true.

% --- Helpers de replanificar ---
dia_restante_fecha(dia_restante(_, F, _, _, _), F).
dia_restante_disp(dia_restante(_, _, D, _, _), D).
dias_pasados_json([], []).
dias_pasados_json([dia_vig(_, _, _, _, _, Dict)|Rest], [Dict|RestJ]) :-
    dias_pasados_json(Rest, RestJ).

% ajustar_dias_plan(+PlanRest1..N, +DiasRestantesDisp, -PlanAjustado)
%   Mapea dia D -> el D-esimo elemento de DiasRestantesDisp (DiaNum/Fecha/Disp
%   originales) y recalcula la carga a partir de los ítems asignados.
ajustar_dias_plan([], _, []).
ajustar_dias_plan([dia(D, _F, _Disp, _C, Items)|RestPlan], DiasDisp,
                  [dia(DiaNum, Fecha, DispDia, Carga, Items)|RestA]) :-
    nth1(D, DiasDisp, dia_restante(DiaNum, Fecha, DispDia, _ItemsOrig, _Dict)),
    carga_de_items(Items, Carga),
    ajustar_dias_plan(RestPlan, DiasDisp, RestA).

% dias_restantes_json(+Par, +Cat, +Estados, +EventosMeta, +RepasosCompletos,
%                      +Hechos, +PlanRest, +HoyAtom, -DiasJson)
dias_restantes_json(_Par, _Cat, _Estados, _EventosMeta, _RepasosCompletos,
                    _Hechos, [], _HoyAtom, []).
dias_restantes_json(Par, Cat, Estados, EventosMeta, RepasosCompletos, Hechos,
                    [dia(DiaNum, Fecha, DispDia, Carga, Items)|Rest],
                    HoyAtom, [Dict|RestJ]) :-
    Ctx = salida_ctx{candidatos:[], plan_dias:[], hoy:'', nivel:0, avisos:[],
                     cat:Cat, estados:Estados, par:Par,
                     repasos_completos:RepasosCompletos,
                     eventos_meta:EventosMeta, hechos:Hechos},
    dia_a_json(Ctx, dia(DiaNum, Fecha, DispDia, Carga, Items), Dict),
    dias_restantes_json(Par, Cat, Estados, EventosMeta, RepasosCompletos, Hechos,
                        Rest, HoyAtom, RestJ).

% Valida que Fecha tenga formato ISO YYYY-MM-DD con calendario completo:
% fechas imposibles como 2026-02-31 y signos se rechazan aquí mismo.
validar_fecha_iso(Fecha) :-
    (   fecha_iso_valida(Fecha) -> true
    ;   throw(error(dato_invalido(argumentos, hoy_no_es_fecha_iso(Fecha)), _))
    ).

obtener_disponibles([], _, []).
obtener_disponibles([Fecha|Fechas], Disponibilidad, [Minutos|Rest]) :-
    minutos_de_fecha(Fecha, Disponibilidad, Minutos),
    obtener_disponibles(Fechas, Disponibilidad, Rest).

% F3-03: impresión de día con motivo de evento (si el ítem es de evento).
imprimir_dia(Par, Cat, Estados, EventosMeta, dia(Dia, Fecha, Disponible, Carga, Items)) :-
    format('Día ~w (~s): ~w/~w minutos~n', [Dia, Fecha, Carga, Disponible]),
    (   Items = [] ->
        format('  (sin problemas)~n')
    ;
        maplist(imprimir_item(Par, Cat, Estados, EventosMeta), Items)
    ).

% F3-03: motivo de evento si el ítem pertenece a un evento, si no motivo normal.
imprimir_item(Par, Cat, Estados, EventosMeta, candidato(Id, Rating, Minutos, _Temas, _Grupo)) :-
    problema_o_error(Cat, Id, P),
    problema_nombre(P, Nombre),
    problema_enlace(P, Enlace),
    (   memberchk(evento_item(Id, _TipoEv, MotivoEv), EventosMeta) ->
        Motivo = MotivoEv
    ;   motivo_de_item_impresion(Par, Cat, Estados, Id, Motivo)
    ),
    format('  ~s ~s ~w ~w ~s~n    ~s~n', [Id, Nombre, Rating, Minutos, Enlace, Motivo]).

% F3-03: imprime un aviso por stderr (código de salida siempre 0).
imprimir_aviso(Aviso) :-
    format(user_error, 'aviso: ~s~n', [Aviso]).

% ---------------------------------------------------------------------------
% M5: avisos de repasos del plan que nunca se asignaron (falta de hueco)
% ---------------------------------------------------------------------------

% avisos_repasos_no_asignados(+RepasosCand, +PlanDias, -Avisos)
%   Los ids de RepasosCand que no aparecen en ningún día de PlanDias nunca
%   se asignaron (no cabían en ningún hueco). Por cada uno se emite una
%   entrada `aviso: repaso sin asignar por falta de hueco: <id>`. Código de
%   salida 0; sin falsos positivos (perfil normal sin repasos pendientes ->
%   Avisos = []).
avisos_repasos_no_asignados(RepasosCand, PlanDias, Avisos) :-
    findall(Id, member(candidato(Id, _, _, _, _), RepasosCand), RepasosIds),
    items_ids_de_plan(PlanDias, Asignados),
    excluir_ids(RepasosIds, Asignados, NoAsignados),
    maplist(aviso_repaso_no_asignado, NoAsignados, Avisos).

% items_ids_de_plan(+PlanDias, -Ids): ids de todos los candidatos asignados.
items_ids_de_plan([], []).
items_ids_de_plan([dia(_D, _F, _Disp, _C, Items)|Rest], Todos) :-
    findall(Id, member(candidato(Id, _, _, _, _), Items), IdsDia),
    items_ids_de_plan(Rest, RestIds),
    append(IdsDia, RestIds, Todos).

aviso_repaso_no_asignado(Id, Aviso) :-
    atom_concat('repaso sin asignar por falta de hueco: ', Id, Aviso).

verificar_fecha_disponible(Disponibilidad, Fecha) :-
    (   member(Fecha-_ , Disponibilidad) -> true
    ;
        throw(error(dato_invalido(argumentos, fecha_no_disponible(Fecha)), _))
    ).

motivo_de_item_impresion(Par, Cat, Estados, Id, Motivo) :-
    problema_o_error(Cat, Id, P),
    problema_tags(P, Tags),
    temas_ignorados_lista(Par, Ignorados),
    %% Los ignorados y los tags son átomos normalizados en la carga; se comparan con =.
    findall(T, (member(T, Tags), \+ member(T, Ignorados)), Temas),
    sort(Temas, TemasOrd),
    maplist(estado_de_tema(Estados), TemasOrd, EstadosTema),
    pares_tema_estado(EstadosTema, Pares),
    (   Pares = [] ->
        Motivo = '(sin_tema)'
    ;
        atomic_list_concat(Pares, ", ", ParesStr),
        atom_concat("Temas: ", ParesStr, Motivo)
    ).

estado_de_tema(Estados, Tema, EstadoTerm) :-
    (   member(estado(Tema, Estado), Estados) -> EstadoTerm = estado(Tema, Estado)
    ;   EstadoTerm = estado(Tema, '')
    ),
    !.  % nunca falla: evita que maplist(imprimir_dia,...) se buclee

pares_tema_estado([], []).
pares_tema_estado([estado(Tema, Estado)|Rest], [Par|RestPares]) :-
    atom_concat(Tema, "=", Par1),
    atom_concat(Par1, Estado, Par),
    pares_tema_estado(Rest, RestPares).

imprimir_candidato(candidato(Id, Rating, Minutos, Temas, Grupo)) :-
    temas_para_salida(Grupo, Temas, TemasTexto),
    format('candidato: ~w | rating: ~w | limite: ~w | temas: ~s~n',
           [Id, Rating, Minutos, TemasTexto]).

temas_para_salida(sin_tema, [], '(sin_tema)').
temas_para_salida(con_tema, Temas, Texto) :-
    atomic_list_concat(Temas, ', ', Texto).

% --- JSON de un candidato (--json) ---
candidato_a_json(Par, candidato(Id, Rating, _Minutos, Temas, Grupo), Obj) :-
    temas_para_salida(Grupo, Temas, TemasTexto),
    limite_por_rating(Par, Rating, Limite),
    dict_create(Obj, json, [id=Id, tema=TemasTexto, rating=Rating, limite=Limite,
                            motivo=""]).

% ===========================================================================
% Subcomando `parametros` (S18): expone los parámetros cargados.
% `parametros --json` emite un único documento JSON con todos los parámetros.
% ===========================================================================
cmd_parametros(Opts) :-
    parse_opts(Opts, KV),
    project_root(Root),
    atom_concat(Root, "/", Prefix),
    opt_default(catalogo, KV, 'datos/catalogo.json', CatPath0),
    (   member(catalogo=_, KV) -> KV1 = KV
    ;   atom_concat(Prefix, CatPath0, CatPath),
        KV1 = [catalogo=CatPath|KV]
    ),
    opt_default(parametros, KV1, 'config/parametros.pl', ParamPath0),
    (   member(parametros=_, KV1) -> KV2 = KV1
    ;   atom_concat(Prefix, ParamPath0, ParamPath),
        KV2 = [parametros=ParamPath|KV1]
    ),
    opt_default(json, KV2, none, Json0),
    cargar_contexto(KV2, [catalogo, parametros], Ctx),
    get_dict(parametros, Ctx, Par),
    (   Json0 = none ->
        listar_parametros(Par)
    ;
        json_write(user_output, Par, [width(0)]),
        format('~n')
    ),
    true.

listar_parametros(Par) :-
    dict_pairs(Par, _, Pares),
    maplist(imprimir_parametro, Pares),
    true.

imprimir_parametro(Nombre-Args) :-
    maplist(lista_a_str, Args, Strs),
    atomic_list_concat(Strs, "; ", ArgsStr),
    format('~w: ~s~n', [Nombre, ArgsStr]).

lista_a_str(Lista, Str) :-
    atomic_list_concat(Lista, ", ", Str).
