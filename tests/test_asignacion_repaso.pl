% Pruebas unitarias del issue F2-03 (reglas de asignacion y salida de repasos).
% Una prueba por criterio de aceptacion (AC1-AC4), sin mocks, sin red.
% Los historiales y el plan se construyen sinteticamente dentro de la prueba.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- begin_tests(asignacion_repaso).

% Carga el catalogo mini una vez por prueba.
cargar_cat(Cat) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat).

% Convierte un repaso completo en candidato (coste = limite_por_rating).
repaso_a_cand(Par, repaso(Id,_F,_M,Rating,_Min,Temas),
              candidato(Id,Rating,Coste,Temas,Grupo)) :-
    limite_por_rating(Par, Rating, Coste),
    (   Temas = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ).

% ---- Datos comunes: hoy=2026-11-23, 5 dias (23..27 nov) ----
% 1850B2 (rating 1300) fallo el 2026-11-22 (ayer): asignable desde el dia 1.
% 1850C  (rating 1400) fallo el 2026-11-24 (futuro): asignable desde el dia 3.
plan_datos(Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
           Nivel, RepasosEsperados) :-
    Hoy = '2026-11-23',
    Fechas = ['2026-11-23','2026-11-24','2026-11-25','2026-11-26','2026-11-27'],
    Disponibles = [120,120,120,120,120],
    Intentos = [
        intento('1850B2', '2026-11-22', 20, no, no, 1),  % fallo: no_resuelto
        intento('1850C',  '2026-11-24', 30, no, no, 2)   % fallo: no_resuelto
    ],
    Resueltos = [],
    Pares = [(dp-math), (greedy-math)],
    Estados = [estado(math, dominado)],   % math cubierto => dp y greedy trabajables
    Nivel = 1200,
    RepasosEsperados = [
        repaso('1850C',  '2026-11-24', no_resuelto, 1400, 30,  [dp,greedy]),
        repaso('1850B2', '2026-11-22', no_resuelto, 1300, 20,  [implementation,math])
    ].

% Construye PlanDias (y Candidatos) a partir de los datos comunes.
% RepasosEsperados ya viene ordenada descendente por FechaFallado.
% _Hoy se conserva en la cabecera por aridad (las fechas reales del plan son
% las de Fechas), pero no se usa dentro del predicado.
plan_de(Par, _Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
        Nivel, RepasosEsperados, Cat, PlanDias) :-
    length(Fechas, N),
    problemas_candidatos(Par, Cat, Intentos, Resueltos, Pares, Estados, Nivel,
                         Candidatos),
    maplist(repaso_a_cand(Par), RepasosEsperados, RepasosCand),
    asignar_por_preferencia_repasos(Par, N, Fechas, Disponibles, Candidatos,
                                    RepasosCand, RepasosEsperados, Estados,
                                    Pares, Nivel, PlanDias).

% Todos los items del plan (repasos y nuevos), aplanados.
items_de_plan(PlanDias, Items) :-
    maplist(dia_items, PlanDias, Listas),
    append(Listas, Items).
dia_items(dia(_D, _F, _Disp, _Carga, Items), Items).

% Cierto si Item es un repaso (su id figura en Repasos).
% Coste (_Coste) es entero y Motivo (_Motivo) es un atomo: comparten nombre en
% el patron, pero aqui cada uno tiene su propia variable para que la ficha
% repaso/6 casara. Con memberchk/2 la consulta es determinista (sin choicepoint).
es_item_repaso(Repasos, candidato(Id, _R, _Coste, _T, _G)) :-
    memberchk(repaso(Id, _F, _Motivo, _Rt, _Min, _Tm), Repasos).

% Ficha exacta del repaso de Item (por su id), con su fecha de fallo.
ficha_de_repaso(Repasos, candidato(Id, _R, _Coste, _T, _G), FechaFallado) :-
    memberchk(repaso(Id, FechaFallado, _Motivo, _Rt, _Min, _Tm), Repasos).

% id de un item.
id_de_item(candidato(Id, _R, _M, _T, _G), Id).

% ---- AC1: repaso_nunca_el_mismo_dia_del_fallo ----
% Todo item de tipo repaso se asigna a un dia con fecha estrictamente mayor
% que su FechaFallado (nunca el mismo dia ni antes).
test(repaso_nunca_el_mismo_dia_del_fallo) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    plan_datos(Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
               Nivel, RepasosEsperados),
    plan_de(Par, Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
            Nivel, RepasosEsperados, Cat, PlanDias),
    maplist(verificar_dia_fecha(RepasosEsperados), PlanDias),
    % La prueba solo es significativa si el plan lleva items de repaso: sin
    % esta asercion pasaria tambien sobre un plan sin ningun repaso.
    items_de_plan(PlanDias, Items),
    include(es_item_repaso(RepasosEsperados), Items, ItemsRepaso),
    ItemsRepaso \== [].

% De cada dia solo se comprueban sus items de repaso (un item nuevo no tiene
% fecha de fallo que respetar). La fecha comparada es la del propio dia que se
% esta validando, no una busqueda a posteriori del item dentro de PlanDias.
verificar_dia_fecha(Repasos, dia(_D, Fecha, _Disp, _Carga, Items)) :-
    include(es_item_repaso(Repasos), Items, RepasosItems),
    maplist(fecha_item_ok(Repasos, Fecha), RepasosItems).

