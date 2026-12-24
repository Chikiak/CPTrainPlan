% Pruebas unitarias del issue F1-03 (seleccion de candidatos por preferencia,
% dia a dia). Una prueba por criterio de aceptacion, sin mocks, sin red.
% Las listas candidato/5 se construyen a mano (patron de test_candidatos.pl):
% control total sobre rating, minutos y temas sin depender del filtrado.
% AC4 anade un segundo pase sobre los fixtures compartidos, con el pipeline
% real (candidatos acotados por F0-04), para comprobar que las restricciones
% duras siguen intactas tras aplicar la preferencia.
:- use_module(library(plunit)).
:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- consult('../src/candidatos.pl').
:- consult('../src/disponibilidad.pl').
:- consult('../src/pesos.pl').
:- consult('../src/preferencias.pl').
:- consult('../src/plan.pl').

:- begin_tests(preferencias).

% ---- Auxiliares deterministas sobre dia(Dia, Fecha, Disponible, Carga, Items)
% (devuelven una unica respuesta: nada de choicepoints en las pruebas).

% dia_de(+PlanDias, +Id, -Dia): dia al que se asigno el problema Id.
dia_de([dia(D, _F, _D, _C, Items)|_], Id, D) :-
    memberchk(candidato(Id, _R, _M, _T, _G), Items), !.
dia_de([_|PlanDias], Id, D) :- dia_de(PlanDias, Id, D).

items_del_dia(PlanDias, D, Items) :-
    memberchk(dia(D, _F, _D, _C, Items), PlanDias).

% asigna solo los candidatos de la lista (nada de fuera).
todos_de_lista(PlanDias, Candidatos) :-
    findall(Id, (member(dia(_, _, _, _, Items), PlanDias),
                 member(candidato(Id, _, _, _, _), Items)), Ids),
    findall(IdC, member(candidato(IdC, _, _, _, _), Candidatos), IdsC),
    forall(member(Id, Ids), memberchk(Id, IdsC)).

sin_repetidos(PlanDias) :-
    findall(Id, (member(dia(_, _, _, _, Items), PlanDias),
                 member(candidato(Id, _, _, _, _), Items)), Ids),
    sort(Ids, SinDups),
    length(Ids, N1),
    length(SinDups, N2),
    N1 =:= N2.

carga_cabe(PlanDias) :-
    forall(member(dia(_, _, Disp, Carga, _), PlanDias), Carga =< Disp).

sin_hueco_aprovechable(PlanDias, Candidatos) :-
    findall(Id, (member(dia(_, _, _, _, Items), PlanDias),
                 member(candidato(Id, _, _, _, _), Items)), Asignados),
    forall((member(candidato(Id, _R, M, _T, _G), Candidatos),
            \+ memberchk(Id, Asignados),
            member(dia(_, _, Disp, Carga, _), PlanDias)),
           M > Disp - Carga).

% ---- AC1: debiles antes que en progreso ----
test(debles_antes_que_en_progreso) :-
    Nivel = 1200,
    cargar_parametros('config/parametros.pl', Par),
    % Mismo rating: dia y puntuacion empatan, asi que solo el peso de debil
    % decide. Los identificadores van al reves (el en_progreso es el primero
    % alfabeticamente) para que el desempate no de por si solo el resultado.
    Candidatos = [candidato(a_pro, 1350, 30, [dp], con_tema),
                  candidato(z_deb, 1350, 30, [math], con_tema)],
    Estados = [estado(math, debil), estado(dp, en_progreso)],
    % Dias anteriores: un problema por dia, el debil cae en el dia 1.
    asignar_por_preferencia(Par, 2, [d1, d2], [30, 30], Candidatos, Estados, [], Nivel, Plan1),
    dia_de(Plan1, z_deb, 1),
    dia_de(Plan1, a_pro, 2),
    % A igual dia: con cupo amplio caben los dos el dia 1 y el debil va antes
    % en la lista del dia.
    asignar_por_preferencia(Par, 2, [d1, d2], [60, 60], Candidatos, Estados, [], Nivel, Plan2),
    items_del_dia(Plan2, 1, [candidato(z_deb, 1350, 30, [math], con_tema),
                             candidato(a_pro, 1350, 30, [dp], con_tema)]).

