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
    % Mismo rating: dia y puntuacion empatan, asi que solo el peso de debil
    % decide. Los identificadores van al reves (el en_progreso es el primero
    % alfabeticamente) para que el desempate no de por si solo el resultado.
    Candidatos = [candidato(a_pro, 1350, 30, [dp], con_tema),
                  candidato(z_deb, 1350, 30, [math], con_tema)],
    Estados = [estado(math, debil), estado(dp, en_progreso)],
    % Dias anteriores: un problema por dia, el debil cae en el dia 1.
    asignar_por_preferencia(2, [d1, d2], [30, 30], Candidatos, Estados, [], Nivel, Plan1),
    dia_de(Plan1, z_deb, 1),
    dia_de(Plan1, a_pro, 2),
    % A igual dia: con cupo amplio caben los dos el dia 1 y el debil va antes
    % en la lista del dia.
    asignar_por_preferencia(2, [d1, d2], [60, 60], Candidatos, Estados, [], Nivel, Plan2),
    items_del_dia(Plan2, 1, [candidato(z_deb, 1350, 30, [math], con_tema),
                             candidato(a_pro, 1350, 30, [dp], con_tema)]).

% ---- AC2: dificultad dentro de banda y creciente a lo largo del plan ----
test(dificultad_dentro_de_banda_y_creciente) :-
    Nivel = 1200,
    % Seis candidatos, coste 30, ratings repartidos por toda la banda [1300,1400].
    Candidatos = [candidato(p1, 1300, 30, [], sin_tema),
                  candidato(p2, 1310, 30, [], sin_tema),
                  candidato(p3, 1350, 30, [], sin_tema),
                  candidato(p4, 1360, 30, [], sin_tema),
                  candidato(p5, 1390, 30, [], sin_tema),
                  candidato(p6, 1400, 30, [], sin_tema)],
    Estados = [],
    % Tres dias, dos problemas por dia: todos los candidatos entran.
    asignar_por_preferencia(3, [d1, d2, d3], [60, 60, 60], Candidatos, Estados,
                            [], Nivel, PlanDias),
    todos_de_lista(PlanDias, Candidatos),
    % Todo asignado esta dentro de la banda [nivel+100, nivel+200].
    maplist(items_en_banda(Nivel, 100, 200), PlanDias),
    % La dificultad (promedio de rating) no decrece de un dia al siguiente,
    % saltando los dias sin asignacion.
    promedios_por_dia(PlanDias, Promedios),
    include(es_positivo, Promedios, ConAsignacion),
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

promedios_por_dia([], []).
promedios_por_dia([dia(_Dia, _Fecha, _Disp, _Carga, Items)|Rest], [Prom|RProms]) :-
    (   Items = [] -> Prom = 0
    ;   maplist(rating_de, Items, Rs),
        sumlist(Rs, S),
        length(Rs, L),
        Prom is S / L
    ),
    promedios_por_dia(Rest, RProms).

rating_de(candidato(_I, R, _M, _T, _G), R).

creciente([]) :- !.
creciente([_]) :- !.
creciente([A, B|Rest]) :- A =< B, creciente([B|Rest]).

