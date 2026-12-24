% Pruebas unitarias del issue F0-06 (salida máquina del plan).
:- use_module(library(plunit)).
:- use_module(library(json)).
:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- consult('../src/candidatos.pl').
:- consult('../src/disponibilidad.pl').
:- consult('../src/plan.pl').
:- consult('../src/salida.pl').

:- begin_tests(salida).

% Helper igual al de src/main.pl: estado de cada tema seguido.
tema_estado(Par, Intentos, Idx, Tema, estado(Tema, Estado)) :-
    veredictos_por_tema(Par, Tema, Intentos, Idx, Veredictos),
    estado_tema(Par, Veredictos, Estado).

% Datos de prueba inline.
setup_salida(_Hoy, Nivel, _Dias, PlanDias, Estados, Cat, Par) :-
    cargar_parametros('config/parametros.pl', Par),
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    Pares = [(dp-math), (graphs-dp), (greedy-math)],
    Intentos = [intento('2004A', '2026-11-20', 15, 'no', 'si', 1)],
    Resueltos = [],
    Disponibles = [30, 120, 0, 60, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90],
    Fechas = ['2026-11-23','2026-11-24','2026-11-25','2026-11-26','2026-11-27','2026-11-28','2026-11-29','2026-11-30','2026-12-01','2026-12-02','2026-12-03','2026-12-04','2026-12-05','2026-12-06'],
    length(Fechas, N),
    problemas_candidatos(Par, Cat, Intentos, Resueltos, Pares, [], Nivel, Candidatos),
    construir_plan(N, Fechas, Disponibles, Candidatos, PlanDias),
    leer_historial('tests/fixtures/historial_plan.csv', IntH),
    veredictos_de_intentos(Par, IntH, Idx, _Ver),
    temas_del_catalogo(Par, Cat, TodasTemas),
    maplist(tema_estado(Par, IntH, Idx), TodasTemas, Estados).

% ---- AC1: JSON válido con campos del contrato ----
test(salida_tiene_los_campos_del_contrato) :-
    setup_salida('2026-11-23', 1200, 14, PlanDias, Estados, Cat, Par),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:PlanDias, candidatos:_, cat:Cat, estados:Estados, par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict),
    get_dict(hoy, Dict, '2026-11-23'),
    get_dict(nivel, Dict, 1200),
    get_dict(dias, Dict, DiasList),
    length(DiasList, 14),
    % El primer dia es el primer elemento: nth1/1 determinista (sin choicepoint).
    nth1(1, DiasList, PrimerDia),
    get_dict(dia, PrimerDia, 1),
    get_dict(fecha, PrimerDia, '2026-11-23'),
    get_dict(disponible, PrimerDia, 30),
    get_dict(carga, PrimerDia, _Carga),
    get_dict(items, PrimerDia, Items),
    (   Items = [] -> true
    ;   member(PrimerItem, Items),
        get_dict(problema, PrimerItem, _),
        get_dict(nombre, PrimerItem, _),
        get_dict(enlace, PrimerItem, _),
        get_dict(rating, PrimerItem, _),
        get_dict(tags, PrimerItem, _),
        get_dict(tipo, PrimerItem, Tipo),
        memberchk(Tipo, [nuevo, repaso]),
        get_dict(minutos, PrimerItem, _),
        get_dict(motivo, PrimerItem, _)
    ).

% ---- AC2: dias consecutivos y vacíos ----
test(dias_consecutivos_y_vacios) :-
    setup_salida('2026-11-23', 1200, 14, PlanDias, Estados, Cat, Par),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:PlanDias, candidatos:_, cat:Cat, estados:Estados, par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict),
    get_dict(dias, Dict, DiasList),
    length(DiasList, 14),
    % El dia 3 es el tercer elemento de la lista: nth1/3 es determinista
    % (member/2 dejaria choicepoint; memberchk/2 solo probaria el dia 1).
    nth1(3, DiasList, Dia3),
    get_dict(dia, Dia3, 3),
    get_dict(fecha, Dia3, '2026-11-25'),
    get_dict(carga, Dia3, Carga),
    Carga =:= 0,
    get_dict(items, Dia3, Items),
    Items = [].

% ---- AC3: carga coincide con items ----
test(carga_coincide_con_items) :-
    setup_salida('2026-11-23', 1200, 14, PlanDias, Estados, Cat, Par),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:PlanDias, candidatos:_, cat:Cat, estados:Estados, par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict),
    get_dict(dias, Dict, DiasList),
    maplist(dia_carga_ok, DiasList).
dia_carga_ok(DiaDict) :-
    get_dict(carga, DiaDict, Carga),
    get_dict(items, DiaDict, Items),
    sumar_items(Items, Carga).
sumar_items([], 0).
sumar_items([Item|Rest], Total) :-
    get_dict(minutos, Item, M),
    sumar_items(Rest, RestTotal),
    Total is M + RestTotal.

