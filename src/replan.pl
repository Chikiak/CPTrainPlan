% Replanificacion desde hoy (RF-8.1-8.5, RF-8.7) - issue F3-05.
% Lee el plan vigente (JSON de F3-04), conserva los dias pasados tal cual,
% reasigna los pendientes a los dias restantes desde --hoy y avisa lo que
% no cabe priorizando debiles y repasos.
% Sin :- module/2: se carga con consult/1 en el contexto de usuario.

:- use_module(library(lists)).
:- use_module(library(json)).

% ===========================================================================
% Lectura del plan vigente (RF-8.1)
%   json_read_dict devuelve strings; fechas/IDs/tipos/estados se convierten
%   a atomos (el nucleo trabaja con atomos). Nombres/enlaces/motivos/tags se
%   conservan como strings (tags son nombres de tema).
% ===========================================================================

% leer_plan_vigente(+Ruta, -PlanVig)
%   PlanVig = plan_vigente(HoyAtom, Nivel, DiasVig, AvisosOrig)
%     HoyAtom   : fecha 'hoy' del plan vigente (atomo ISO).
%     Nivel     : entero >= 0.
%     DiasVig   : [dia_vig(DiaNum, FechaAtom, Disp, Carga, ItemsRaw, DiaRaw)|...]
%                 DiaNum = numero de dia original (1..N);
%                 ItemsRaw = [item_vig(IdAtom, TipoAtom, EstadoAtom, Nombre,
%                                      Enlace, Motivo, Tags, Rating, Minutos)|...]
%                 DiaRaw = diccionario original del dia (para dias pasados,
%                 byte-identico en la salida).
%     AvisosOrig: avisos del plan vigente original.
leer_plan_vigente(Ruta, plan_vigente(HoyAtom, Nivel, DiasVig, AvisosOrig)) :-
    (   exists_file(Ruta) -> true
    ;   format(user_error, 'error: no se encuentra el plan vigente: ~s~n', [Ruta]),
        halt(1)
    ),
    (   catch(
            setup_call_cleanup(
                open(Ruta, read, In, [encoding(utf8)]),
                json_read_dict(In, Dict),
                close(In)
            ),
            _E,
            (   format(user_error, 'error: JSON mal formado en el plan vigente: ~s~n', [Ruta]),
                halt(1)
            )
        ) -> true
    ;   false
    ),
    (   get_dict(hoy, Dict, HoyRaw),
        atom_string(HoyAtom, HoyRaw),
        fecha_iso_valida(HoyAtom) -> true
    ;   format(user_error, 'error: el plan vigente no tiene hoy valido: ~s~n', [Ruta]),
        halt(1)
    ),
    (   get_dict(nivel, Dict, NivelRaw) ->
        (   integer(NivelRaw) ->
            NivelAtom = NivelRaw
        ;   atom_string(NivelAtom, NivelRaw)
        ),
        integer(NivelAtom),
        NivelAtom >= 0,
        Nivel = NivelAtom
    ;
        format(user_error, 'error: el plan vigente no tiene nivel entero >= 0: ~s~n', [Ruta]),
        halt(1)
    ),
    (   get_dict(dias, Dict, DiasRaw),
        is_list(DiasRaw),
        DiasRaw \= [] -> true
    ;   format(user_error, 'error: el plan vigente no tiene dias (lista no vacia): ~s~n', [Ruta]),
        halt(1)
    ),
    (   get_dict(avisos, Dict, AvisosOrig0) -> AvisosOrig = AvisosOrig0
    ;   AvisosOrig = []
    ),
    leer_dias_vig(DiasRaw, HoyAtom, DiasVig),
    !.

% ---------------------------------------------------------------------------
% Hechos realizados (RF-8.2) + deduplicacion del plan vigente
%   Los hechos del historial se calculan con problemas_hechos/4 de
%   src/salida.pl (un problema es hecho si tiene un intento con Fecha >= Hoy
%   o figura en Resueltos). Los hechos declarados en el propio plan vigente
%   (estado=hecho) los cuenta recorrer_dias_dup/6; construir_pendientes/12
%   une ambas listas.

