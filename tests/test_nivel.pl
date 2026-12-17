% Pruebas unitarias del issue F1-01 (nivel deducido del historial).
% Una prueba por criterio de aceptacion, sin mocks, fixtures sinteticos.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/nivel.pl').
:- consult('../config/parametros.pl').

:- begin_tests(nivel).

% ---- AC1.1: Con >= 5 aciertos nuevos, nivel = mediana del rating de los
% ultimos 10 aciertos nuevos (no repasos).
% Fixture historial_nivel.csv: 7 aciertos nuevos con ratings
% 1000, 1100, 1200, 1300, 1400, 1500, 1450 -> ordenados: 1000 1100 1200 1300
% 1400 1450 1500 -> mediana = 1300.
test(nivel_deducido_mediana_aciertos) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    leer_historial('tests/fixtures/historial_nivel.csv', Intentos),
    nivel_del_historial(Par, Intentos, Idx, Nivel),
    Nivel =:= 1300.

% ---- AC1.2: Con < 5 aciertos nuevos, se usa nivel_inicial.
% historial_plan.csv tiene 3 aciertos nuevos y 1 fallo -> 3 < 5 -> nivel_inicial.
test(nivel_menos_de_5_usa_inicial) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    leer_historial('tests/fixtures/historial_plan.csv', Intentos),
    nivel_inicial(Par, Inicial),
    nivel_del_historial(Par, Intentos, Idx, Nivel),
    Nivel =:= Inicial.

% ---- AC1.3: Los repasos no cuentan para la mediana del nivel.
% 4 aciertos nuevos + 1 repaso de 2003A (mismo problema) = 4 nuevos < 5
% -> nivel_inicial (no mediana).
test(nivel_no_cuenta_repasos) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    leer_historial('tests/fixtures/historial_repasos.csv', Intentos),
    nivel_inicial(Par, Inicial),
    nivel_del_historial(Par, Intentos, Idx, Nivel),
    Nivel =:= Inicial.

% ---- AC1.4: Sin historial (solo cabecera), se usa nivel_inicial.
test(nivel_sin_historial_usa_inicial) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    leer_historial('tests/fixtures/historial_vacio.csv', Intentos),
    nivel_inicial(Par, Inicial),
    nivel_del_historial(Par, Intentos, Idx, Nivel),
    Nivel =:= Inicial.

% ---- AC1.4b: Sin historial para deducir (nivel_inicial del archivo parametros).
test(nivel_inicial_leido_de_parametros) :-
    cargar_parametros('config/parametros.pl', Par),
    nivel_inicial(Par, 1200).

% ---- AC1.5: El comando plan sin --nivel deduce el nivel del historial.
test(comando_plan_sin_nivel_deduce) :-
    tmp_file(plan_nivel, PlanPath),
    format(atom(Comando),
           'swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_nivel.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --hoy 2026-11-23 --dias 3 --salida ~w', [PlanPath]),
    setup_call_cleanup(
        true,
        (   (   shell(Comando, Code),
                Code =:= 0 ->
                open(PlanPath, read, In),
                json_read_dict(In, Dict),
                close(In),
                get_dict(nivel, Dict, Nivel),
                Nivel =:= 1300
            ;   assertion(false)
            )
        ),
        (   exists_file(PlanPath) -> delete_file(PlanPath) ; true
        )).

% ---- AC1.1b: Mediana con ratings duplicados (sort/2 los eliminaría y
% corrompería la mediana; msort/2 los conserva).
% ratings [1000, 1000, 1200, 1300, 1400] -> mediana = 1200 (elemento 3 de 5).
test(nivel_deducido_mediana_con_duplicados) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    Intentos = [
        intento('2001A', '2026-11-20', 15, 'no', 'si', 1),   % rating 1000
        intento('2009A', '2026-11-21', 15, 'no', 'si', 2),   % rating 1000 (duplicado)
        intento('2003B', '2026-11-22', 15, 'no', 'si', 3),   % rating 1200
        intento('2004B', '2026-11-23', 15, 'no', 'si', 4),   % rating 1300
        intento('2008B', '2026-11-24', 15, 'no', 'si', 5)    % rating 1400
    ],
    nivel_del_historial(Par, Intentos, Idx, Nivel),
    Nivel =:= 1200.

:- end_tests(nivel).
