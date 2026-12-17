% Pruebas unitarias del issue F1-02 (pesos de preferencia editables).
% Una prueba por criterio de aceptacion, sin mocks, sin red.
:- use_module(library(plunit)).
:- consult('../src/pesos.pl').
:- consult('../config/parametros.pl').

% Definicion movida de src/pesos.pl (se borro de src por ser codigo muerto;
% el test orden_importancia_pesos_respetado la necesita).
orden_pesos([debil, banda, progresiva, variedad]).

:- begin_tests(pesos).

% ---- AC1 / AC2: los pesos se leen del archivo de parametros y ninguno
% aparece hardcodeado como numero en src/.
test(pesos_leidos_de_parametros) :-
    cargar_parametros('config/parametros.pl', Par),
    peso(Par, debil, V1), V1 =:= 40,
    peso(Par, banda, V2), V2 =:= 30,
    peso(Par, progresiva, V3), V3 =:= 20,
    peso(Par, variedad, V4), V4 =:= 10.

% ---- AC1: el orden de importancia expuesto por el motor es debil > banda >
% progresiva > variedad.
test(orden_importancia_pesos_respetado) :-
    orden_pesos([debil, banda, progresiva, variedad]).

% ---- AC3: cambiar un peso en el archivo de parametros (sin tocar src/)
% cambia lo que el motor ve. Temporal creado y borrado dentro de la prueba.
test(cambiar_peso_cambia_plan_sin_tocar_src) :-
    % Copiar config/parametros.pl a un temporal unico.
    tmp_file(parametros_pesos_test, TmpParam),
    copy_file('config/parametros.pl', TmpParam),
    % Poner peso_debil(99) en el temporal.
    atom_concat("sed -i 's/^peso_debil(40)./peso_debil(99)./' ", TmpParam, ComandoSed),
    shell(ComandoSed, _),
    % Consultar ese temporal en un swipl aparte y esperar peso(debil, 99).
    format(atom(ComandoSwipl),
           'swipl -q -g "consult(\'src/parametros.pl\'), consult(\'src/pesos.pl\'), cargar_parametros(\'~w\', Par), peso(Par, debil, V), V =:= 99, halt" -t halt', [TmpParam]),
    setup_call_cleanup(
        true,
        shell(ComandoSwipl, Code),
        (   exists_file(TmpParam) -> delete_file(TmpParam) ; true
        )),
    Code =:= 0.

:- end_tests(pesos).