% ---------------------------------------------------------------------------
% Helpers de conversion JSON -> prolog (string/atomo/entero)
% ---------------------------------------------------------------------------

% atom_json(+X, -Atom): X es string (de json_read_dict) o ya es atomo.
atom_json(X, Atom) :-
    (   atom_string(Atom, X) -> true
    ;   atom(X), Atom = X
    ).

% entero_json(+X, -N): X es entero, atomo numerico o string numerico.
entero_json(X, N) :-
    (   integer(X) -> N = X
    ;   atom(X) -> atom_number(N, X)
    ;   string(X) -> ( atom_string(S, X), atom_number(N, S) )
    ).

% Cada dia_vig conserva el diccionario original del dia (DiaRaw), de modo que
% los dias pasados se reescriben tal cual en el plan replanificado.
leer_dias_vig([], _, []).
leer_dias_vig([DiaRaw|Rest], HoyAtom,
              [dia_vig(DiaNum, FechaAtom, Disp, Carga, ItemsRaw, DiaRaw)|RestV]) :-
    get_dict(dia, DiaRaw, DiaNumRaw),
    entero_json(DiaNumRaw, DiaNum),
    get_dict(fecha, DiaRaw, FechaRaw),
    atom_json(FechaRaw, FechaAtom),
    fecha_iso_valida(FechaAtom),
    get_dict(disponible, DiaRaw, DispRaw),
    entero_json(DispRaw, Disp),
    get_dict(carga, DiaRaw, CargaRaw),
    entero_json(CargaRaw, Carga),
    get_dict(items, DiaRaw, ItemsRaw0),
    (   is_list(ItemsRaw0) -> true ; ItemsRaw0 = [] ),
    leer_items_vig(ItemsRaw0, ItemsRaw),
    leer_dias_vig(Rest, HoyAtom, RestV).

leer_items_vig([], []).
leer_items_vig([ItRaw|Rest], [item_vig(IdAtom, TipoAtom, EstadoAtom, Nombre, Enlace, Motivo, Tags, Rating, Minutos)|RestI]) :-
    get_dict(problema, ItRaw, IdRaw),
    atom_json(IdRaw, IdAtom),
    get_dict(tipo, ItRaw, TipoRaw),
    atom_json(TipoRaw, TipoAtom),
    (   get_dict(estado, ItRaw, EstRaw) ->
        atom_json(EstRaw, EstadoAtom)
    ;   EstadoAtom = pendiente
    ),
    (   get_dict(nombre, ItRaw, Nombre) -> true ; Nombre = "" ),
    (   get_dict(enlace, ItRaw, Enlace) -> true ; Enlace = "" ),
    (   get_dict(motivo, ItRaw, Motivo) -> true ; Motivo = "" ),
    (   get_dict(tags, ItRaw, Tags) -> is_list(Tags) ; Tags = [] ),
    (   get_dict(rating, ItRaw, RatingRaw) ->
        entero_json(RatingRaw, Rating)
    ;   Rating = 0
    ),
    (   get_dict(minutos, ItRaw, MinutosRaw) ->
        entero_json(MinutosRaw, Minutos)
    ;   Minutos = 0
    ),
    leer_items_vig(Rest, RestI).

% ===========================================================================
% Hechos realizados (RF-8.2) + deduplicacion del plan vigente
% ===========================================================================

% ---------------------------------------------------------------------------
% Deduplicacion del plan vigente y separacion de pendientes por tipo
% ---------------------------------------------------------------------------

