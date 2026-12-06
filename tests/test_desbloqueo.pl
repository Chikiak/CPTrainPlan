% Pruebas unitarias del issue F1-04 (desbloqueo de temas durante el plan).
% Una prueba por criterio de aceptacion, sin mocks, sin red.
% Los candidatos se construyen a mano (patron de test_preferencias.pl) para
% tener control total sobre temas, rating y minutos.
:- use_module(library(plunit)).
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- consult('../src/pesos.pl').
:- consult('../src/preferencias.pl').
:- consult('../src/plan.pl').
:- consult('../config/parametros.pl').

:- begin_tests(desbloqueo).

% ---- Auxiliares deterministas sobre dia(Dia, Fecha, Disponible, Carga, Items)
dia_de([dia(D, _F, _D, _C, Items)|_], Id, D) :-
    memberchk(candidato(Id, _R, _M, _T, _G), Items), !.
dia_de([_|PlanDias], Id, D) :- dia_de(PlanDias, Id, D).

% ---- AC4.1 / AC1: prerrequisito cubierto al inicio => trabajable desde el dia 1
test(tema_prerrequisito_cubierto_inicio_trabajable) :-
    % b requiere a; a esta cubierto (en_progreso) al inicio, b sin datos.
    Pares = [b-a],
    Estados = [estado(a, en_progreso), estado(b, sin_datos)],
    Candidatos = [candidato(pb, 1300, 30, [b], con_tema)],
    asignar_por_preferencia(2, [d1, d2], [60, 60], Candidatos, Estados, Pares,
                            1200, Plan),
    dia_de(Plan, pb, 1).

% ---- AC4.2 / AC2: prerrequisito cubierto dentro del plan => trabajable desde el dia siguiente
test(tema_desbloqueado_durante_plan_dia_siguiente) :-
    % c requiere b, b requiere a. a cubierto al inicio; b se asigna el dia 1
    % y se cubre, así que c se desbloquea desde el dia 2.
    Pares = [b-a, c-b],
    Estados = [estado(a, en_progreso), estado(b, sin_datos), estado(c, sin_datos)],
    Candidatos = [candidato(pb, 1300, 30, [b], con_tema),
                  candidato(pc, 1300, 30, [c], con_tema)],
    asignar_por_preferencia(3, [d1, d2, d3], [60, 60, 60], Candidatos, Estados,
                            Pares, 1200, Plan),
    dia_de(Plan, pb, 1),
    dia_de(Plan, pc, Dc),
    Dc >= 2.

% ---- AC4.3 / AC3: prerrequisito nunca cubierto => nunca trabajable ni asignado
test(tema_sin_prerrequisito_cubierto_no_trabajable) :-
    % c requiere b, b requiere a. Ninguno de a ni b se cubre en el plan: no hay
    % candidatos de a ni b, así que c nunca se desbloquea y nunca se asigna.
    Pares = [b-a, c-b],
    Estados = [estado(a, sin_datos), estado(b, sin_datos), estado(c, sin_datos)],
    Candidatos = [candidato(pc, 1300, 30, [c], con_tema)],
    asignar_por_preferencia(5, [d1, d2, d3, d4, d5],
                            [60, 60, 60, 60, 60], Candidatos, Estados, Pares,
                            1200, Plan),
    \+ dia_de(Plan, pc, _).

% ---- AC4.4 / AC4: cadena A->B->C, historial solo cubre A.
% Los problemas de B se asignan desde el dia 1; los de C solo a partir del dia
% siguiente a la asignacion de un problema de B.
test(no_asigna_antes_de_cubrir_ancestros) :-
    Pares = [b-a, c-b],
    Estados = [estado(a, en_progreso), estado(b, sin_datos), estado(c, sin_datos)],
    Candidatos = [candidato(pa, 1300, 30, [a], con_tema),
                  candidato(pb, 1300, 30, [b], con_tema),
                  candidato(pc, 1300, 30, [c], con_tema)],
    asignar_por_preferencia(4, [d1, d2, d3, d4],
                            [60, 60, 60, 60], Candidatos, Estados, Pares,
                            1200, Plan),
    dia_de(Plan, pb, 1),
    dia_de(Plan, pc, Dc),
    Dc >= 2.

:- end_tests(desbloqueo).