% ---- AC4: motivo con temas y estados ----
test(motivo_con_temas_y_estados) :-
    setup_salida('2026-11-23', 1200, 14, PlanDias, Estados, Cat, Par),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:PlanDias, candidatos:_, cat:Cat, estados:Estados, par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict),
    get_dict(dias, Dict, DiasList),
    % Verificar que al menos un ítem tiene motivo con formato Temas:
    maplist(verificar_items_motivo, DiasList).

verificar_items_motivo(DiaDict) :-
    get_dict(items, DiaDict, Items),
    maplist(verificar_item_motivo, Items).

verificar_item_motivo(ItemDict) :-
    get_dict(motivo, ItemDict, Motivo),
    (   Motivo = '(sin_tema)' -> true
    ;   atom_concat('Temas: ', _, Motivo) -> true
    ).

% ---- AC5: items nuevos con coste del límite ----
% ---- AC5: items nuevos con coste del límite ----
test(items_nuevos_con_coste_del_limite) :-
    setup_salida('2026-11-23', 1200, 14, PlanDias, Estados, Cat, Par),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:PlanDias, candidatos:_, cat:Cat, estados:Estados, par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict),
    get_dict(dias, Dict, DiasList),
    maplist(verificar_items_tipo_limite(Par), DiasList).

verificar_items_tipo_limite(Par, DiaDict) :-
    get_dict(items, DiaDict, Items),
    maplist(verificar_item_tipo_limite(Par), Items).

% El límite de un ítem nuevo es el de su rating (limite_por_rating/3),
% no solo 'cualquier valor positivo'.
verificar_item_tipo_limite(Par, ItemDict) :-
    get_dict(tipo, ItemDict, nuevo),
    get_dict(minutos, ItemDict, Minutos),
    get_dict(rating, ItemDict, Rating),
    once(limite_por_rating(Par, Rating, Limite)),
    assertion(Minutos =:= Limite).

% ---- AC7: salida idéntica en dos ejecuciones ----
test(salida_identica_en_dos_ejecuciones) :-
    setup_salida('2026-11-23', 1200, 14, PlanDias1, Estados1, Cat1, Par1),
    setup_salida('2026-11-23', 1200, 14, PlanDias2, Estados2, Cat2, Par2),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:PlanDias1, candidatos:_, cat:Cat1, estados:Estados1, par:Par1, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict1),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:PlanDias2, candidatos:_, cat:Cat2, estados:Estados2, par:Par2, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict2),
    Dict1 = Dict2.

% Texto igual aceptando string o atomo (el borde puede devolver cualquiera).
texto_es(M, E) :- atom_chars(M, Ca), atom_chars(E, Cb), Ca = Cb.

% ---- AC4 reforzado (B3): motivo con estado real, nunca vacio ni (sin_tema) injustificado ----
test(motivo_json_estado_correcto) :-
    cargar_parametros('config/parametros.pl', Par),
    Estados = [estado("math",sin_datos), estado("graphs",debil), estado("strings",en_progreso)],
    motivo_de_item(Par,["math"], Estados, M1),
    texto_es(M1, "Temas: math=sin_datos"),
    motivo_de_item(Par,["graphs"], Estados, M2),
    texto_es(M2, "Temas: graphs=debil"),
    motivo_de_item(Par,["strings"], Estados, M3),
    texto_es(M3, "Temas: strings=en_progreso").

test(motivo_json_varios_temas_ordenados) :-
    cargar_parametros('config/parametros.pl', Par),
    Estados = [estado("math",sin_datos), estado("graphs",debil)],
    motivo_de_item(Par,["math","graphs"], Estados, M),
    texto_es(M, "Temas: graphs=debil, math=sin_datos").

test(motivo_json_sin_tema_tema_ignorado) :-
    cargar_parametros('config/parametros.pl', Par),
    Estados = [estado("math",sin_datos)],
    motivo_de_item(Par,["implementation"], Estados, M),
    texto_es(M, "(sin_tema)").

test(motivo_json_sin_tema_sin_estado_registrado) :-
    cargar_parametros('config/parametros.pl', Par),
    Estados = [estado("math",sin_datos)],
    motivo_de_item(Par,["xyz"], Estados, M),
    texto_es(M, "(sin_tema)").

% ---- M7: contrato --json completo ----
test(intento_a_json_publica_motivos) :-
    Veredicto = veredicto('2026-11-20', '2004A', acierto, [motivo_a, motivo_b]),
    intento_a_json(Veredicto, Obj),
    get_dict(motivos, Obj, [motivo_a, motivo_b]),
    get_dict(id, Obj, '2004A'),
    get_dict(veredicto, Obj, acierto),
    get_dict(fecha, Obj, '2026-11-20'),
    get_dict(tema, Obj, "").

test(candidato_a_json_publica_limite) :-
    cargar_parametros('config/parametros.pl', Par),
    Cand = candidato('2001A', 1300, 30, [math], con_tema),
    candidato_a_json(Par, Cand, Obj),
    get_dict(limite, Obj, 30),
    get_dict(id, Obj, '2001A'),
    get_dict(rating, Obj, 1300),
    get_dict(motivo, Obj, "").

:- end_tests(salida).