% construir_pendientes(+DiaVig, +IntentosFiltrados, +Resueltos, +Cat,
%                       +HoyAtom, +PlanVigHoyAtom,
%                       -DiasPasados, -DiasRestantesVig,
%                       -PendRepasosIds, -PendNuevosIds, -HechosTotal, -AvisosDup)
%   HechosTotal = hechos del historial (respaldados por un intento con fecha
%   >= hoy del plan vigente) + resueltos + hechos declarados en el propio plan
%   vigente (estado=hecho). Ordenado y sin duplicados. Los pendientes son los
%   items del plan vigente que no son hechos, separados por tipo (repaso/nuevo).
construir_pendientes(DiasVig, IntentosFiltrados, Resueltos, Cat,
                     HoyAtom, PlanVigHoyAtom,
                     DiasPasados, DiasRestantesVig,
                     PendRepasosIds, PendNuevosIds, HechosTotal, AvisosDup) :-
    particionar_dias(DiasVig, HoyAtom, DiasPasados, DiasRestantesVig),
    problemas_hechos(IntentosFiltrados, Resueltos, PlanVigHoyAtom, HechosHist),
    recorrer_dias_dup(DiasVig, [], [], HechosPlanVig, [], AvisosAcc0),
    sort(AvisosAcc0, AvisosDup),
    append(HechosHist, Resueltos, T1),
    append(T1, HechosPlanVig, T2),
    sort(T2, HechosTotal),
    % Repasos pendientes: tipo repaso del plan vigente (no hechos) + fallos activos.
    lista_repasos(IntentosFiltrados, Cat, RepasosLista),
    maplist(repaso_id, RepasosLista, RepasosIds),
    excluir_ids(RepasosIds, HechosTotal, RepasosFinalIds),
    items_ids_por_tipo(DiasVig, HechosTotal, RepasoIdsVig, NuevoIdsVig),
    append(RepasoIdsVig, RepasosFinalIds, PendRepasos0),
    sort(PendRepasos0, PendRepasosIds),
    % HechosTotal ya incluye Resueltos, asi que un hecho nunca es pendiente.
    excluir_ids(NuevoIdsVig, HechosTotal, PendNuevosIds),
    !.

repaso_id(repaso(Id, _, _, _, _, _), Id).

particionar_dias([], _, [], []).
particionar_dias([dia_vig(Dia, Fecha, Disp, Carga, Items, Dict)|Rest],
                 HoyAtom, [dia_vig(Dia, Fecha, Disp, Carga, Items, Dict)|Pasados],
                 Restantes) :-
    Fecha @< HoyAtom,
    !,
    particionar_dias(Rest, HoyAtom, Pasados, Restantes).
particionar_dias([Dia|Rest], HoyAtom, Pasados, [Dia|Restantes]) :-
    particionar_dias(Rest, HoyAtom, Pasados, Restantes).

recorrer_dias_dup([], _, HechosAcc, HechosAcc, AvisosAcc, AvisosAcc).
recorrer_dias_dup([dia_vig(_D, _F, _Disp, _C, Items, _Dict)|RestD],
                  IdsVistos, HechosAcc0, HechosAcc, AvisosAcc0, AvisosAcc) :-
    recorrer_items_dup(Items, IdsVistos, HechosAcc0, AvisosAcc0,
                       IdsVistos1, HechosAcc1, AvisosAcc1),
    recorrer_dias_dup(RestD, IdsVistos1, HechosAcc1, HechosAcc, AvisosAcc1, AvisosAcc).

recorrer_items_dup([], IdsVistos, HechosIn, AvisosIn, IdsVistos, HechosIn, AvisosIn).
recorrer_items_dup([item_vig(Id, _Tipo, Estado, _Nom, _Enl, _Mot, _Tags, _Rat, _Min)|Rest],
                   IdsVistos0, HechosIn, AvisosIn,
                   IdsVistosOut, HechosOut, AvisosOut) :-
    (   memberchk(Id, IdsVistos0) ->
        atom_concat('problema duplicado en plan vigente ignorado: ', Id, DupMsg),
        AvisosIn1 = [DupMsg|AvisosIn],
        IdsVistos1 = IdsVistos0,
        HechosIn1 = HechosIn
    ;   IdsVistos1 = [Id|IdsVistos0],
        (   Estado == hecho -> HechosIn1 = [Id|HechosIn] ; HechosIn1 = HechosIn ),
        AvisosIn1 = AvisosIn
    ),
    recorrer_items_dup(Rest, IdsVistos1, HechosIn1, AvisosIn1,
                       IdsVistosOut, HechosOut, AvisosOut).