% ---- AC2: dificultad dentro de banda y creciente a lo largo del plan ----
test(dificultad_dentro_de_banda_y_creciente) :-
    Nivel = 1200,
    cargar_parametros('config/parametros.pl', Par),
    % Los limites de banda se leen de config (F0-04), no se hardcodean.
    banda_nivel_min_param(Par, Min),
    banda_nivel_max_param(Par, Max),
    % Seis candidatos, coste 30, ratings repartidos por toda la banda
    % [nivel+Min, nivel+Max], de temas debiles y en progreso. La lista de
    % entrada llega DESORDENADA a proposito: el orden ascendente no puede
    % venir heredado de la entrada (si la ordenacion no ordenara, el test
    % pasaria por accidente).
    Candidatos = [candidato(p4, 1360, 30, [t4], con_tema),
                  candidato(p1, 1300, 30, [t1], con_tema),
                  candidato(p6, 1400, 30, [t6], con_tema),
                  candidato(p3, 1340, 30, [t3], con_tema),
                  candidato(p5, 1380, 30, [t5], con_tema),
                  candidato(p2, 1320, 30, [t2], con_tema)],
    Estados = [estado(t1, debil), estado(t2, debil),
               estado(t3, sin_datos), estado(t4, sin_datos),
               estado(t5, en_progreso), estado(t6, en_progreso)],
    % Cuatro dias: el dia 2 no tiene disponibilidad (salto de dia vacio) y
    % los dias 1, 3 y 4 tienen disponibilidad amplia (dos problemas cada uno).
    % Pares = []: sin prerrequisitos, ningun tema se desbloquea en el plan.
    asignar_por_preferencia(Par, 4, [d1, d2, d3, d4], [60, 0, 60, 60],
                            Candidatos, Estados, [], Nivel, PlanDias),
    % Los seis candidatos entran: conteo total, no solo inclusion parcial.
    asignados_totales(PlanDias, 6),
    todos_de_lista(PlanDias, Candidatos),
    % El dia sin disponibilidad queda vacio.
    memberchk(dia(2, d2, 0, 0, []), PlanDias),
    % Todo asignado esta dentro de la banda [nivel+Min, nivel+Max].
    maplist(items_en_banda(Nivel, Min, Max), PlanDias),
    % La dificultad (promedio de rating) no decrece de un dia al siguiente,
    % saltando los dias sin asignacion.
    promedios_por_dia(PlanDias, Promedios),
    exclude(es_sin_items, Promedios, ConAsignacion),
    creciente(ConAsignacion),
    ConAsignacion = [A1, A2, A3],
    A1 =< A2,
    A2 =< A3.

items_en_banda(Nivel, Min, Max, dia(_Dia, _Fecha, _Disp, _Carga, Items)) :-
    maplist(rating_en_banda(Nivel, Min, Max), Items).

rating_en_banda(Nivel, Min, Max, candidato(_I, R, _M, _T, _G)) :-
    Lo is Nivel + Min,
    Hi is Nivel + Max,
    R >= Lo,
    R =< Hi.

% promedios_por_dia(+PlanDias, -Promedios)
%   Promedio de rating de los problemas asignados a cada dia. Los dias sin
%   asignacion llevan el atomo explicito sin_items, que se filtra con
%   es_sin_items/1 (un 0 podria confundirse con un promedio real).
promedios_por_dia([], []).
promedios_por_dia([dia(_Dia, _Fecha, _Disp, _Carga, Items)|Rest], [Prom|RProms]) :-
    (   Items = [] -> Prom = sin_items
    ;   maplist(rating_de, Items, Rs),
        sumlist(Rs, S),
        length(Rs, L),
        Prom is S / L
    ),
    promedios_por_dia(Rest, RProms).

es_sin_items(sin_items).

% asignados_totales(+PlanDias, +N): hay exactamente N problemas asignados.
asignados_totales(PlanDias, N) :-
    findall(Id, (member(dia(_, _, _, _, Items), PlanDias),
                 member(candidato(Id, _, _, _, _), Items)), Ids),
    length(Ids, N).

rating_de(candidato(_I, R, _M, _T, _G), R).