% ---- AC3: no repite tema en dias consecutivos (cuando hay alternativas) ----
test(no_repete_tema_dias_consecutivos) :-
    % Dos temas alternativos A y B, dos problemas de cada uno, coste 30.
    % Cupo para dos problemas por dia en dos dias: hay alternativa, asi que
    % ningun tema puede caer en los dos dias.
    Candidatos = [candidato(a1, 1300, 30, [temaA], con_tema),
                  candidato(a2, 1310, 30, [temaA], con_tema),
                  candidato(b1, 1320, 30, [temaB], con_tema),
                  candidato(b2, 1330, 30, [temaB], con_tema)],
    Estados = [estado(temaA, sin_datos), estado(temaB, sin_datos)],
    asignar_por_preferencia(2, [d1, d2], [60, 60], Candidatos, Estados, [], 1200,
                            PlanDias),
    todos_de_lista(PlanDias, Candidatos),
    items_del_dia(PlanDias, 1, Items1),
    length(Items1, 2),
    items_del_dia(PlanDias, 2, Items2),
    length(Items2, 2),
    temas_por_dia(PlanDias, [T1, T2]),
    disjoint(T1, T2).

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
    Candidatos = [candidato(p1, 1300, 30, [math], con_tema),
                  candidato(p2, 1310, 30, [dp], con_tema),
                  candidato(p3, 1350, 30, [math], con_tema),
                  candidato(p4, 1360, 30, [graphs], con_tema),
                  candidato(p5, 1390, 30, [], sin_tema)],
    Estados = [estado(math, debil), estado(dp, en_progreso)],
    % Dia 3 sin disponibilidad: debe quedar vacio.
    asignar_por_preferencia(4, [d1, d2, d3, d4], [90, 90, 0, 90], Candidatos,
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
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    leer_prerrequisitos('tests/fixtures/prerrequisitos_plan.csv', Pares),
    leer_historial('tests/fixtures/historial_plan.csv', Intentos),
    leer_disponibilidad('tests/fixtures/disponibilidad_plan.csv', DispL),
    fechas_de_plan('2026-11-23', 14, Fechas),
    disponibles_de(Fechas, DispL, Disponibles),
    Nivel = 1200,
    temas_del_catalogo(Cat, TodosTemas),
    maplist(estado_de_tema_fixture(Intentos, Cat), TodosTemas, Estados),
    problemas_candidatos(Cat, Intentos, [], Pares, Estados, Nivel, Candidatos),
    Candidatos \== [],
    asignar_por_preferencia(14, Fechas, Disponibles, Candidatos, Estados,
                            Pares, Nivel, PlanDias),
    carga_cabe(PlanDias),
    sin_repetidos(PlanDias),
    todos_de_lista(PlanDias, Candidatos),
    sin_hueco_aprovechable(PlanDias, Candidatos),
    % Prerrequisitos: cada problema asignado tiene todos sus temas trabajables
    % (sus ancestros cubiertos), igual que exige F0-04.
    forall((member(dia(_, _, _, _, Items), PlanDias),
            member(candidato(_, _, _, Temas, _), Items)),
           forall(member(Tema, Temas), tema_trabajable(Tema, Pares, Estados))),
    % Dia con disponibilidad 0 vacio.
    forall((nth1(D, Disponibles, 0),
            memberchk(dia(D, _, 0, 0, []), PlanDias)),
           true).

% Misma forma que obtener_disponibles/3 de src/main.pl, sin cargar main.
% once/1 porque minutos_de_fecha/3 busca con member/2 y dejaria un
% choicepoint por fecha (plunit lo reportaria en la prueba).
disponibles_de([], _, []).
disponibles_de([Fecha|Fechas], Disponibilidad, [Minutos|Rest]) :-
    once(minutos_de_fecha(Fecha, Disponibilidad, Minutos)),
    disponibles_de(Fechas, Disponibilidad, Rest).

% Misma forma que estado_de_tema_candidatos/4 de src/main.pl, sin cargar main.
estado_de_tema_fixture(Intentos, Cat, Tema, estado(Tema, Estado)) :-
    veredictos_por_tema(Tema, Intentos, Cat, Veredictos),
    estado_tema(Veredictos, Estado).

% ---- AC5: orden de importancia debil > banda > progresiva > variedad ----
% Los casos se comprueban en el resultado: que problema se lleva el hueco
% escaso y en que orden se lista el dia. Los identificadores se eligen para
% que el desempate alfabetico NUNCA produzca por si solo el resultado
% esperado: si un peso dejara de aplicarse, la prueba falla.
test(orden_importancia_pesos) :-
    Nivel = 1200,
    % Caso 1: un debil fuera de banda gana a un en_progreso centrado en banda.
    % Cupo para un solo problema: se lo lleva el debil.
    C1 = [candidato(a_pro, 1350, 30, [dp], con_tema),
          candidato(z_deb, 1200, 30, [math], con_tema)],
    Estados1 = [estado(math, debil), estado(dp, en_progreso)],
    asignar_por_preferencia(1, [d1], [30], C1, Estados1, [], Nivel, Plan1),
    items_del_dia(Plan1, 1, [candidato(z_deb, 1200, 30, [math], con_tema)]),

    % Caso 2: debiles equivalentes, gana el mas centrado en la banda: los dos
    % caben el dia 1 y el centrado (1350) encabeza la lista del dia.
    C2 = [candidato(z_borde, 1300, 30, [math], con_tema),
          candidato(a_centro, 1350, 30, [math], con_tema)],
    Estados2 = [estado(math, debil)],
    asignar_por_preferencia(1, [d1], [60], C2, Estados2, [], Nivel, Plan2),
    items_del_dia(Plan2, 1, [candidato(a_centro, 1350, 30, [math], con_tema),
                             candidato(z_borde, 1300, 30, [math], con_tema)]),

    % Caso 3: a igualdad de debil y banda (1300 y 1400 estan a la misma
    % distancia del centro de la banda), gana el mas progresivo: el de 1300,
    % porque el objetivo del dia 1 es nivel+min.
    C3 = [candidato(a_alto, 1400, 30, [math], con_tema),
          candidato(z_bajo, 1300, 30, [math], con_tema)],
    Estados3 = [estado(math, debil)],
    asignar_por_preferencia(1, [d1], [60], C3, Estados3, [], Nivel, Plan3),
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
    asignar_por_preferencia(2, [d1, d2], [30, 45], C4, Estados4, [], Nivel, Plan4),
    items_del_dia(Plan4, 1, [candidato(c_math, 1350, 30, [math], con_tema)]),
    items_del_dia(Plan4, 2, [candidato(z_dp, 1400, 45, [dp], con_tema)]).

es_positivo(X) :- X > 0.

:- end_tests(preferencias).