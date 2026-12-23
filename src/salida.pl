:- encoding(utf8).
% Salida del plan en formato máquina (JSON) con motivo en cada ítem.
% Usa library(json) para serializar el plan a un archivo.

:- use_module(library(lists)).
:- use_module(library(json)).

% escribir_plan(+Ctx, +Ruta)
%   Ctx = salida_ctx{hoy, nivel, plan_dias, candidatos, cat, estados, par,
%                    repasos_completos, eventos_meta, avisos, hechos}.
%   RepasosCompletos = [repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas)|...]
%   EventosMeta = [evento_item(Id, Tipo, Motivo), ...] para marcar tipo/motivo de
%   los ítems de evento (F3-03). Avisos = lista de strings para el campo JSON.
%   Hechos = lista de ids de problemas ya hechos (intento Fecha >= Hoy o
%   --resueltos); cada ítem lleva estado=hecho si su id esta en Hechos.
escribir_plan(Ctx, Ruta) :-
    plan_a_json(Ctx, JsonTerm),
    (   existe_directorio_padre(Ruta) ->
        setup_call_cleanup(
            open(Ruta, write, Out, [encoding(utf8)]),
            json_write(Out, JsonTerm, [width(0)]),
            close(Out)
        )
    ;
        throw(error(dato_invalido(Ruta, carpeta_de_salida_no_encontrada), _))
    ).

% Verifica que el directorio padre de la ruta exista.
existe_directorio_padre(Ruta) :-
    file_directory_name(Ruta, Dir),
    (   (Dir = '' ; Dir = '.') -> true
    ;   exists_directory(Dir)
    ).

% Construye el término JSON del plan completo (diccionario nativo).
% Ctx = salida_ctx{hoy, nivel, plan_dias, candidatos, cat, estados, par,
%                 repasos_completos, eventos_meta, avisos, hechos}.
plan_a_json(Ctx, Dict) :-
    Ctx = salida_ctx{hoy:Hoy, nivel:Nivel, plan_dias:PlanDias, candidatos:_,
                     cat:_, estados:_, par:_, repasos_completos:_,
                     eventos_meta:_, avisos:Avisos, hechos:_},
    maplist(dia_a_json(Ctx), PlanDias, DiasJson),
    dict_create(Dict, json, [hoy=Hoy, nivel=Nivel, dias=DiasJson, avisos=Avisos]).

% ---------------------------------------------------------------------------
% Estado de los ítems (RF-8.6 / decision D7)
% ---------------------------------------------------------------------------

% problemas_hechos(+Intentos, +Resueltos, +Hoy, -Hechos)
%   Hechos = ids de problemas que tienen al menos un intento en Intentos con
%   Fecha @>= Hoy (Hoy = fecha de inicio del plan, atom ISO 'AAAA-MM-DD') o que
%   figuran en Resueltos (--resueltos). Lista ordenada, sin duplicados.
%   Determinista: sort/2 elimina duplicados y el corte final evita choicepoints.
problemas_hechos(Intentos, Resueltos, Hoy, Hechos) :-
    (   atom(Hoy) -> HoyAtom = Hoy
    ;   atom_string(HoyAtom, Hoy)
    ),
    findall(Prob,
            (   member(Int, Intentos),
                intento_problema(Int, Prob),
                intento_fecha(Int, Fecha),
                Fecha @>= HoyAtom
            ),
            Hechos0),
    append(Hechos0, Resueltos, Hechos1),
    sort(Hechos1, Hechos),
    !.

% Construye el término JSON de un día (diccionario nativo).
% Ctx = salida_ctx{candidatos, cat, estados, par, repasos_completos,
%                  eventos_meta, hechos}.
dia_a_json(Ctx, dia(Dia, Fecha, Disponible, Carga, Items), Dict) :-
    maplist(item_a_json(Ctx), Items, ItemsJson),
    dict_create(Dict, json, [dia=Dia, fecha=Fecha, disponible=Disponible,
                             carga=Carga, items=ItemsJson]).

