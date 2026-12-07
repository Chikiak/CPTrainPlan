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
:- use_module(library(clpfd)).

% Carga los módulos de F0-01 a F0-05.
:- initialization((
    project_root(Root),
    atom_concat(Root, "/", Pre),
    atom_concat(Pre, "src/catalogo.pl", CatSrc),
    atom_concat(Pre, "src/limites.pl", LimSrc),
    atom_concat(Pre, "src/historial.pl", HisSrc),
    atom_concat(Pre, "src/fallo.pl", FalSrc),
    atom_concat(Pre, "src/repasos.pl", RepasosSrc),
    atom_concat(Pre, "src/prerrequisitos.pl", PreSrc),
    atom_concat(Pre, "src/temas.pl", TemSrc),
    atom_concat(Pre, "src/candidatos.pl", CandSrc),
    atom_concat(Pre, "src/disponibilidad.pl", DispSrc),
    atom_concat(Pre, "src/plan.pl", PlanSrc),
    atom_concat(Pre, "src/salida.pl", SalSrc),
    atom_concat(Pre, "src/nivel.pl", NivSrc),
    atom_concat(Pre, "src/pesos.pl", PesosSrc),
    atom_concat(Pre, "src/preferencias.pl", PreferenciasSrc),
    consult(CatSrc),
    consult(LimSrc),
    consult(HisSrc),
    consult(FalSrc),
    consult(RepasosSrc),
    consult(PreSrc),
    consult(TemSrc),
    consult(CandSrc),
    consult(DispSrc),
    consult(PlanSrc),
    consult(SalSrc),
    consult(NivSrc),
    consult(PesosSrc),
    consult(PreferenciasSrc)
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
dispatch([plan|Opts]) :-
    !,
    cmd_plan(Opts).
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

% Analiza las opciones de los subcomandos de F0. Cualquier opción desconocida
% o bandera sin valor emite 'error:' en user_error y termina con halt(1).
parse_opts([], []).
parse_opts(['--catalogo', V|R], [catalogo=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--problema', V|R], [problema=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--parametros', V|R], [parametros=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--historial', V|R], [historial=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--prerrequisitos', V|R], [prerrequisitos=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--resueltos', V|R], [resueltos=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--nivel', V|R], [nivel=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--disponibilidad', V|R], [disponibilidad=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--salida', V|R], [salida=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--hoy', V|R], [hoy=V|KV]) :- !, parse_opts(R, KV).
parse_opts(['--dias', V|R], [dias=V|KV]) :- !, parse_opts(R, KV).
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
    (   problemas_lista(Cat, _) -> true
    ;   format(user_error, 'error: el catalogo no contiene result.problems: ~s~n', [CatPath]),
        halt(1)
    ),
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

% Subcomando `temas` (F0-03). Para cada tema del catálogo imprime su estado
% (sin_datos, debil, en_progreso, dominado) y si es trabajable (todos sus
% ancestros de prerrequisitos cubiertos). Requiere --catalogo,
% --prerrequisitos y --historial.
cmd_temas(Opts) :-
    parse_opts(Opts, KV),
    (   member(catalogo=CatPath0, KV) -> true
    ;   format(user_error, 'error: se espera --catalogo <archivo>~n'), halt(1)
    ),
    (   member(prerrequisitos=PrePath0, KV) -> true
    ;   format(user_error, 'error: se espera --prerrequisitos <archivo>~n'), halt(1)
    ),
    (   member(historial=HistPath0, KV) -> true
    ;   format(user_error, 'error: se espera --historial <archivo>~n'), halt(1)
    ),
    resolve(CatPath0, CatPath),
    resolve(PrePath0, PrePath),
    resolve(HistPath0, HistPath),
    opt_default(parametros, KV, 'config/parametros.pl', ParamPath0),
    resolve(ParamPath0, ParamPath),
    (   exists_file(ParamPath) ->
        consult(ParamPath)
    ;
        format(user_error, 'error: no se encuentra el archivo de parámetros: ~s~n', [ParamPath]),
        halt(1)
    ),
    (   exists_file(PrePath) ->
        true
    ;
        format(user_error, 'error: no se encuentra el archivo de prerrequisitos: ~s~n', [PrePath]),
        halt(1)
    ),
    (   exists_file(HistPath) ->
        true
    ;
        format(user_error, 'error: no se encuentra el archivo de historial: ~s~n', [HistPath]),
        halt(1)
    ),
    cargar_catalogo(CatPath, Cat),
    leer_prerrequisitos(PrePath, Pares),
    ciclo_prerrequisitos(Pares, Ciclo),
    (   Ciclo \= [] ->
        atomic_list_concat(Ciclo, ' -> ', CicloStr),
        format(user_error, 'error: ciclo en prerrequisitos (~s): ~s~n', [PrePath, CicloStr]),
        halt(1)
    ;   true
    ),
    leer_historial(HistPath, Intentos),
    temas_del_catalogo(Cat, Temas),
    maplist(imprimir_estado_tema(Intentos, Cat, Pares), Temas),
    halt(0).

imprimir_estado_tema(Intentos, Cat, Pares, Tema) :-
    veredictos_por_tema(Tema, Intentos, Cat, Veredictos),
    length(Veredictos, NumIntentos),
    estado_tema(Veredictos, Estado),
    (   tema_es_trabajable(Tema, Pares, Intentos, Cat) -> Trabajable = si
    ;   Trabajable = no
    ),
    format('tema: ~s estado: ~w intentos: ~w trabajable: ~w~n', [Tema, Estado, NumIntentos, Trabajable]).

% Un tema es trabajable si todos sus ancestros (prerrequisitos directos e
% indirectos) tienen un estado cubierto (dominado o en_progreso).
tema_es_trabajable(Tema, Pares, Intentos, Cat) :-
    tema_ancestros(Tema, Pares, Ancestros),
    (   Ancestros = [] -> true
    ;   maplist(ancestro_estado_cubierto(Intentos, Cat), Ancestros)
    ).

ancestro_estado_cubierto(Intentos, Cat, Ancestro) :-
    veredictos_por_tema(Ancestro, Intentos, Cat, AV),
    estado_tema(AV, AE),
    tema_cubierto(AE).

% Subcomando `candidatos` (F0-04). --nivel es obligatorio; el resto de rutas
% usa los valores por defecto de la fase. El tiempo empieza con los datos ya
% cargados y termina al obtener la lista seleccionada.
cmd_candidatos(Opts) :-
    parse_opts(Opts, KV),
    (   member(nivel=NivelAtom, KV) -> true
    ;   format(user_error, 'error: se espera --nivel <entero>~n', []),
        halt(1)
    ),
    (   atom_string(NivelAtom, NivelString),
        number_string(Nivel, NivelString),
        integer(Nivel),
        Nivel >= 0 -> true
    ;   format(user_error, 'error: --nivel debe ser un entero no negativo: ~s~n', [NivelAtom]),
        halt(1)
    ),
    opt_default(catalogo, KV, 'datos/catalogo.json', CatPath0),
    opt_default(prerrequisitos, KV, 'datos/prerrequisitos.csv', PrePath0),
    opt_default(historial, KV, 'datos/historial.csv', HistPath0),
    opt_default(resueltos, KV, 'datos/resueltos.txt', ResPath0),
    opt_default(parametros, KV, 'config/parametros.pl', ParamPath0),
    resolve(CatPath0, CatPath),
    resolve(PrePath0, PrePath),
    resolve(HistPath0, HistPath),
    resolve(ResPath0, ResPath),
    resolve(ParamPath0, ParamPath),
    (   exists_file(ParamPath) -> consult(ParamPath)
    ;   format(user_error, 'error: no se encuentra el archivo de parámetros: ~s~n', [ParamPath]),
        halt(1)
    ),
    cargar_catalogo(CatPath, Cat),
    leer_prerrequisitos(PrePath, Pares),
    ciclo_prerrequisitos(Pares, Ciclo),
    (   Ciclo = [] -> true
    ;   atomic_list_concat(Ciclo, ' -> ', CicloStr),
        format(user_error, 'error: ciclo en prerrequisitos (~s): ~s~n', [PrePath, CicloStr]),
        halt(1)
    ),
    leer_historial(HistPath, Intentos),
    leer_resueltos_opcional(ResPath, Resueltos),
    get_time(T0),
    temas_del_catalogo(Cat, Temas),
    maplist(estado_de_tema_candidatos(Intentos, Cat), Temas, Estados),
    problemas_candidatos(Cat, Intentos, Resueltos, Pares, Estados, Nivel, Candidatos),
    get_time(T1),
    Ms is round((T1 - T0) * 1000),
    maplist(imprimir_candidato, Candidatos),
    length(Candidatos, Total),
    format('total: ~w~nmilisegundos: ~w~n', [Total, Ms]),
    halt(0).

estado_de_tema_candidatos(Intentos, Cat, Tema, estado(Tema, Estado)) :-
    veredictos_por_tema(Tema, Intentos, Cat, Veredictos),
    estado_tema(Veredictos, Estado).
% Subcomando `plan`: genera un plan de N días válido con restricciones CLP(FD).
% Opciones: --catalogo, --prerrequisitos, --historial, --resueltos,
%           --disponibilidad, --parametros, --nivel (opcional; se deduce si se omite),
%           --hoy (obligatorio), --dias (opcional, usa dias_por_defecto).
cmd_plan(Opts) :-
    parse_opts(Opts, KV),
    opt_default(nivel, KV, none, NivelStr0),
    (   NivelStr0 = none ->
        true
    ;
        (   atom_number(NivelStr0, Nivel),
            integer(Nivel) -> true
        ;   format(user_error, 'error: --nivel debe ser un entero: ~s~n', [NivelStr0]),
            halt(1)
        )
    ),
    (   member(hoy=Hoy, KV) ->
        validar_fecha_iso(Hoy)
    ;
        format(user_error, 'error: --hoy es obligatorio en el subcomando plan~n'),
        halt(1)
    ),
    opt_default(catalogo, KV, 'datos/catalogo.json', CatPath0),
    opt_default(prerrequisitos, KV, 'datos/prerrequisitos.csv', PrePath0),
    opt_default(historial, KV, 'datos/historial.csv', HisPath0),
    opt_default(resueltos, KV, 'datos/resueltos.txt', ResPath0),
    opt_default(disponibilidad, KV, 'datos/disponibilidad.csv', DispPath0),
    opt_default(parametros, KV, 'config/parametros.pl', ParamPath0),
    opt_default(dias, KV, none, DiasStr0),
    opt_default(salida, KV, none, SalidaStr0),
    resolve(CatPath0, CatPath),
    resolve(PrePath0, PrePath),
    resolve(HisPath0, HisPath),
    resolve(ResPath0, ResPath),
    resolve(DispPath0, DispPath),
    resolve(ParamPath0, ParamPath),
    % Recarga real de repaso_pct_max/1: retira cualquier cláusula cargada
    % con anterioridad en la sesión (el porcentaje del config por defecto)
    % para que --parametros <temporal> realmente sustituya el valor por
    % defecto y no quede el valor anterior como primera cláusula.
    retractall(repaso_pct_max(_)),
    (   exists_file(ParamPath) ->
        consult(ParamPath)
    ;
        format(user_error, 'error: no se encuentra el archivo de parametros: ~s~n', [ParamPath]),
        halt(1)
    ),
    (   DiasStr0 = none ->
        dias_por_defecto(Dias)
    ;
        (   atom_number(DiasStr0, Dias),
            integer(Dias),
            Dias > 0 -> true
        ;   format(user_error, 'error: --dias debe ser un entero positivo: ~s~n', [DiasStr0]),
            halt(1)
        )
    ),
    cargar_catalogo(CatPath, Cat),
    leer_prerrequisitos(PrePath, Pares),
    (   ciclo_prerrequisitos(Pares, Ciclo),
        Ciclo \== [] ->
        format(user_error, 'error: ciclo detectado en prerrequisitos: ~w~n', [Ciclo]),
        halt(1)
    ;   true
    ),
    leer_historial(HisPath, Intentos),
    leer_resueltos_opcional(ResPath, Resueltos),
    % Nivel: --nivel se respeta (override compatible con F0); si no se pasa,
    % se deduce del historial (mediana de aciertos nuevos o nivel_inicial).
    (   NivelStr0 = none ->
        nivel_del_historial(Intentos, Cat, Nivel)
    ;
        atom_number(NivelStr0, Nivel)
    ),
    leer_disponibilidad(DispPath, DisponibilidadLista),
    fechas_de_plan(Hoy, Dias, Fechas),
    maplist(verificar_fecha_disponible(DisponibilidadLista), Fechas),
    obtener_disponibles(Fechas, DisponibilidadLista, Disponibles),
    veredictos_de_intentos(Intentos, Cat, _Veredictos),
    temas_del_catalogo(Cat, TodosTemas),
    maplist(estado_de_tema_candidatos(Intentos, Cat), TodosTemas, Estados),
    problemas_candidatos(Cat, Intentos, Resueltos, Pares, Estados, Nivel, Candidatos),
    % Puente A (F2-03): los problemas ya resueltos no entran como repaso por
    % fallos antiguos (AC1.4). lista_repasos/3 no se toca.
    excluir_resueltos(Intentos, Resueltos, IntentosFiltrados),
    lista_repasos(IntentosFiltrados, Cat, Repasos0),
    predsort(orden_repaso_fecha, Repasos0, RepasosOrdenados),
    maplist(repaso_a_candidato, RepasosOrdenados, RepasosCand),
    asignar_por_preferencia_repasos(Dias, Fechas, Disponibles, Candidatos,
                                    RepasosCand, RepasosOrdenados, Estados,
                                    Pares, Nivel, PlanDias),
    maplist(imprimir_dia(Cat, Estados), PlanDias),
    (   SalidaStr0 = none ->
        true
    ;
        escribir_plan(Hoy, Nivel, Dias, PlanDias, Candidatos, Cat, Estados,
                      RepasosOrdenados, SalidaStr0)
    ),
    halt(0).

% Valida que Fecha tenga formato ISO YYYY-MM-DD (solo forma; sin validar
% calendario: fechas imposibles como 2026-02-31 se dejan a B6).
validar_fecha_iso(Fecha) :-
    (   split_string(Fecha, "-", "", [A0, M0, D0]),
        atom_number(A0, _), atom_length(A0, 4),
        atom_number(M0, _), atom_length(M0, 2),
        atom_number(D0, _), atom_length(D0, 2) -> true
    ;
        format(user_error, 'error: --hoy debe tener formato ISO YYYY-MM-DD: ~s~n', [Fecha]),
        halt(1)
    ).

obtener_disponibles([], _, []).
obtener_disponibles([Fecha|Fechas], Disponibilidad, [Minutos|Rest]) :-
    minutos_de_fecha(Fecha, Disponibilidad, Minutos),
    obtener_disponibles(Fechas, Disponibilidad, Rest).

imprimir_dia(Cat, Estados, dia(Dia, Fecha, Disponible, Carga, Items)) :-
    format('Día ~w (~s): ~w/~w minutos~n', [Dia, Fecha, Carga, Disponible]),
    (   Items = [] ->
        format('  (sin problemas)~n')
    ;
        maplist(imprimir_item(Cat, Estados), Items)
    ).

imprimir_item(Cat, Estados, candidato(Id, Rating, Minutos, _Temas, _Grupo)) :-
    find_problema(Cat, Id, P),
    problema_nombre(P, Nombre),
    problema_enlace(P, Enlace),
    motivo_de_item(Cat, Estados, Id, Motivo),
    format('  ~s ~s ~w ~w ~s~n    ~s~n', [Id, Nombre, Rating, Minutos, Enlace, Motivo]).

verificar_fecha_disponible(Disponibilidad, Fecha) :-
    (   member(Fecha-_ , Disponibilidad) -> true
    ;
        format(user_error, 'error: fecha ~s no encontrada en el archivo de disponibilidad~n', [Fecha]),
        halt(1)
    ).

motivo_de_item(Cat, Estados, Id, Motivo) :-
    find_problema(Cat, Id, P),
    problema_tags(P, Tags),
    temas_ignorados_lista(Ignorados),
    % Estados y Tags son claves string (del JSON): member(estado(Tema,_),
    % Estados) casa directamente con Tema string. Los ignorados vienen como
    % atomos de los parametros, se comparan contra Tags por caracteres.
    findall(T, (member(T, Tags), \+ tema_ignorado(Ignorados, T)), Temas),
    sort(Temas, TemasOrd),
    maplist(estado_de_tema(Estados), TemasOrd, EstadosTema),
    pares_tema_estado(EstadosTema, Pares),
    atomic_list_concat(Pares, ", ", ParesStr),
    atom_concat("Temas: ", ParesStr, Motivo).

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

% ---------------------------------------------------------------------------
% Repasos como candidatos (F2-02): se obtienen del historial, se ordenan por
% fallado más reciente primero (desempate alfabético) y se convierten a
% candidatos con coste = límite por rating (no los minutos del intento).
% -------------------------------------------------------------------------%

% orden_repaso_fecha(+Op, +Repaso1, +Repaso2): orden del comparador de
% predsort/3, que llama al predicado como Goal(Order, Elem1, Elem2).
% Orden: descendente por FechaFallado (más reciente primero), desempate por
% identificador alfabético.
orden_repaso_fecha(Op, repaso(Id1, F1, _, _, _, _), repaso(Id2, F2, _, _, _, _)) :-
    (   F1 == F2 ->
        compare(Op, Id1, Id2)
    ;   compare(Op, F2, F1)
    ).

% repaso_a_candidato(+Repaso, -Candidato): convierte un repaso en un
% candidato cuyo coste es límite_por_rating(Rating) (F2-02: coste del repaso).
% El catálogo no se usa: el coste proviene de la tabla de parámetros en uso.
repaso_a_candidato(repaso(Id, _Fecha, _Motivo, Rating, _Minutos, Temas),
                   candidato(Id, Rating, Coste, Temas, Grupo)) :-
    limite_por_rating(Rating, Coste),
    (   Temas = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ).
