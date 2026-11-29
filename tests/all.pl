% Arnés de pruebas del proyecto CPTrainPlan.
% Carga los módulos de F0-01 (catalogo, limites, parametros), F0-02
% (historial, fallo) y F0-03 (prerrequisitos, temas), y las pruebas de
% los tres issues, con rutas relativas al propio tests/all.pl.
:- use_module(library(plunit)).

:- initialization(run_tests, main).

:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').

:- consult('test_catalogo.pl').
:- consult('test_fallo.pl').
:- consult('test_temas.pl').

run_tests :- plunit:run_tests.