% Construye el término JSON de un ítem (diccionario nativo).
% Ctx = salida_ctx{cat, estados, par, repasos_completos, eventos_meta, hechos}.
item_a_json(Ctx, candidato(Id, _Rating, Minutos, _Temas, _Grupo), Dict) :-
    get_dict(cat, Ctx, Cat),
    get_dict(estados, Ctx, Estados),
    get_dict(par, Ctx, Par),
    get_dict(repasos_completos, Ctx, RepasosCompletos),
    get_dict(eventos_meta, Ctx, EventosMeta),
    get_dict(hechos, Ctx, Hechos),
    problema_o_error(Cat, Id, P),
    problema_nombre(P, Nombre),
    problema_enlace(P, Enlace),
    problema_rating(P, Rating),
    problema_tags(P, Tags),
    (   memberchk(evento_item(Id, TipoEv, MotivoEv), EventosMeta) ->
        Tipo = TipoEv,
        Motivo = MotivoEv
    ;   memberchk(repaso(Id, _Fecha, MotivoR, _, _, _), RepasosCompletos) ->
        Tipo = repaso,
        atom_concat("repaso (fallado por ", MotivoR, S1),
        atom_concat(S1, ")", Motivo)
    ;   Tipo = nuevo,
        motivo_de_item(Par, Tags, Estados, Motivo)
    ),
    (   memberchk(Id, Hechos) -> Estado = hecho
    ;   Estado = pendiente
    ),
    dict_create(Dict, json, [problema=Id, nombre=Nombre, enlace=Enlace,
                             rating=Rating, tags=Tags, tipo=Tipo,
                             minutos=Minutos, motivo=Motivo, estado=Estado]),
    !.

% Construye el motivo de un ítem (formato: "Temas: tema=estado, ..." o "(sin_tema)").
motivo_de_item(Par, Tags, Estados, Motivo) :-
    temas_ignorados_lista(Par, Ignorados),
    % Estados y Tags son atomos (normalizados en la carga): member(estado(Tema,_),
    % Estados) casa directamente con el Tema atomo. Los ignorados tambien
    % vienen como atomos de los parametros.
    findall(T, (member(T, Tags), \+ member(T, Ignorados)), TemasSeguidos),
    % Solo se reportan temas que tienen estado registrado; un tema sin estado
    % se omite (nunca falla, para evitar que el planificador se buclee).
    include(tema_tiene_estado(Estados), TemasSeguidos, TemasConEstado),
    sort(TemasConEstado, TemasConEstadoOrd),
    (   TemasConEstadoOrd = [] ->
        Motivo = '(sin_tema)'
    ;
        maplist(tema_estado_str(Estados), TemasConEstadoOrd, EstadoStrs),
        lista_a_string(EstadoStrs, MotivoStr),
        atom_concat('Temas: ', MotivoStr, Motivo)
    ).

% Cierto si Tema tiene un estado registrado en Estados.
tema_tiene_estado(Estados, Tema) :-
    member(estado(Tema, _), Estados).

tema_estado_str(Estados, Tema, TemaEstadoStr) :-
    member(estado(Tema, Estado), Estados),
    !,
    atom_concat(Tema, '=', Par),
    atom_concat(Par, Estado, TemaEstadoStr).

lista_a_string([], '').
lista_a_string([H|T], S) :-
    lista_a_string(T, ST),
    (   ST = '' -> S = H
    ;   atom_concat(H, ', ', S1),
        atom_concat(S1, ST, S)
    ).

% ---------------------------------------------------------------------------
% Helper de escritura de JSON dict (reutiliza existe_directorio_padre/1).
% Escribe Dict en Ruta con UTF-8, igual que escribir_plan.
% ---------------------------------------------------------------------------

escribir_json_dict(Dict, Ruta) :-
    (   existe_directorio_padre(Ruta) ->
        setup_call_cleanup(
            open(Ruta, write, Out, [encoding(utf8)]),
            json_write_dict(Out, Dict),
            close(Out)
        )
    ;
        throw(error(dato_invalido(Ruta, carpeta_de_salida_no_encontrada), _))
    ).

% --- JSON de un tema (--json del subcomando temas) ---
% Obj = json{tema, estado, intentos, trabajable}. intentos es el numero de
% intentos del tema (antes se publicaba como nivel, que confundia con el
% rating del usuario).
% trabajable es el booleano JSON directo (true/false): el tema se puede
% trabajar. No existe el campo ambiguo pendientes, que invitaba a invertirlo.
tema_a_json(Par, Intentos, Idx, Pares, Tema, Obj) :-
    veredictos_por_tema(Par, Tema, Intentos, Idx, Veredictos),
    length(Veredictos, N),
    estado_tema(Par, Veredictos, Estado),
    (   tema_es_trabajable(Par, Tema, Pares, Intentos, Idx) -> Trabajable = @(true)
    ;   Trabajable = @(false)
    ),
    dict_create(Obj, json, [tema=Tema, estado=Estado, intentos=N, trabajable=Trabajable]).

% --- JSON de un intento (--json del subcomando intentos) ---
% Obj = json{id, tema, veredicto, fecha}.
intento_a_json(veredicto(Fecha, Problema, Veredicto, Motivos), Obj) :-
    dict_create(Obj, json, [id=Problema, tema="", veredicto=Veredicto, fecha=Fecha,
                            motivos=Motivos]).