creciente([]) :- !.
creciente([_]) :- !.
creciente([A, B|Rest]) :- A =< B, creciente([B|Rest]).

% ---- AC3: no repite tema en dias consecutivos (cuando hay alternativas) ----
% Sintetico: temas debiles y en progreso, ratings repartidos por toda la
% banda, varios dias con disponibilidad amplia y un dia con disponibilidad 0
% (seccion Tests de F1-03).
%
% El caso es discriminatorio PARA variedad_componente/3. En el dia 2 compiten
% p (1325, temaP, el tema del dia 1) y q (1325, temaZ) con el MISMO rating:
% los dos quedan a la misma distancia del objetivo del dia 2 (1325) y empatan
% en debil (ninguno es debil), banda y progresiva, asi que solo
% variedad_componente/3 los separa: p comparte temaP con el dia 1 (variedad 0)
% y q varia (variedad 1), y con los pesos por defecto gana q. El tema del dia 1
% que se repetiria NO es debil (si lo fuera, AC1 mandaria antes que AC3 y el
% caso mediria el orden de pesos, no la variedad). Los nombres de tema van al
% reves (temaP < temaZ) para que, si variedad fuera inerte, el desempate por
% tema eligiera p, repitiera temaP en dos dias consecutivos y las
% comprobaciones de disjoint fallaran: el test mide de verdad el componente.
test(no_repete_tema_dias_consecutivos) :-
    cargar_parametros('config/parametros.pl', Par),
    Candidatos = [candidato(w, 1300, 30, [temaP], con_tema),
                  candidato(v, 1320, 30, [temaD], con_tema),
                  candidato(q, 1325, 30, [temaZ], con_tema),
                  candidato(p, 1325, 30, [temaP], con_tema),
                  candidato(m, 1350, 30, [temaM], con_tema),
                  candidato(n, 1350, 30, [temaN], con_tema),
                  candidato(r1, 1375, 45, [temaR], con_tema),
                  candidato(r2, 1400, 45, [temaS], con_tema)],
    Estados = [estado(temaP, en_progreso), estado(temaD, debil),
               estado(temaM, en_progreso)],
    % Dia 1 (60 min, objetivo 1300): dos problemas, el debil (v) y el de
    % temaP (w). Dia 2 (30 min, objetivo 1325): solo cabe uno y compiten
    % p y q, ver la cabecera. Dias 3 y 4 (90 min): disponibilidad amplia.
    % Dia 5: sin disponibilidad. Pares = []: sin prerrequisitos.
    asignar_por_preferencia(Par, 5, [d1, d2, d3, d4, d5], [60, 30, 90, 90, 0],
                            Candidatos, Estados, [], 1200, PlanDias),
    asignados_totales(PlanDias, 8),
    todos_de_lista(PlanDias, Candidatos),
    % Dia sin disponibilidad vacio.
    memberchk(dia(5, d5, 0, 0, []), PlanDias),
    % El dia 2 se lleva el que varia de tema (q), no el que repite temaP.
    items_del_dia(PlanDias, 2, Items2),
    Items2 = [candidato(q, 1325, 30, [temaZ], con_tema)],
    % Ningun tema aparece en dos dias consecutivos.
    temas_por_dia(PlanDias, [T1, T2, T3, T4, T5]),
    disjoint(T1, T2),
    disjoint(T2, T3),
    disjoint(T3, T4),
    disjoint(T4, T5).

temas_por_dia([], []).
temas_por_dia([dia(_Dia, _Fecha, _Disp, _Carga, Items)|Rest], [Temas|RestTemas]) :-
    maplist(temas_de_item, Items, Tss),
    append(Tss, Todos),
    list_to_set(Todos, Temas),
    temas_por_dia(Rest, RestTemas).

temas_de_item(candidato(_I, _R, _M, Temas, _G), Temas).

disjoint([], _) :- !.
disjoint([H|T], Otros) :- \+ member(H, Otros), disjoint(T, Otros).

