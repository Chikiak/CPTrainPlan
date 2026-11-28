% Arnés de pruebas del proyecto CPTrainPlan.
% Carga únicamente los módulos de F0-01 (catalogo, limites, parametros)
% y las pruebas de este issue, con rutas relativas al propio tests/all.pl.
:- use_module(library(plunit)).

:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').

:- consult('test_catalogo.pl').
