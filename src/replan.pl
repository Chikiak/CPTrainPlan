:- encoding(utf8).
% Replanificacion desde hoy (RF-8.1-8.5, RF-8.7) - issue F3-05.
% Lee el plan vigente (JSON de F3-04), conserva los dias pasados tal cual,
% reasigna los pendientes a los dias restantes desde --hoy y avisa lo que
% no cabe priorizando debiles y repasos.
% Sin :- module/2: se carga con consult/1 en el contexto de usuario.

:- use_module(library(lists)).
:- use_module(library(json)).

% con_archivo(+Ruta, +Goal): abre Ruta para lectura con UTF-8, llama a Goal
% en el contexto del stream y lo cierra tras la llamada. Si Goal lanza
% syntax_error/1 se traduce a sintaxis_archivo(Ruta, Formal).
con_archivo(Ruta, Goal) :-
    setup_call_cleanup(
        open(Ruta, read, In, [encoding(utf8)]),
        catch(Goal, error(syntax_error(Formal), _),
              throw(error(sintaxis_archivo(Ruta, Formal), _))),
        close(In)).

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
    ;   throw(error(dato_invalido(Ruta, archivo_no_encontrado), _))
    ),
    setup_call_cleanup(
        open(Ruta, read, In, [encoding(utf8)]),
        catch(json_read_dict(In, Dict), error(syntax_error(Formal), _),
              throw(error(sintaxis_archivo(Ruta, Formal), _))),
        close(In)),
    (   get_dict(hoy, Dict, HoyRaw),
        atom_string(HoyAtom, HoyRaw),
        fecha_iso_valida(HoyAtom) -> true
    ;   throw(error(dato_invalido(Ruta, plan_vigente_hoy_invalido), _))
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
        throw(error(dato_invalido(Ruta, plan_vigente_nivel_invalido), _))
    ),
    (   get_dict(dias, Dict, DiasRaw),
        is_list(DiasRaw),
        DiasRaw \= [] -> true
    ;
        throw(error(dato_invalido(Ruta, plan_vigente_sin_dias), _))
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
    (   get_dict(dia, DiaRaw, DiaNumRaw) -> true
    ;   throw(error(dato_invalido(plan_vigente, dia_sin_numero(DiaRaw)), _))
    ),
    entero_json(DiaNumRaw, DiaNum),
    (   get_dict(fecha, DiaRaw, FechaRaw) -> true
    ;   throw(error(dato_invalido(plan_vigente, dia_sin_fecha(DiaNum)), _))
    ),
    atom_json(FechaRaw, FechaAtom),
    (   fecha_iso_valida(FechaAtom) -> true
    ;   throw(error(dato_invalido(plan_vigente, fecha_invalida(FechaAtom)), _))
    ),
    (   get_dict(disponible, DiaRaw, DispRaw) -> true
    ;   throw(error(dato_invalido(plan_vigente, dia_sin_disponible(DiaNum)), _))
    ),
    entero_json(DispRaw, Disp),
    (   get_dict(carga, DiaRaw, CargaRaw) -> true
    ;   throw(error(dato_invalido(plan_vigente, dia_sin_carga(DiaNum)), _))
    ),
    entero_json(CargaRaw, Carga),
    (   get_dict(items, DiaRaw, ItemsRaw0) -> true
    ;   throw(error(dato_invalido(plan_vigente, dia_sin_items(DiaNum)), _))
    ),
    (   is_list(ItemsRaw0) -> true ; ItemsRaw0 = [] ),
    leer_items_vig(ItemsRaw0, ItemsRaw),
    leer_dias_vig(Rest, HoyAtom, RestV).

% Valores válidos para tipo y estado del plan vigente (RF-8.1 robustez, M2).
% Un ítem con tipo inválido NUNCA desaparece en silencio: se lanza dato_invalido
% que el catch de src/main.pl convierte en línea `error:` + código de salida 1.
tipo_valido(nuevo). tipo_valido(repaso). tipo_valido(simulacro). tipo_valido(verificacion).
estado_valido(hecho). estado_valido(pendiente).

leer_items_vig([], []).
leer_items_vig([ItRaw|Rest], [item_vig(IdAtom, TipoAtom, EstadoAtom, Nombre, Enlace, Motivo, Tags, Rating, Minutos)|RestI]) :-
    (   get_dict(problema, ItRaw, IdRaw) -> true
    ;   throw(error(dato_invalido(plan_vigente, item_sin_problema(ItRaw)), _))
    ),
    atom_json(IdRaw, IdAtom),
    % Tipo: ausente, null o desconocido => error claro (nunca pérdida silenciosa).
    (   get_dict(tipo, ItRaw, TipoRaw) ->
        (   atom_json(TipoRaw, TipoAtom),
            tipo_valido(TipoAtom) -> true
        ;   throw(error(dato_invalido(plan_vigente, tipo_invalido(IdAtom, TipoAtom)), _))
        )
    ;   throw(error(dato_invalido(plan_vigente, tipo_ausente), _))
    ),
    % Estado: por defecto pendiente; si viene, debe ser válido.
    (   get_dict(estado, ItRaw, EstRaw) ->
        (   atom_json(EstRaw, EstadoAtom),
            estado_valido(EstadoAtom) -> true
        ;   throw(error(dato_invalido(plan_vigente, estado_invalido(IdAtom, EstadoAtom)), _))
        )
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
construir_pendientes(Par, DiasVig, IntentosFiltrados, Resueltos, Cat,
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
    lista_repasos(Par, IntentosFiltrados, Cat, RepasosLista),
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

excluir_ids(Ids, Excluir, Resultado) :-
    sort(Excluir, ExcluirS),
    excluir_ids_s(Ids, ExcluirS, Resultado).

excluir_ids_s([], _, []).
excluir_ids_s([Id|Ids], ExcluirS, Resultado) :-
    (   ord_memberchk(Id, ExcluirS) -> excluir_ids_s(Ids, ExcluirS, Resultado)
    ;   excluir_ids_s(Ids, ExcluirS, Resto), Resultado = [Id|Resto]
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
build_repasos_pendientes(Par, Cat, Intentos, PendRepasosIds, _Estados,
                         RepasosCand, RepasosOrdenados, RepasosCompletos) :-
    lista_repasos(Par, Intentos, Cat, RepasosLista),
    (   PendRepasosIds = [] ->
        RepasosCand = [],
        RepasosOrdenados = [],
        RepasosCompletos = []
    ;   build_repasos_lista(Par, PendRepasosIds, RepasosLista, Cat, RepasosCompletosDesordenados),
        predsort(orden_repaso_fecha, RepasosCompletosDesordenados, RepasosCompletos),
        maplist(repaso_a_candidato(Par), RepasosCompletos, RepasosCand),
        RepasosOrdenados = RepasosCand
    ).

build_repasos_lista(_Par, [], _, _, []).
build_repasos_lista(Par, [Id|Ids], RepasosLista, Cat, [Rep|RestR]) :-
    (   member(repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas), RepasosLista) ->
        Rep = repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas)
    ;   problema_o_error(Cat, Id, P),
        problema_rating(P, Rating),
        problema_tags(P, Tags),
        % Minutos reales: el límite de la tabla límite_tiempo para ese rating.
        rating_o_error(Par, Rating, Minutos),
        Rep = repaso(Id, '1900-01-01', 'replan pendiente sin historial', Rating, Minutos, Tags)
    ),
    build_repasos_lista(Par, Ids, RepasosLista, Cat, RestR).

% build_nuevos_pendientes(+Cat, +PendNuevosIds, -Candidatos)
%   candidato(Id, Rating, Minutos, Temas, Grupo) con rating, temas y minutos
%   reales sacados del catalogo (Minutos = limite_por_rating(Rating)).
build_nuevos_pendientes(_Par, _Cat, [], []).
build_nuevos_pendientes(Par, Cat, [Id|Ids], [Cand|Rest]) :-
    problema_o_error(Cat, Id, P),
    problema_rating(P, Rating),
    problema_tags(P, Tags),
    rating_o_error(Par, Rating, Minutos),
    (   Tags = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ),
    Cand = candidato(Id, Rating, Minutos, Tags, Grupo),
    build_nuevos_pendientes(Par, Cat, Ids, Rest).

% ===========================================================================
% Paso A/B/C: orquestacion de la ventana restante
% ===========================================================================

% replan_ventana(+NRest, +FechasRest, +DispRest, +Cat, +Intentos,
%                 +Resueltos, +HechosTotal, +Estados, +Pares, +Nivel,
%                 +PendRepasosIds, +PendNuevosIds, +Eventos,
%                 -PlanRestFinal, -RepasosCompletos, -AvisosPend)
%   Paso B: repasos primero (hasta el cupo diario) y luego nuevos, sobre los
%   eventos ya anclados. Paso C: rellenar el hueco sobrante con candidatos
%   nuevos del catalogo sin desplazar nada de lo ya colocado.
%   (La antigua salida AvisosEv, siempre [], se eliminó: el llamante gestiona
%   sus propios avisos; ver B2.)
replan_ventana(Par, NRest, FechasRest, DispRest, Cat, Intentos, Resueltos, HechosTotal,
               Estados, Pares, Nivel,
               PendRepasosIds, PendNuevosIds, Eventos,
               PlanRestFinal, RepasosCompletos, AvisosPend) :-
    items_de_eventos(Eventos, ProbsEventos),
    build_repasos_pendientes(Par, Cat, Intentos, PendRepasosIds, Estados,
                             RepasosCand, _RepasosOrd, RepasosCompletos),
    build_nuevos_pendientes(Par, Cat, PendNuevosIds, NuevosCand),
    excluir_ids_cand(NuevosCand, ProbsEventos, NuevosCandSinEv),
    asignar_por_preferencia_eventos(Par, NRest, FechasRest, DispRest,
                                    NuevosCandSinEv, RepasosCand, RepasosCompletos,
                                    Eventos, Estados, Pares, Nivel, PlanRestPhaseA),
    items_de_plan(PlanRestPhaseA, AsignadosA),
    excluir_ids(PendRepasosIds, AsignadosA, RepasosSinAsignar),
    excluir_ids(PendNuevosIds, AsignadosA, NuevosSinAsignar),
    % Paso C: candidatos nuevos del catalogo que no son problemas de evento, ni
    % hechos, ni ya asignados, ni pendientes que no cupieron (nunca desplazan
    % un pendiente: solo ocupan la capacidad que sobra).
    problemas_candidatos(Par, Cat, Intentos, Resueltos, Pares, Estados, Nivel, CandidatosTodos),
    excluir_ids_cand(CandidatosTodos, ProbsEventos, CandSinEv),
    excluir_ids_cand(CandSinEv, AsignadosA, CandSinEvAsig),
    excluir_ids_cand(CandSinEvAsig, HechosTotal, CandA),
    excluir_ids_cand(CandA, RepasosSinAsignar, CandB),
    excluir_ids_cand(CandB, NuevosSinAsignar, CandidatosHueco),
    rellenar_huecos(Par, PlanRestPhaseA, CandidatosHueco, Estados, Pares, Nivel,
                    PlanRestFinal, _SinAsignarC),
    % Avisos de pendientes sin asignar, en orden de prioridad (AC5):
    % repaso, luego nuevo con tema debil, luego el resto de los nuevos.
    build_avisos_pend(Cat, Estados, RepasosSinAsignar, NuevosSinAsignar, AvisosPend).

excluir_ids_cand(Cands, Excluir, Out) :-
    sort(Excluir, ExcluirS),
    excluir_ids_cand_s(Cands, ExcluirS, Out).

excluir_ids_cand_s([], _, []).
excluir_ids_cand_s([C|Rest], ExcluirS, Out) :-
    (   C = candidato(Id, _, _, _, _),
        ord_memberchk(Id, ExcluirS) -> excluir_ids_cand_s(Rest, ExcluirS, Out)
    ;   excluir_ids_cand_s(Rest, ExcluirS, Resto), Out = [C|Resto]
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
%   Delega en rellenar_repasos con politica(sin_repasos)
%   (src/preferencias.pl), que recorre los dias y solo ofrece a cada uno el
%   hueco RESTANTE (Disponible - Carga), de modo que los items ya asignados no
%   se mueven ni se supera la disponibilidad del dia.
rellenar_huecos(Par, PlanIn, Candidatos, Estados, Pares, Nivel, PlanOut, SinAsignar) :-
    (   Candidatos = [] ->
        PlanOut = PlanIn,
        SinAsignar = []
    ;   peso(Par, debil, Wd),
        peso(Par, banda, Wb),
        peso(Par, progresiva, Wp),
        peso(Par, variedad, Wv),
        banda_nivel_min_param(Par, Min),
        banda_nivel_max_param(Par, Max),
        length(PlanIn, N),
        contexto(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, Pares, Ctx),
        EstadosDia0 = [dia_estados(1, Estados)],
        rellenar_repasos(politica(sin_repasos), Par, PlanIn, Candidatos, [], [], Ctx, [], EstadosDia0,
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
    problema_o_error(Cat, Id, P),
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


% plan_replanificado_dict(+HoyAtom, +Nivel, +DiasTodosJson, +Avisos, -Dict)
%   Documento JSON canonico del plan replanificado (el mismo que se escribe
%   con --salida y el que se emite por stdout con --json).
plan_replanificado_dict(HoyAtom, Nivel, DiasTodosJson, Avisos, Dict) :-
    dict_create(Dict, json, [hoy=HoyAtom, nivel=Nivel, dias=DiasTodosJson, avisos=Avisos]).

% escribir_plan_replanificado(+HoyAtom, +Nivel, +DiasTodosJson, +Avisos, +Ruta)
escribir_plan_replanificado(HoyAtom, Nivel, DiasTodosJson, Avisos, Ruta) :-
    plan_replanificado_dict(HoyAtom, Nivel, DiasTodosJson, Avisos, Dict),
    escribir_json_dict(Dict, Ruta).