excluir_ids([], _, []).
excluir_ids([Id|Ids], Excluir, Resultado) :-
    (   memberchk(Id, Excluir) -> excluir_ids(Ids, Excluir, Resultado)
    ;   excluir_ids(Ids, Excluir, Resto), Resultado = [Id|Resto]
    ).

% items_ids_por_tipo(+DiasVig, +HechosTotal, -RepasoIds, -NuevoIds)
items_ids_por_tipo([], _, [], []).
items_ids_por_tipo([dia_vig(_D, _F, _Disp, _C, Items, _)|RestD],
                   HechosTotal, RepasoIds, NuevoIds) :-
    recorrer_items_tipo(Items, HechosTotal, [], [], RP, NN),
    items_ids_por_tipo(RestD, HechosTotal, RestRP, RestNN),
    append(RP, RestRP, RP0), sort(RP0, RepasoIds),
    append(NN, RestNN, NN0), sort(NN0, NuevoIds).

recorrer_items_tipo([], _, RPIn, NNIn, RPIn, NNIn).
recorrer_items_tipo([item_vig(Id, Tipo, _Estado, _, _, _, _, _, _)|Rest],
                    HechosTotal, RPIn, NNIn, RPOut, NNOut) :-
    (   memberchk(Id, HechosTotal) ->
        RPIn1 = RPIn, NNIn1 = NNIn
    ;   Tipo = repaso ->
        RPIn1 = [Id|RPIn], NNIn1 = NNIn
    ;   Tipo = nuevo ->
        NNIn1 = [Id|NNIn], RPIn1 = RPIn
    ;   RPIn1 = RPIn, NNIn1 = NNIn
    ),
    recorrer_items_tipo(Rest, HechosTotal, RPIn1, NNIn1, RPOut, NNOut).

% ===========================================================================
% Ventana restante: disponibilidad por dia
% ===========================================================================

disponibilidad_para_dia(_FechaAtom, [], DispPlanVig, DispPlanVig).
disponibilidad_para_dia(FechaAtom, [FechaMin|_], _DispPlanVig, DispDia) :-
    FechaMin = FechaAtom-DispDia, !.
disponibilidad_para_dia(FechaAtom, [_|Rest], DispPlanVig, DispDia) :-
    disponibilidad_para_dia(FechaAtom, Rest, DispPlanVig, DispDia).

% dias_restantes_con_disp(+DiasRestantesVig, +DispPares, -DiasRestantes)
%   Para cada dia restante, la disponibilidad efectiva sale del archivo de
%   disponibilidad; si la fecha no esta, se conserva la del plan vigente.
%   dia_restante(DiaNum, FechaAtom, DispDia, ItemsRaw, DictDia).
dias_restantes_con_disp([], _, []).
dias_restantes_con_disp([dia_vig(DiaNum, FechaAtom, DispV, _CargaV, ItemsRaw, DictDia)|Rest],
                        DispPares,
                        [dia_restante(DiaNum, FechaAtom, DispDia, ItemsRaw, DictDia)|RestOut]) :-
    disponibilidad_para_dia(FechaAtom, DispPares, DispV, DispDia),
    dias_restantes_con_disp(Rest, DispPares, RestOut).

% ===========================================================================
% Paso B: candidatos de pendientes (repasos y nuevos)
% ===========================================================================

