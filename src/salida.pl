:- encoding(utf8).
% Salida del plan en formato máquina (JSON) con motivo en cada ítem.
% Usa library(json) para serializar el plan a un archivo.

:- use_module(library(lists)).
:- use_module(library(json)).
:- style_check(-singleton).

% escribir_plan(+Hoy, +Nivel, +Dias, +PlanDias, +Candidatos, +Cat, +Estados,
%               +RepasosCompletos, +Ruta)
%   Capa de compatibilidad F0-06/F2-03: sin eventos, avisos ni hechos.
escribir_plan(Hoy, Nivel, Dias, PlanDias, Candidatos, Cat, Estados,
              RepasosCompletos, Ruta) :-
    escribir_plan(Hoy, Nivel, Dias, PlanDias, Candidatos, Cat, Estados,
                  RepasosCompletos, [], [], [], Ruta).

% escribir_plan(+Hoy, +Nivel, +Dias, +PlanDias, +Candidatos, +Cat, +Estados,
%               +RepasosCompletos, +EventosMeta, +Avisos, +Ruta)
%   Capa de compatibilidad F3-03: sin lista de hechos (todos pendientes salvo
%   lo que diga el historial/resueltos cuando se pase Hechos).
escribir_plan(Hoy, Nivel, Dias, PlanDias, Candidatos, Cat, Estados,
              RepasosCompletos, EventosMeta, Avisos, Ruta) :-
    escribir_plan(Hoy, Nivel, Dias, PlanDias, Candidatos, Cat, Estados,
                  RepasosCompletos, EventosMeta, Avisos, [], Ruta).

% escribir_plan(+Hoy, +Nivel, +Dias, +PlanDias, +Candidatos, +Cat, +Estados,
%               +RepasosCompletos, +EventosMeta, +Avisos, +Hechos, +Ruta)
%   RepasosCompletos = [repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas)|...]
%   EventosMeta = [evento_item(Id, Tipo, Motivo), ...] para marcar tipo/motivo de
%   los ítems de evento (F3-03). Avisos = lista de strings para el campo JSON.
%   Hechos = lista de ids de problemas ya hechos (intento Fecha >= Hoy o
%   --resueltos); cada ítem lleva estado=hecho si su id esta en Hechos.
escribir_plan(Hoy, Nivel, Dias, PlanDias, Candidatos, Cat, Estados,
              RepasosCompletos, EventosMeta, Avisos, Hechos, Ruta) :-
    plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados,
                RepasosCompletos, EventosMeta, Avisos, Hechos, JsonTerm),
    (   existe_directorio_padre(Ruta) ->
        setup_call_cleanup(
            open(Ruta, write, Out, [encoding(utf8)]),
            json_write(Out, JsonTerm, [width(0)]),
            close(Out)
        )
    ;
        format(user_error, 'error: no se encuentra la carpeta de salida: ~s~n', [Ruta]),
        halt(1)
    ).

% Verifica que el directorio padre de la ruta exista.
existe_directorio_padre(Ruta) :-
    file_directory_name(Ruta, Dir),
    (   (Dir = '' ; Dir = '.') -> true
    ;   exists_directory(Dir)
    ).

% Construye el término JSON del plan completo (diccionario nativo).
% Capa de compatibilidad F0-06/F2-03: sin eventos ni avisos.
plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados, Dict) :-
    plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados,
                [], [], [], [], Dict).

plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados, RepasosCompletos,
            Dict) :-
    plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados,
                RepasosCompletos, [], [], [], Dict).

plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados, RepasosCompletos,
            EventosMeta, Avisos, Dict) :-
    plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados,
                RepasosCompletos, EventosMeta, Avisos, [], Dict).

% plan_a_json(+Hoy, +Nivel, +PlanDias, +Candidatos, +Cat, +Estados,
%             +RepasosCompletos, +EventosMeta, +Avisos, +Hechos, -Dict)
%   RepasosCompletos se usa solo para marcar tipo/motivo de los ítems repaso.
%   EventosMeta marca tipo/motivo de los ítems de evento (F3-03).
%   Avisos = lista de strings para el campo JSON (aditivo).
%   Hechos = ids de problemas ya hechos; cada ítem lleva estado=hecho/pendiente.
plan_a_json(Hoy, Nivel, PlanDias, Candidatos, Cat, Estados,
            RepasosCompletos, EventosMeta, Avisos, Hechos, Dict) :-
    maplist(dia_a_json(Candidatos, Cat, Estados, RepasosCompletos, EventosMeta,
                       Hechos),
            PlanDias, DiasJson),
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
% Capa de compatibilidad F0-06/F2-03: sin eventos.
dia_a_json(Candidatos, Cat, Estados, Dia, Dict) :-
    dia_a_json(Candidatos, Cat, Estados, [], [], [], Dia, Dict).

