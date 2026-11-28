% Arnés de pruebas del proyecto CPTrainPlan.
% Carga únicamente los módulos de F0-01 (catalogo, limites, parametros)
% y F0-02 (historial, fallo), y las pruebas de ambos issues, con rutas
% relativas al propio tests/all.pl.
:- use_module(library(plunit)).

:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').

:- consult('test_catalogo.pl').
:- consult('test_fallo.pl').