% build_repasos_pendientes(+Cat, +Intentos, +PendRepasosIds, +Estados,
%                           -RepasosCand, -RepasosOrdenados, -RepasosCompletos)
%   Un repaso pendiente sale de lista_repasos/3 (fallo activo en el historial)
%   cuando existe; si el plan vigente lo marcaba como repaso pero el historial
%   ya lo superó (o no lo tiene), se sintetiza con el rating, los temas y los
%   minutos reales del catalogo (nunca un 30 fijo).
%   RepasosCompletos queda ordenado por fecha de fallo (mas reciente primero)
%   porque salida.pl lo usa para el motivo de cada item repaso.
build_repasos_pendientes(Cat, Intentos, PendRepasosIds, _Estados,
                         RepasosCand, RepasosOrdenados, RepasosCompletos) :-
    lista_repasos(Intentos, Cat, RepasosLista),
    (   PendRepasosIds = [] ->
        RepasosCand = [],
        RepasosOrdenados = [],
        RepasosCompletos = []
    ;   build_repasos_lista(PendRepasosIds, RepasosLista, Cat, RepasosCompletosDesordenados),
        predsort(orden_repaso_fecha, RepasosCompletosDesordenados, RepasosCompletos),
        maplist(repaso_a_cand(Cat), RepasosCompletos, RepasosCand),
        RepasosOrdenados = RepasosCand
    ).

% repaso_a_cand(+Cat, +Repaso, -Candidato): el coste del repaso es su limite de
% tiempo real (limite_por_rating), no los minutos del fallo original.
repaso_a_cand(_Cat, repaso(Id, _F, _M, Rating, _Min, Temas),
              candidato(Id, Rating, Coste, Temas, Grupo)) :-
    limite_por_rating(Rating, Coste),
    (   Temas = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ).

build_repasos_lista([], _, _, []).
build_repasos_lista([Id|Ids], RepasosLista, Cat, [Rep|RestR]) :-
    (   member(repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas), RepasosLista) ->
        Rep = repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas)
    ;   find_problema(Cat, Id, P),
        problema_rating(P, Rating),
        problema_tags(P, Tags),
        % Minutos reales: el limite de la tabla limite_tiempo para ese rating.
        limite_por_rating(Rating, Minutos),
        Rep = repaso(Id, '1900-01-01', 'replan pendiente sin historial', Rating, Minutos, Tags)
    ),
    build_repasos_lista(Ids, RepasosLista, Cat, RestR).

% build_nuevos_pendientes(+Cat, +PendNuevosIds, -Candidatos)
%   candidato(Id, Rating, Minutos, Temas, Grupo) con rating, temas y minutos
%   reales sacados del catalogo (Minutos = limite_por_rating(Rating)).
build_nuevos_pendientes(_Cat, [], []).
build_nuevos_pendientes(Cat, [Id|Ids], [Cand|Rest]) :-
    find_problema(Cat, Id, P),
    problema_rating(P, Rating),
    problema_tags(P, Tags),
    limite_por_rating(Rating, Minutos),
    (   Tags = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ),
    Cand = candidato(Id, Rating, Minutos, Tags, Grupo),
    build_nuevos_pendientes(Cat, Ids, Rest).

% ===========================================================================
% Paso A/B/C: orquestacion de la ventana restante
% ===========================================================================