dia_a_json(Candidatos, Cat, Estados, RepasosCompletos, Dia, Dict) :-
    dia_a_json(Candidatos, Cat, Estados, RepasosCompletos, [], [], Dia, Dict).

dia_a_json(Candidatos, Cat, Estados, RepasosCompletos, EventosMeta, Dia, Dict) :-
    dia_a_json(Candidatos, Cat, Estados, RepasosCompletos, EventosMeta, [], Dia, Dict).

dia_a_json(Candidatos, Cat, Estados, RepasosCompletos, EventosMeta, Hechos,
           dia(Dia, Fecha, Disponible, Carga, Items), Dict) :-
    maplist(item_a_json(Candidatos, Cat, Estados, RepasosCompletos, EventosMeta,
                        Hechos),
            Items, ItemsJson),
    dict_create(Dict, json, [dia=Dia, fecha=Fecha, disponible=Disponible, carga=Carga, items=ItemsJson]).

% Construye el término JSON de un ítem (diccionario nativo).
%   RepasosCompletos = [repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas)|...]
%   EventosMeta = [evento_item(Id, Tipo, Motivo), ...] para marcar tipo/motivo de
%   los ítems de evento (F3-03).
%   Hechos = ids de problemas ya hechos; estado=hecho si el id del ítem esta en
%   Hechos, pendiente en caso contrario (RF-8.6 / decision D7).
%   Si el ítem es un evento: tipo y motivo del evento. Si es un repaso:
%   tipo="repaso" y motivo nombra el fallo ("repaso (fallado por <motivo>)").
%   Si es nuevo: tipo="nuevo" y motivo de temas/estado (contrato F0-06).
%   Campos y orden del contrato F0-06, con estado=Estado al final (aditivo, AC3).
item_a_json(_Candidatos, Cat, Estados, RepasosCompletos, EventosMeta, Hechos,
            candidato(Id, _Rating, Minutos, _Temas, _Grupo), Dict) :-
    find_problema(Cat, Id, P),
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
        motivo_de_item(Tags, Estados, Motivo)
    ),
    (   memberchk(Id, Hechos) -> Estado = hecho
    ;   Estado = pendiente
    ),
    dict_create(Dict, json, [problema=Id, nombre=Nombre, enlace=Enlace,
                             rating=Rating, tags=Tags, tipo=Tipo,
                             minutos=Minutos, motivo=Motivo, estado=Estado]),
    !.

% Capa de compatibilidad F0-06: sin repasos ni eventos, tipo siempre "nuevo".
item_a_json(Candidatos, Cat, Estados, Item, Dict) :-
    !,
    item_a_json(Candidatos, Cat, Estados, [], [], [], Item, Dict).

item_a_json(Candidatos, Cat, Estados, RepasosCompletos, Item, Dict) :-
    !,
    item_a_json(Candidatos, Cat, Estados, RepasosCompletos, [], [], Item, Dict).

% Construye el motivo de un ítem (formato: "Temas: tema=estado, ..." o "(sin_tema)").
motivo_de_item(Tags, Estados, Motivo) :-
    temas_ignorados_lista(Ignorados),
    % Estados y Tags son claves string (del JSON): member(estado(Tema,_),
    % Estados) casa directamente con Tema string. Los ignorados vienen como
    % atomos de los parametros, se comparan contra Tags por caracteres.
    findall(T, (member(T, Tags), \+ tema_ignorado(Ignorados, T)), TemasSeguidos),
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

% Cierto si Tema (string, del JSON) figura entre los ignorados (atomos de los
% parametros), comparados por caracteres.
tema_ignorado(Ignorados, Tema) :-
    member(Ignorado, Ignorados),
    atom_chars(Ignorado, Chars),
    string_chars(Tema, Chars).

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
        format(user_error, 'error: no se encuentra la carpeta de salida: ~s~n', [Ruta]),
        halt(1)
    ).