% ---- AC4: restricciones duras intactas tras la preferencia ----
test(restricciones_duras_ainda_cumplidas) :-
    Nivel = 1200,
    cargar_parametros('config/parametros.pl', Par),
    Candidatos = [candidato(p1, 1300, 30, [math], con_tema),
                  candidato(p2, 1310, 30, [dp], con_tema),
                  candidato(p3, 1350, 30, [math], con_tema),
                  candidato(p4, 1360, 30, [graphs], con_tema),
                  candidato(p5, 1390, 30, [], sin_tema)],
    Estados = [estado(math, debil), estado(dp, en_progreso)],
    % Dia 3 sin disponibilidad: debe quedar vacio.
    asignar_por_preferencia(Par, 4, [d1, d2, d3, d4], [90, 90, 0, 90], Candidatos,
                            Estados, [], Nivel, PlanDias),
    memberchk(dia(3, d3, 0, 0, []), PlanDias),
    carga_cabe(PlanDias),
    sin_repetidos(PlanDias),
    todos_de_lista(PlanDias, Candidatos),
    % Ningun candidato sin asignar cabe en el hueco de algun dia.
    sin_hueco_aprovechable(PlanDias, Candidatos),
    restricciones_duras_fixtures_compartidos.

% Pipeline real sobre los fixtures compartidos: los candidatos ya acotados por
% F0-04 pasan por la seleccion por preferencia y el plan resultante sigue
% cumpliendo todas las restricciones duras de F0-05, prerrequisitos incluidos.
restricciones_duras_fixtures_compartidos :-
    cargar_parametros('config/parametros.pl', Par),
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    leer_prerrequisitos('tests/fixtures/prerrequisitos_plan.csv', Pares),
    leer_historial('tests/fixtures/historial_plan.csv', Intentos),
    leer_disponibilidad('tests/fixtures/disponibilidad_plan.csv', DispL),
    fechas_de_plan('2026-11-23', 14, Fechas),
    disponibles_de(Fechas, DispL, Disponibles),
    Nivel = 1200,
    temas_del_catalogo(Par, Cat, TodosTemas),
    maplist(estado_de_tema_fixture(Par, Intentos, Idx), TodosTemas, Estados),
    problemas_candidatos(Par, Cat, Intentos, [], Pares, Estados, Nivel, Candidatos),
    Candidatos \== [],
    asignar_por_preferencia(Par, 14, Fechas, Disponibles, Candidatos, Estados,
                            Pares, Nivel, PlanDias),
    carga_cabe(PlanDias),
    sin_repetidos(PlanDias),
    todos_de_lista(PlanDias, Candidatos),
    sin_hueco_aprovechable(PlanDias, Candidatos),
    % Prerrequisitos (M1): cada problema asignado el dia D tiene todos sus
    % temas trabajables con los estados progresados hasta ese dia (RF-3.1).
    % El gating ya no se hace sobre los estados iniciales del pool: un tema
    % puede desbloquearse durante el plan (cabe_en_dia/min_dia).
    plan_respeta_trabajabilidad_por_dia(PlanDias, Pares, Estados, [dia_estados(1, Estados)]),
    % Dia con disponibilidad 0 vacio: nth1/3 recorre los dias con 0 minutos
    % del fixture (2026-11-25 es uno) y cada uno debe quedar vacio.
    forall(nth1(D, Disponibles, 0), memberchk(dia(D, _, 0, 0, []), PlanDias)).

% Misma forma que obtener_disponibles/3 de src/main.pl, sin cargar main.
% once/1 porque minutos_de_fecha/3 busca con member/2 y dejaria un
% choicepoint por fecha (plunit lo reportaria en la prueba).
disponibles_de([], _, []).
disponibles_de([Fecha|Fechas], Disponibilidad, [Minutos|Rest]) :-
    once(minutos_de_fecha(Fecha, Disponibilidad, Minutos)),
    disponibles_de(Fechas, Disponibilidad, Rest).

% Misma forma que estado_de_tema_candidatos/4 de src/main.pl, sin cargar main.
estado_de_tema_fixture(Par, Intentos, Idx, Tema, estado(Tema, Estado)) :-
    veredictos_por_tema(Par, Tema, Intentos, Idx, Veredictos),
    estado_tema(Par, Veredictos, Estado).

