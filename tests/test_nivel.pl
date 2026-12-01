% Pruebas unitarias del issue F1-01 (nivel deducido del historial).
% Una prueba por criterio de aceptacion, sin mocks, fixtures sinteticos.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- begin_tests(nivel).

:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/nivel.pl').
:- consult('../config/parametros.pl').

% ---- AC1.1: Con >= 5 aciertos nuevos, nivel = mediana del rating de los
% ultimos 10 aciertos nuevos (no repasos).
% Fixture historial_nivel.csv: 7 aciertos nuevos con ratings
% 1000, 1100, 1200, 1300, 1400, 1500, 1450 -> ordenados: 1000 1100 1200 1300
% 1400 1450 1500 -> mediana = 1300.
test(nivel_deducido_mediana_aciertos) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    leer_historial('tests/fixtures/historial_nivel.csv', Intentos),
    nivel_del_historial(Intentos, Cat, Nivel),
    Nivel =:= 1300.

% ---- AC1.2: Con < 5 aciertos nuevos, se usa nivel_inicial.
% historial_plan.csv tiene 3 aciertos nuevos y 1 fallo -> 3 < 5 -> nivel_inicial.
test(nivel_menos_de_5_usa_inicial) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    leer_historial('tests/fixtures/historial_plan.csv', Intentos),
    nivel_inicial(Inicial),
    nivel_del_historial(Intentos, Cat, Nivel),
    Nivel =:= Inicial.

% ---- AC1.3: Los repasos no cuentan para la mediana del nivel.
% 4 aciertos nuevos + 1 repaso de 2003A (mismo problema) = 4 nuevos < 5
% -> nivel_inicial (no mediana).
test(nivel_no_cuenta_repasos) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    leer_historial('tests/fixtures/historial_repasos.csv', Intentos),
    nivel_inicial(Inicial),
    nivel_del_historial(Intentos, Cat, Nivel),
    Nivel =:= Inicial.

% ---- AC1.4: Sin historial (solo cabecera), se usa nivel_inicial.
test(nivel_sin_historial_usa_inicial) :-
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    leer_historial('tests/fixtures/historial_vacio.csv', Intentos),
    nivel_inicial(Inicial),
    nivel_del_historial(Intentos, Cat, Nivel),
    Nivel =:= Inicial.

% ---- AC1.4b: Sin historial para deducir (nivel_inicial del archivo parametros).
test(nivel_inicial_leido_de_parametros) :-
    nivel_inicial(1200).

% ---- AC1.5: El comando plan sin --nivel deduce el nivel del historial.
test(comando_plan_sin_nivel_deduce) :-
    shell('swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_nivel.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --hoy 2026-11-23 --dias 3 --salida /tmp/plan_nivel.json', Code),
    Code =:= 0,
    open('/tmp/plan_nivel.json', read, In),
    json_read_dict(In, Dict),
    close(In),
    get_dict(nivel, Dict, Nivel),
    Nivel =:= 1300,
    delete_file('/tmp/plan_nivel.json').

:- end_tests(nivel).
