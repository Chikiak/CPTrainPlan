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
    cargar_parametros('config/parametros.pl', Par),
    Pares = [b-a],
    Estados = [estado(a, en_progreso), estado(b, sin_datos)],
    Candidatos = [candidato(pb, 1300, 30, [b], con_tema)],
    asignar_por_preferencia(Par, 2, [d1, d2], [60, 60], Candidatos, Estados, Pares,
                            1200, Plan),
    dia_de(Plan, pb, 1).

% ---- AC4.2 / AC2: prerrequisito cubierto dentro del plan => trabajable desde el dia siguiente
test(tema_desbloqueado_durante_plan_dia_siguiente) :-
    % c requiere b, b requiere a. a cubierto al inicio; b se asigna el dia 1
    % y se cubre, así que c se desbloquea desde el dia 2.
    cargar_parametros('config/parametros.pl', Par),
    Pares = [b-a, c-b],
    Estados = [estado(a, en_progreso), estado(b, sin_datos), estado(c, sin_datos)],
    Candidatos = [candidato(pb, 1300, 30, [b], con_tema),
                  candidato(pc, 1300, 30, [c], con_tema)],
    asignar_por_preferencia(Par, 3, [d1, d2, d3], [60, 60, 60], Candidatos, Estados,
                            Pares, 1200, Plan),
    dia_de(Plan, pb, 1),
    dia_de(Plan, pc, Dc),
    Dc >= 2.

% ---- AC4.3 / AC3: prerrequisito nunca cubierto => nunca trabajable ni asignado
test(tema_sin_prerrequisito_cubierto_no_trabajable) :-
    % c requiere b, b requiere a. Ninguno de a ni b se cubre en el plan: no hay
    % candidatos de a ni b, así que c nunca se desbloquea y nunca se asigna.
    cargar_parametros('config/parametros.pl', Par),
    Pares = [b-a, c-b],
    Estados = [estado(a, sin_datos), estado(b, sin_datos), estado(c, sin_datos)],
    Candidatos = [candidato(pc, 1300, 30, [c], con_tema)],
    asignar_por_preferencia(Par, 5, [d1, d2, d3, d4, d5],
                            [60, 60, 60, 60, 60], Candidatos, Estados, Pares,
                            1200, Plan),
    \+ dia_de(Plan, pc, _).

% ---- Regresion: ultimo_dia_estados/2 devuelve el ULTIMO dia de la lista ----
% La lista de estados se construye en orden ascendente (dia_estados(1,...),
% dia_estados(2,...), ...). ultimo_dia_estados/2 casaba con la CABEZA, asi que
% su primera solucion era siempre el dia 1: min_dia/4 solo encontraba dias por
% backtracking y, con un dia sin asignaciones (hueco en la lista), los estados
% acumulados se recalculaban sobre el dia 1 y se perdían aciertos.

% La primera solucion es el ultimo dia, no el primero (once/1 compromete la
% primera solucion: sin el arreglo esta prueba falla con MaxD = 1).
test(ultimo_dia_estados_devuelve_el_ultimo_dia) :-
    EstadosDia = [dia_estados(1, [estado(a, en_progreso)]),
                  dia_estados(2, [estado(a, en_progreso), estado(b, en_progreso)]),
                  dia_estados(3, [estado(a, en_progreso), estado(b, en_progreso),
                                  estado(c, en_progreso)])],
    once(ultimo_dia_estados(EstadosDia, MaxD)),
    MaxD =:= 3.

% Estados de un dia sin entrada propia (hueco): los del ultimo dia con
% entrada ANTERIOR, no los del dia 1 ni los de un dia posterior.
test(estados_de_dia_con_hueco_usa_el_ultimo_anterior) :-
    EstadosDia = [dia_estados(1, [estado(b, sin_datos)]),
                  dia_estados(4, [estado(b, en_progreso)])],
    once(estados_de_dia(EstadosDia, 3, E3)),
    memberchk(estado(b, sin_datos), E3),
    once(estados_de_dia(EstadosDia, 5, E5)),
    memberchk(estado(b, en_progreso), E5).

% min_dia/4 debe ser determinista: la primera solucion ya es el primer dia
% trabajable (sin depender del backtracking sobre las soluciones).
test(min_dia_primer_dia_trabajable_determinista) :-
    Pares = [b-a, c-b],
    EstadosDia = [dia_estados(1, [estado(a, en_progreso), estado(b, sin_datos),
                                  estado(c, sin_datos)]),
                  dia_estados(2, [estado(a, en_progreso), estado(b, en_progreso),
                                  estado(c, sin_datos)])],
    once(min_dia(candidato(pc, 1300, 30, [c], con_tema), Pares, EstadosDia, Dc)),
    Dc =:= 2.

% estados_con_asignados/3 (especificación de F1-04): un problema asignado el
% día k cuenta como acierto de sus temas desde el día k+1, progreso monótono.
test(estados_con_asignados_progreso_monotono) :-
    Estados = [estado(a, en_progreso), estado(b, sin_datos)],
    Asignados = [dia(1, f1, 30, 30, [candidato(pb, 1300, 30, [b], con_tema)])],
    estados_con_asignados(Estados, Asignados, EstadosDia),
    memberchk(dia_estados(1, E1), EstadosDia),
    memberchk(estado(b, sin_datos), E1),
    memberchk(dia_estados(2, E2), EstadosDia),
    memberchk(estado(b, en_progreso), E2).