% replan_ventana(+NRest, +FechasRest, +DispRest, +Cat, +Intentos,
%                 +Resueltos, +HechosTotal, +Estados, +Pares, +Nivel,
%                 +PendRepasosIds, +PendNuevosIds, +Eventos,
%                 -PlanRestFinal, -RepasosCompletos, -AvisosEv, -AvisosPend)
%   Paso B: repasos primero (hasta el cupo diario) y luego nuevos, sobre los
%   eventos ya anclados. Paso C: rellenar el hueco sobrante con candidatos
%   nuevos del catalogo sin desplazar nada de lo ya colocado.
replan_ventana(NRest, FechasRest, DispRest, Cat, Intentos, Resueltos, HechosTotal,
               Estados, Pares, Nivel,
               PendRepasosIds, PendNuevosIds, Eventos,
               PlanRestFinal, RepasosCompletos, AvisosEv, AvisosPend) :-
    items_de_eventos(Eventos, ProbsEventos),
    build_repasos_pendientes(Cat, Intentos, PendRepasosIds, Estados,
                             RepasosCand, _RepasosOrd, RepasosCompletos),
    build_nuevos_pendientes(Cat, PendNuevosIds, NuevosCand),
    excluir_ids_cand(NuevosCand, ProbsEventos, NuevosCandSinEv),
    asignar_por_preferencia_eventos(NRest, FechasRest, DispRest,
                                    NuevosCandSinEv, RepasosCand, RepasosCompletos,
                                    Eventos, Estados, Pares, Nivel, PlanRestPhaseA),
    items_de_plan(PlanRestPhaseA, AsignadosA),
    excluir_ids(PendRepasosIds, AsignadosA, RepasosSinAsignar),
    excluir_ids(PendNuevosIds, AsignadosA, NuevosSinAsignar),
    % Paso C: candidatos nuevos del catalogo que no son problemas de evento, ni
    % hechos, ni ya asignados, ni pendientes que no cupieron (nunca desplazan
    % un pendiente: solo ocupan la capacidad que sobra).
    problemas_candidatos(Cat, Intentos, Resueltos, Pares, Estados, Nivel, CandidatosTodos),
    excluir_ids_cand(CandidatosTodos, ProbsEventos, CandSinEv),
    excluir_ids_cand(CandSinEv, AsignadosA, CandSinEvAsig),
    excluir_ids_cand(CandSinEvAsig, HechosTotal, CandA),
    excluir_ids_cand(CandA, RepasosSinAsignar, CandB),
    excluir_ids_cand(CandB, NuevosSinAsignar, CandidatosHueco),
    rellenar_huecos(PlanRestPhaseA, CandidatosHueco, Estados, Pares, Nivel,
                    PlanRestFinal, _SinAsignarC),
    % Avisos de pendientes sin asignar, en orden de prioridad (AC5):
    % repaso, luego nuevo con tema debil, luego el resto de los nuevos.
    build_avisos_pend(Cat, Estados, RepasosSinAsignar, NuevosSinAsignar, AvisosPend),
    AvisosEv = [].

excluir_ids_cand([], _, []).
excluir_ids_cand([C|Rest], Excluir, Out) :-
    (   C = candidato(Id, _, _, _, _),
        memberchk(Id, Excluir) -> excluir_ids_cand(Rest, Excluir, Out)
    ;   excluir_ids_cand(Rest, Excluir, Resto), Out = [C|Resto]
    ).

items_de_plan([], []).
items_de_plan([dia(_D, _F, _Disp, _C, Items)|Rest], Todos) :-
    items_de_items(Items, Its),
    items_de_plan(Rest, RestIts),
    append(Its, RestIts, Todos).

items_de_items([], []).
items_de_items([candidato(Id, _, _, _, _)|Rest], [Id|Ids]) :-
    items_de_items(Rest, Ids).

% ---------------------------------------------------------------------------
% Paso C: rellenar huecos sobrantes (sin desplazar nada ya colocado)
% ---------------------------------------------------------------------------

% rellenar_huecos(+PlanIn, +Candidatos, +Estados, +Pares, +Nivel,
%                 -PlanOut, -SinAsignar)
%   PlanIn ya lleva eventos + repasos + pendientes colocados, con su carga.
%   Delega en rellenar/8 (src/preferencias.pl), que recorre los dias y solo
%   ofrece a cada uno el hueco RESTANTE (Disponible - Carga), de modo que los
%   items ya asignados no se mueven ni se supera la disponibilidad del dia.
rellenar_huecos(PlanIn, Candidatos, Estados, Pares, Nivel, PlanOut, SinAsignar) :-
    (   Candidatos = [] ->
        PlanOut = PlanIn,
        SinAsignar = []
    ;   peso(debil, Wd),
        peso(banda, Wb),
        peso(progresiva, Wp),
        peso(variedad, Wv),
        banda_nivel_min(Min),
        banda_nivel_max(Max),
        length(PlanIn, N),
        contexto(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, Pares, Ctx),
        EstadosDia0 = [dia_estados(1, Estados)],
        rellenar(PlanIn, Candidatos, Ctx, [], EstadosDia0,
                 PlanOut, SinAsignar, _EstadosDiaFinal)
    ).

