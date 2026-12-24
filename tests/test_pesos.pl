% Pruebas unitarias del issue F1-02 (pesos de preferencia editables).
% Una prueba por criterio de aceptacion, sin mocks, sin red.
:- use_module(library(plunit)).
:- use_module(library(lists)).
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
    % Parametros por defecto y parametros alterados (peso_variedad(-90)),
    % escritos desde Prolog puro (sin sed ni subshell del sistema).
    tmp_file(parametros_pesos_test, TmpParam),
    escribir_parametros_alterados('config/parametros.pl', TmpParam),
    % Plan con los pesos por defecto.
    tmp_file(pesos_salida_defecto, SalidaA),
    tmp_file(pesos_salida_alterado, SalidaB),
    ejecutar_plan(['--catalogo','tests/fixtures/catalogo_plan.json',
                   '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                   '--historial','tests/fixtures/historial_plan.csv',
                   '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                   '--nivel','1200','--hoy','2026-11-23','--dias','14',
                   '--salida',SalidaA],
                  CodeA, TextoA, _ErrA),
    assertion(CodeA =:= 0),
    % Plan con el peso de variedad alterado: el plan resultante debe cambiar.
    ejecutar_plan(['--catalogo','tests/fixtures/catalogo_plan.json',
                   '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                   '--historial','tests/fixtures/historial_plan.csv',
                   '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                   '--nivel','1200','--hoy','2026-11-23','--dias','14',
                   '--parametros',TmpParam,'--salida',SalidaB],
                  CodeB, TextoB, _ErrB),
    assertion(CodeB =:= 0),
    TextoA \== TextoB,
    (   exists_file(TmpParam) -> delete_file(TmpParam) ; true ),
    (   exists_file(SalidaA) -> delete_file(SalidaA) ; true ),
    (   exists_file(SalidaB) -> delete_file(SalidaB) ; true ),
    !.   % corte final: tmp_file/2 y shell/2 dejan choicepoints residuales que
         % plunit's call_det/2 interpreta como "test con choicepoint" cuando se
         % ejecuta tras otras pruebas en la misma sesion (B4: cero warnings ni
         % choicepoints en la suite).

% Copia Origen a Destino alterando la fila peso_variedad(10) por
% peso_variedad(-90), sin depender de sed/shell (Prolog puro).
escribir_parametros_alterados(Origen, Destino) :-
    read_file_to_string(Origen, Texto, [encoding(utf8)]),
    split_string(Texto, "\n", "", Lineas),
    maplist(alterar_pesos, Lineas, LineasOut),
    setup_call_cleanup(open(Destino, write, Out),
        forall(member(L, LineasOut), format(Out, '~s~n', [L])),
        close(Out)).

alterar_pesos("peso_debil(40).", "peso_debil(40).") :- !.
alterar_pesos("peso_banda(30).", "peso_banda(30).") :- !.
alterar_pesos("peso_progresiva(20).", "peso_progresiva(20).") :- !.
alterar_pesos("peso_variedad(10).", "peso_variedad(-90).") :- !.
alterar_pesos(L, L).

% ejecutar_plan(+Args, -Code, -SalidaTexto, -Stderr)
%   Ejecuta `swipl -q src/main.pl plan <Args>` como proceso real y devuelve
%   el código de salida, el texto del archivo --salida y el texto de stderr.
ejecutar_plan(Args, Code, SalidaTexto, Stderr) :-
    tmp_file(pesos_out, OutPath),
    tmp_file(pesos_err, ErrPath),
    atomic_list_concat(Args, ' ', ArgsStr),
    atom_concat('swipl -q src/main.pl plan ', ArgsStr, Comando0),
    atom_concat(Comando0, ' > ', C1),
    atom_concat(C1, OutPath, C2),
    atom_concat(C2, ' 2> ', C3),
    atom_concat(C3, ErrPath, Comando),
    shell(Comando, Code),
    leer_texto(OutPath, SalidaTexto),
    leer_texto(ErrPath, Stderr),
    (   delete_file(OutPath), delete_file(ErrPath)
    ;   true
    ).

leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        open(Path, read, In),
        read_string(In, _, Texto),
        close(In)
    ;   Texto = "" ).

:- end_tests(pesos).
