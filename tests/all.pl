% Arnés de pruebas del proyecto CPTrainPlan.
% Carga los módulos y las pruebas de F0-01 a F0-04, con rutas relativas
% al propio tests/all.pl.
:- use_module(library(plunit)).

:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/repasos.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- consult('../src/candidatos.pl').
:- consult('../src/disponibilidad.pl').
:- consult('../src/plan.pl').
:- consult('../src/salida.pl').
:- consult('../src/pesos.pl').
:- consult('../src/preferencias.pl').

:- consult('test_catalogo.pl').
:- consult('tests/test_disponibilidad.pl').
:- consult('test_fallo.pl').
:- consult('test_repasos.pl').
:- consult('test_temas.pl').
:- consult('test_b5.pl').
:- consult('test_candidatos.pl').
:- consult('tests/test_plan.pl').
:- consult('tests/test_salida.pl').
:- consult('tests/test_e2e.pl').
:- consult('tests/test_nivel.pl').
:- consult('tests/test_pesos.pl').
:- consult('tests/test_preferencias.pl').
:- consult('tests/test_desbloqueo.pl').
:- consult('tests/test_reserva_repaso.pl').
:- consult('tests/test_asignacion_repaso.pl').
:- consult('tests/test_f1_e2e.pl').
:- consult('tests/test_f2_e2e.pl').
:- consult('tests/test_fechas.pl').

:- initialization(plunit:run_tests, main).