% ---------------------------------------------------------------------------
% Avisos de pendientes sin asignar (prioridad AC5)
% ---------------------------------------------------------------------------

% build_avisos_pend(+Cat, +Estados, +RepasosSinAsignar, +NuevosSinAsignar, -Avisos)
%   Orden explicito: primero los repasos, luego los nuevos con algun tema
%   debil en Estados, luego el resto de los nuevos.
build_avisos_pend(Cat, Estados, RepasosSinAsignar, NuevosSinAsignar, Avisos) :-
    repartir_nuevos_debiles(Cat, Estados, NuevosSinAsignar, Debiles, Normales),
    avisos_repasos(RepasosSinAsignar, AvisosRep),
    avisos_nuevos_debiles(Debiles, AvisosDeb),
    avisos_nuevos_normales(Normales, AvisosNor),
    append(AvisosRep, AvisosDeb, T1),
    append(T1, AvisosNor, Avisos).

repartir_nuevos_debiles(_Cat, _Estados, [], [], []).
repartir_nuevos_debiles(Cat, Estados, [Id|Rest], [Id|Debiles], Normales) :-
    nuevo_tiene_tema_debil(Cat, Estados, Id),
    !,
    repartir_nuevos_debiles(Cat, Estados, Rest, Debiles, Normales).
repartir_nuevos_debiles(Cat, Estados, [Id|Rest], Debiles, [Id|Normales]) :-
    repartir_nuevos_debiles(Cat, Estados, Rest, Debiles, Normales).

nuevo_tiene_tema_debil(Cat, Estados, Id) :-
    find_problema(Cat, Id, P),
    problema_tags(P, Tags),
    member(Tag, Tags),
    memberchk(estado(Tag, debil), Estados),
    !.

avisos_repasos([], []).
avisos_repasos([Id|Rest], [Aviso|RestA]) :-
    atom_concat('pendiente (repaso) sin asignar por falta de hueco: ', Id, Aviso),
    avisos_repasos(Rest, RestA).

avisos_nuevos_debiles([], []).
avisos_nuevos_debiles([Id|Rest], [Aviso|RestA]) :-
    atom_concat('pendiente (tema debil) sin asignar por falta de hueco: ', Id, Aviso),
    avisos_nuevos_debiles(Rest, RestA).

avisos_nuevos_normales([], []).
avisos_nuevos_normales([Id|Rest], [Aviso|RestA]) :-
    atom_concat('pendiente sin asignar por falta de hueco: ', Id, Aviso),
    avisos_nuevos_normales(Rest, RestA).

% ===========================================================================
% Salida del plan replanificado
% ===========================================================================

% dia_a_json_replan(+Candidatos, +Cat, +Estados, +RepasosCompletos,
%                   +EventosMeta, +Hechos, +dia_restante(DiaNum,Fecha,Disp,ItemsRaw,DictDia),
%                   -Dict)
%   Para dias restantes construidos (Items son candidato/5). Usa dia_a_json/8.
dia_a_json_replan(Candidatos, Cat, Estados, RepasosCompletos, EventosMeta, Hechos,
                  dia_restante(DiaNum, Fecha, Disp, ItemsRaw, _DictDia), Dict) :-
    % ItemsRaw aqui son candidato/5 ya (se construyen al asignar).
    dia_a_json(Candidatos, Cat, Estados, RepasosCompletos, EventosMeta, Hechos,
               dia(DiaNum, Fecha, Disp, 0, ItemsRaw), Dict).

% escribir_plan_replanificado(+HoyAtom, +Nivel, +DiasTodosJson, +Avisos, +Ruta)
escribir_plan_replanificado(HoyAtom, Nivel, DiasTodosJson, Avisos, Ruta) :-
    dict_create(Dict, json, [hoy=HoyAtom, nivel=Nivel, dias=DiasTodosJson, avisos=Avisos]),
    escribir_json_dict(Dict, Ruta).