% Un repaso solo puede caer en un dia con fecha estrictamente posterior a la
% de su PROPIO fallo: Item aporta el id, su ficha repaso/6 aporta FechaFallado
% y Fecha es la del dia(_D, Fecha, ...) que se esta validando.
fecha_item_ok(Repasos, Fecha, Item) :-
    ficha_de_repaso(Repasos, Item, FechaFallado),
    Fecha @> FechaFallado.

% ---- AC2: repaso_al_menos_un_dia_despues ----
% El fallado ayer (2026-11-22) aparece desde el dia 1 (2026-11-23).
% El fallado futuro (2026-11-24) NO aparece ni el dia 1 ni el dia 2.
test(repaso_al_menos_un_dia_despues) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    plan_datos(Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
               Nivel, RepasosEsperados),
    plan_de(Par, Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
            Nivel, RepasosEsperados, Cat, PlanDias),
    % Dia 1 lleva al repaso del fallo de ayer (1850B2).
    nth1(1, PlanDias, dia(1, '2026-11-23', _Disp, _Carga, Items1)),
    memberchk(candidato('1850B2', _, _, _, _), Items1),
    % El repaso del fallo futuro (1850C) no esta ni en dia 1 ni en dia 2.
    nth1(2, PlanDias, dia(2, '2026-11-24', _Disp2, _Carga2, Items2)),
    \+ member(candidato('1850C', _, _, _, _), Items1),
    \+ member(candidato('1850C', _, _, _, _), Items2),
    % Y aparece desde el dia 3 (fecha 2026-11-25 > 2026-11-24).
    nth1(3, PlanDias, dia(3, '2026-11-25', _Disp3, _Carga3, Items3)),
    memberchk(candidato('1850C', _, _, _, _), Items3).

% ---- AC3: item_repaso_tipo_y_motivo ----
% Cada item repaso en el JSON tiene tipo="repaso" y motivo que nombra el
% fallo ("repaso (fallado por ...)"); los nuevos mantienen tipo="nuevo".
test(item_repaso_tipo_y_motivo) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    plan_datos(Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
               Nivel, RepasosEsperados),
    plan_de(Par, Hoy, Fechas, Disponibles, Intentos, Resueltos, Pares, Estados,
            Nivel, RepasosEsperados, Cat, PlanDias),
    plan_a_json(salida_ctx{hoy:Hoy, nivel:Nivel, plan_dias:PlanDias, candidatos:_Candidatos, cat:Cat, estados:Estados, par:Par, repasos_completos:RepasosEsperados, eventos_meta:[], avisos:[], hechos:[]}, Dict),
    get_dict(dias, Dict, DiasList),
    maplist(verificar_dia_items(RepasosEsperados), DiasList).

verificar_dia_items(Repasos, DiaDict) :-
    get_dict(items, DiaDict, Items),
    maplist(verificar_item(Repasos), Items).

verificar_item(Repasos, ItemDict) :-
    get_dict(tipo, ItemDict, Tipo),
    get_dict(problema, ItemDict, Id),
    get_dict(motivo, ItemDict, Motivo),
    (   member(repaso(Id, _F, MotivoR, _, _, _), Repasos) ->
        Tipo = repaso,
        atom_concat("repaso (fallado por ", MotivoR, S1),
        atom_concat(S1, ")", MotivoEspera),
        Motivo = MotivoEspera
    ;
        Tipo = nuevo
    ).

% ---- AC4: problema_no_repetido_en_plan ----
% Un mismo problema no aparece dos veces (ni como repaso ni como nuevo).
% Historial mixto: 1850B2 fallo (no resuelto) -> entra como repaso una vez.
% 1850A resuelto previamente -> no entra como repaso (Puente A).
test(problema_no_repetido_en_plan) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    Fechas = ['2026-11-23','2026-11-24','2026-11-25'],
    Disponibles = [120,120,120],
    Intentos = [
        intento('1850C', '2026-11-22', 30, no, no, 1),   % fallo no_resuelto
        intento('1850A', '2026-11-20', 15, no, si, 2)    % acierto (superado)
    ],
    leer_resueltos('tests/fixtures/resueltos_mini.txt', Resueltos),
    assertion(member('1850A', Resueltos)),
    \+ member('1850C', Resueltos),
    Pares = [(dp-math), (greedy-math)],
    Estados = [estado(math, dominado)],
    Nivel = 1200,
    length(Fechas, N),
    excluir_resueltos(Intentos, Resueltos, IntentosFiltrados),
    problemas_candidatos(Par, Cat, Intentos, Resueltos, Pares, Estados, Nivel,
                         Candidatos),
    lista_repasos(Par, IntentosFiltrados, Cat, Repasos),
    maplist(repaso_a_cand(Par), Repasos, RepasosCand),
    asignar_por_preferencia_repasos(Par, N, Fechas, Disponibles, Candidatos,
                                    RepasosCand, Repasos, Estados,
                                    Pares, Nivel, PlanDias),
    items_de_plan(PlanDias, Items),
    maplist(id_de_item, Items, Ids),
    % 1850C aparece exactamente una vez (como repaso).
    include(=( '1850C'), Ids, VecesC),
    length(VecesC, 1),
    % 1850A (resuelto) no aparece ni como repaso ni como nuevo.
    \+ member('1850A', Ids),
    % Ningun id repetido.
    list_to_set(Ids, IdsUnicos),
    length(Ids, Total),
    length(IdsUnicos, Total).

:- end_tests(asignacion_repaso).