% ---- Regresion: tema de un candidato asignado AUSENTE de Estados0 ----
% Caso sintetico parcial: el tema z del candidato asignado no figura en los
% estados del dia (no estaba en Estados0). Un acierto debe hacerlo progresar
% limpiamente a estado(z, en_progreso) (equivale a sin_datos + acierto) en
% lugar de ignorarlo; ignorarlo dejaba el tema sin estado y el desbloqueo de
% sus dependientes no operaba. El tema presente no se degrada (a sigue
% sin_datos al no tener acierto todavia).
test(tema_ausente_en_estados_progresa_a_en_progreso) :-
    EstadosDiaAnt = [dia_estados(1, [estado(a, sin_datos)])],
    Items = [candidato(pz, 1300, 30, [z], con_tema)],
    anadir_dia_siguiente(EstadosDiaAnt, 1, Items, EstadosDiaNuevo),
    memberchk(dia_estados(2, E2), EstadosDiaNuevo),
    memberchk(estado(z, en_progreso), E2),
    memberchk(estado(a, sin_datos), E2).

% ---- Regresion de punta a punta: hueco en la lista de estados ----
% Cadena b-a, c-b, w-b, w-c (w exige b y c). Disponibilidad 30/0/30/30:
%   dia 1: pb (b, min_dia 1). Dia 2: sin disponibilidad (HUECO: no hay
%   entrada de estados para el dia 2). Dia 3: pc (c, min_dia 2). Dia 4: pw
%   (w) es trabajable desde el dia 4 (b cubierto el dia 1, c el dia 3) y hay
%   cupo: debe asignarse el dia 4.
% Con ultimo_dia_estados devolviendo la cabeza, la entrada del dia 4 se
% calculaba sobre los estados del dia 1 (sin el acierto de b), w figuraba
% con su prerrequisito b sin cubrir y NUNCA se ofrecia: el dia 4 quedaba
% vacio teniendo cupo, es decir el desbloqueo no operaba.
test(tema_desbloqueado_con_hueco_se_asigna) :-
    cargar_parametros('config/parametros.pl', Par),
    Pares = [b-a, c-b, w-b, w-c],
    Estados = [estado(a, en_progreso), estado(b, sin_datos),
               estado(c, sin_datos), estado(w, sin_datos)],
    Candidatos = [candidato(pb, 1300, 30, [b], con_tema),
                  candidato(pc, 1300, 30, [c], con_tema),
                  candidato(pw, 1300, 30, [w], con_tema)],
    asignar_por_preferencia(Par, 4, [d1, d2, d3, d4], [30, 0, 30, 30],
                            Candidatos, Estados, Pares, 1200, Plan),
    dia_de(Plan, pb, 1),
    dia_de(Plan, pc, 3),
    dia_de(Plan, pw, 4).

% ---- AC4.4 / AC4: cadena A->B->C, historial solo cubre A.
% Los problemas de B se asignan desde el dia 1; los de C solo a partir del dia
% siguiente a la asignacion de un problema de B.
test(no_asigna_antes_de_cubrir_ancestros) :-
    cargar_parametros('config/parametros.pl', Par),
    Pares = [b-a, c-b],
    Estados = [estado(a, en_progreso), estado(b, sin_datos), estado(c, sin_datos)],
    Candidatos = [candidato(pa, 1300, 30, [a], con_tema),
                  candidato(pb, 1300, 30, [b], con_tema),
                  candidato(pc, 1300, 30, [c], con_tema)],
    asignar_por_preferencia(Par, 4, [d1, d2, d3, d4],
                            [60, 60, 60, 60], Candidatos, Estados, Pares,
                            1200, Plan),
    dia_de(Plan, pb, 1),
    dia_de(Plan, pc, Dc),
    Dc >= 2.

% Definiciones movidas de src/temas.pl (borradas por codigo muerto;
% necesarias por el test estados_con_asignados_progreso_monotono).
estados_con_asignados(EstadosIniciales, Asignados, EstadosDia) :-
    (   Asignados = [] ->
        EstadosDia = [dia_estados(1, EstadosIniciales)]
    ;
        max_dia_asignado(Asignados, MaxD),
        Limite is MaxD + 2,
        estados_para_dias(1, Limite, Asignados, EstadosIniciales, EstadosDia)
    ).

estados_para_dias(D, Limite, _Asignados, _Estados, []) :- D >= Limite, !.
estados_para_dias(D, Limite, Asignados, EstadosPrevios,
                  [dia_estados(D, EstadosDia)|Resto]) :-
    estados_dia(EstadosPrevios, Asignados, D, EstadosDia),
    D1 is D + 1,
    estados_para_dias(D1, Limite, Asignados, EstadosDia, Resto).

estados_dia(EstadosBase, Asignados, D, EstadosDia) :-
    findall(estado(Tema, EstadoNuevo),
            (   member(estado(Tema, EstadoBase), EstadosBase),
                efecto_acierto_para_dia(Tema, Asignados, D, EstadoBase, EstadoNuevo)
            ),
            EstadosDia).

:- end_tests(desbloqueo).
