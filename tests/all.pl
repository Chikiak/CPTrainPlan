:- set_prolog_flag(encoding, utf8).
:- setenv('LC_CTYPE','C.UTF-8').
% Arnés de pruebas del proyecto CPTrainPlan.
% Carga los módulos y las pruebas de F0-01 a F0-04, con rutas relativas
% al propio tests/all.pl.
:- use_module(library(plunit)).

:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../src/parametros.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/verificaciones.pl').
:- consult('../src/repasos.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- consult('../src/candidatos.pl').
:- consult('../src/disponibilidad.pl').
:- consult('../src/plan.pl').
:- consult('../src/salida.pl').
:- consult('../src/pesos.pl').
:- consult('../src/preferencias.pl').
:- consult('../src/eventos.pl').
:- consult('../src/replan.pl').
% cmd_plan/1, cmd_replanificar/1 y project_root/1 (resolucion de rutas
% relativas) se necesitan para llamar al nucleo directamente desde las pruebas.
:- consult('../src/main.pl').

:- consult('test_catalogo.pl').
:- consult('test_disponibilidad.pl').
:- consult('test_fallo.pl').
:- consult('test_repasos.pl').
:- consult('test_temas.pl').
:- consult('test_b5.pl').
:- consult('test_candidatos.pl').
:- consult('test_plan.pl').
:- consult('test_salida.pl').
:- consult('test_e2e.pl').
:- consult('test_nivel.pl').
:- consult('test_pesos.pl').
:- consult('test_preferencias.pl').
:- consult('test_desbloqueo.pl').
:- consult('test_reserva_repaso.pl').
:- consult('test_asignacion_repaso.pl').
:- consult('test_f1_e2e.pl').
:- consult('test_f2_e2e.pl').
:- consult('test_fechas.pl').
:- consult('test_simulacro.pl').
:- consult('test_verificacion.pl').
:- consult('test_eventos.pl').
:- consult('test_plan_vigente.pl').
:- consult('test_replanificacion.pl').
:- consult('test_f3_e2e.pl').
:- consult('test_m5.pl').

:- initialization(plunit:run_tests, main).
