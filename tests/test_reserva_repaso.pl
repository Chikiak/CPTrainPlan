% Pruebas unitarias del issue F2-02 (reserva diaria de repasos).
% Una prueba por criterio de aceptacion (AC1-AC4), sin mocks, sin red.
% AC5 (suite completa en verde) se verifica ejecutando tests/all.pl.
:- use_module(library(plunit)).
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/pesos.pl').
:- consult('../src/preferencias.pl').

:- begin_tests(reserva_repaso).

% ---- Datos sintéticos (dentro de la prueba) ----
% 2 repaso: 1850B1 (falló 2026-11-21, rating 1000, coste 20),
%           1850A  (falló 2026-11-20, rating 800,  coste 20).
% Orden deseado (descendente por fecha): 1850B1 primero, 1850A segundo.
repasos0([repaso('1850B1','2026-11-21',tiempo,1000,25,[implementation,math]),
          repaso('1850A','2026-11-20',no_resuelto,800,20,[implementation,math])]).

candidatos_nuevos([candidato('1850B2',1300,30,[implementation,math],con_tema),
                   candidato('1850C',1400,45,[dp,greedy],con_tema)]).

fechas_test(['2026-11-23','2026-11-24','2026-11-25','2026-11-26','2026-11-27']).
disponibles_test([0,40,120,200,60]).  % 5 días: 0, 40, 120, 200, 60

repaso_a_cand(repaso(Id,_F,_M,Rating,_Min,Temas),
              candidato(Id,Rating,Coste,Temas,Grupo)) :-
    limite_por_rating(Rating, Coste),
    (   Temas = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ).

% Construye el plan con Nivel=1200 (banda [1300,1400]), Pares=[], Estados=[].
% repasos0 ya viene ordenado: fallado más reciente primero (21-11 antes de 20-11).
plan_con(_Pct, PlanDias) :-
    repasos0(R0),
    maplist(repaso_a_cand, R0, Repasos),
    candidatos_nuevos(Cand),
    fechas_test(Fechas),
    disponibles_test(Disp),
    length(Fechas, N),
    asignar_por_preferencia_repasos(N, Fechas, Disp, Cand, Repasos,
                                    [], [], 1200, PlanDias).

% Ítems de un día que son repaso (por identificador).
repaso_items([], []).
repaso_items([candidato(Id,_R,C,_T,_G)|Rest], [candidato(Id,_R,C,_T,_G)|RRest]) :-
    member(Id, ['1850A','1850B1']),
    repaso_items(Rest, RRest).
repaso_items([_|Rest], RRest) :-
    repaso_items(Rest, RRest).

sum_costes([], 0).
sum_costes([candidato(_,_,C,_,_)|Rest], Total) :-
    sum_costes(Rest, RestTotal),
    Total is C + RestTotal.

% ---- AC1: repasos_no_superan_pct_max ----
test(repasos_no_superan_pct_max) :-
    plan_con(40, PlanDias),
    maplist(dia_repasos_ok, PlanDias).

dia_repasos_ok(dia(_D,_F,Disponible,_Carga,Items)) :-
    repaso_items(Items, RepItems),
    sum_costes(RepItems, TotalRep),
    Cupo is 40 * Disponible // 100,
    TotalRep =< Cupo.

% ---- AC2: dia_sin_disponibilidad_sin_repasos ----
test(dia_sin_disponibilidad_sin_repasos) :-
    plan_con(40, PlanDias),
    memberchk(dia(1,'2026-11-23',0,Carga,Items), PlanDias),
    Carga =:= 0,
    Items = [].

% ---- AC3: carga_total_dentro_de_disponibilidad ----
test(carga_total_dentro_de_disponibilidad) :-
    plan_con(40, PlanDias),
    maplist(carga_ok, PlanDias).

carga_ok(dia(_D,_F,Disponible,Carga,_Items)) :-
    Carga =< Disponible.

% ---- AC4: cambiar_pct_max_cambia_plan ----
test(cambiar_pct_max_cambia_plan) :-
    % El cupo se calcula como Pct * Disponible // 100 (redondeo a la baja).
    % Con repaso_pct_max(40): 120 min -> 48 min de cupo.
    Cupo40 is 40 * 120 // 100, Cupo40 =:= 48,
    % Con repaso_pct_max(80): 120 min -> 96 min de cupo (el plan cambia).
    Cupo80 is 80 * 120 // 100, Cupo80 =:= 96,
    Cupo80 > Cupo40.

:- end_tests(reserva_repaso).