% M1: verifica RF-3.1 dia a dia con estados progresados. Cada tema de cada
% item asignado el dia D debe ser trabajable con los estados de ese dia
% (progresados con los aciertos de los dias previos).
plan_respeta_trabajabilidad_por_dia([], _, _, _).
plan_respeta_trabajabilidad_por_dia([dia(D, _F, _Disp, _C, Items)|Rest],
                                    Pares, _EstadosIniciales, EstadosDia) :-
    once(estados_de_dia(EstadosDia, D, EstadosD)),
    forall((member(candidato(_I, _R, _M, Temas, _G), Items),
            member(Tema, Temas)),
           once(tema_trabajable(Tema, Pares, EstadosD))),
    once(anadir_dia_siguiente(EstadosDia, D, Items, EstadosDiaSiguiente)),
    plan_respeta_trabajabilidad_por_dia(Rest, Pares, _EstadosIniciales,
                                        EstadosDiaSiguiente).

% ---- AC5: orden de importancia debil > banda > progresiva > variedad ----
% Los casos se comprueban en el resultado: que problema se lleva el hueco
% escaso y en que orden se lista el dia. Los identificadores se eligen para
% que el desempate alfabetico NUNCA produzca por si solo el resultado
% esperado: si un peso dejara de aplicarse, la prueba falla.
test(orden_importancia_pesos) :-
    Nivel = 1200,
    cargar_parametros('config/parametros.pl', Par),
    % Caso 1: un debil fuera de banda gana a un en_progreso centrado en banda.
    % Cupo para un solo problema: se lo lleva el debil.
    C1 = [candidato(a_pro, 1350, 30, [dp], con_tema),
          candidato(z_deb, 1200, 30, [math], con_tema)],
    Estados1 = [estado(math, debil), estado(dp, en_progreso)],
    asignar_por_preferencia(Par, 1, [d1], [30], C1, Estados1, [], Nivel, Plan1),
    items_del_dia(Plan1, 1, [candidato(z_deb, 1200, 30, [math], con_tema)]),

    % Caso 2: debiles equivalentes, gana el mas centrado en la banda: los dos
    % caben el dia 1 y el centrado (1350) encabeza la lista del dia.
    C2 = [candidato(z_borde, 1300, 30, [math], con_tema),
          candidato(a_centro, 1350, 30, [math], con_tema)],
    Estados2 = [estado(math, debil)],
    asignar_por_preferencia(Par, 1, [d1], [60], C2, Estados2, [], Nivel, Plan2),
    items_del_dia(Plan2, 1, [candidato(a_centro, 1350, 30, [math], con_tema),
                             candidato(z_borde, 1300, 30, [math], con_tema)]),

    % Caso 3: a igualdad de debil y banda (1300 y 1400 estan a la misma
    % distancia del centro de la banda), gana el mas progresivo: el de 1300,
    % porque el objetivo del dia 1 es nivel+min.
    C3 = [candidato(a_alto, 1400, 30, [math], con_tema),
          candidato(z_bajo, 1300, 30, [math], con_tema)],
    Estados3 = [estado(math, debil)],
    asignar_por_preferencia(Par, 1, [d1], [60], C3, Estados3, [], Nivel, Plan3),
    items_del_dia(Plan3, 1, [candidato(z_bajo, 1300, 30, [math], con_tema),
                             candidato(a_alto, 1400, 30, [math], con_tema)]),

    % Caso 4: a igualdad de todo lo anterior, gana el que varia de tema.
    % El dia 1 (un problema) se lleva el de math; en el dia 2 compiten un
    % problema de math (repite el tema del dia anterior) y uno de dp (varia),
    % con el mismo rating: gana el de dp.
    C4 = [candidato(c_math, 1350, 30, [math], con_tema),
          candidato(a_math, 1400, 45, [math], con_tema),
          candidato(z_dp, 1400, 45, [dp], con_tema)],
    Estados4 = [estado(math, debil), estado(dp, debil)],
    asignar_por_preferencia(Par, 2, [d1, d2], [30, 45], C4, Estados4, [], Nivel, Plan4),
    items_del_dia(Plan4, 1, [candidato(c_math, 1350, 30, [math], con_tema)]),
    items_del_dia(Plan4, 2, [candidato(z_dp, 1400, 45, [dp], con_tema)]).

:- end_tests(preferencias).