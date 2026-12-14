% Pruebas unitarias del issue F0-03 (estados de tema y prerrequisitos).
% Una prueba por criterio de aceptacion, sin mocks. Usa el catalogo mini real,
% el historial real y el fixture de prerrequisitos mini.
:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/fallo.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- use_module(library(plunit)).
:- use_module(library(json)).
:- begin_tests(temas).

% Carga el catalogo mini una vez por prueba.
cargar_cat(Cat) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat).

% Borra un temporal sin ocultar un fallo previo (patron tmp_file/2).
borrar_si_existe(F) :- ( exists_file(F) -> delete_file(F) ; true ).

% ---- AC1: tabla de 14 casos (parametrizada) ----
test(estado_segun_tabla) :-
    Casos = [
        []-sin_datos,
        [acierto]-en_progreso,
        [fallo]-en_progreso,
        [fallo, acierto]-debil,
        [acierto, fallo, acierto, fallo]-debil,
        [fallo, acierto, fallo, acierto, fallo]-debil,
        [acierto, acierto, acierto, fallo, fallo]-debil,
        [acierto, acierto, fallo, acierto]-en_progreso,
        [acierto, acierto, acierto, acierto, fallo]-en_progreso,
        [acierto, acierto, fallo, fallo, acierto]-en_progreso,
        [acierto, acierto, acierto, acierto, acierto]-dominado,
        [acierto, acierto, fallo, acierto, acierto]-dominado,
        [fallo, acierto, acierto, acierto, acierto]-dominado,
        [fallo, fallo, fallo, acierto, acierto, acierto, acierto, acierto]-dominado
    ],
    check_casos(Casos).

check_casos([]).
check_casos([Secuencia-Esperado|Rest]) :-
    cargar_parametros('config/parametros.pl', Par),
    estado_tema(Par, Secuencia, Estado),
    assertion(Estado = Esperado),
    check_casos(Rest).

% ---- AC2: intentos de un problema con varios tags cuentan para cada tema ----
test(intento_cuenta_para_todos_sus_temas) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    leer_historial('tests/fixtures/historial_casos.csv', Intentos),
    veredictos_por_tema(Par, "math", Intentos, Idx, Vmath),
    length(Vmath, 6),
    % dp y greedy cuentan para 1850C que no esta en el historial => sin datos.
    veredictos_por_tema(Par, "dp", Intentos, Idx, Vdp),
    length(Vdp, 0),
    veredictos_por_tema(Par, "greedy", Intentos, Idx, Vgreedy),
    length(Vgreedy, 0).

% ---- AC2: tags de temas_ignorados no tienen estado ----
test(temas_ignorados_no_tienen_estado) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    % implementation es ignorado: 1850A, 1850B1, 1850B2, 1850H tienen este tag.
    leer_historial('tests/fixtures/historial_casos.csv', Intentos),
    veredictos_por_tema(Par, "implementation", Intentos, Idx, Vimpl),
    length(Vimpl, 0),
    % interactive, communication, *special no aparecen en el catálogo mini.
    veredictos_por_tema(Par, "interactive", Intentos, Idx, Vint),
    length(Vint, 0).

% ---- AC3: ancestros incluyen indirectos (A requiere B, B requiere C) ----
test(ancestros_incluyen_indirectos) :-
    Pares = ["a"-"b", "b"-"c"],
    ancestros("a", Pares, Anc),
    assertion(member("b", Anc)),
    assertion(member("c", Anc)),
    \+ member("a", Anc),
    % suelto, en el fixture mini, tiene prerrequisito vacio: no produce ancestro "".
    leer_prerrequisitos('tests/fixtures/prerrequisitos_mini.csv', ParesMini),
    ancestros("suelto", ParesMini, []).

% ---- AC4: trabajable exige todos los ancestros cubiertos ----
test(trabajable_exige_todos_los_ancestros) :-
    Pares = ["a"-"b", "b"-"c"],
    % c cubierto => b trabajable (su único ancestro es c)
    Estados1 = [estado("c", dominado)],
    assertion(tema_trabajable("b", Pares, Estados1)),
    % a requiere b y c; b no cubierto => a no trabajable
    \+ tema_trabajable("a", Pares, Estados1),
    % b y c cubiertos => a trabajable
    Estados2 = [estado("b", dominado), estado("c", dominado)],
    assertion(tema_trabajable("a", Pares, Estados2)).

% b no cubierto => a no trabajable.
test(trabajable_bloquea_si_ancestro_no_cubierto) :-
    Pares = ["a"-"b", "b"-"c"],
    Estados = [estado("c", en_progreso)], % b sin estado
    \+ tema_trabajable("a", Pares, Estados).

% ---- AC4: tema sin ancestros siempre trabajable ----
test(tema_sin_ancestros_siempre_trabajable) :-
    Pares = ["a"-"b"],
    Estados = [],
    assertion(tema_trabajable("b", Pares, Estados)).

% ---- AC5: ancestro debil o sin_datos bloquea ----
test(ancestro_debil_o_sin_datos_bloquea) :-
    Pares = ["a"-"b"],
    % b es debil => a no trabajable.
    Estados1 = [estado("b", debil)],
    \+ tema_trabajable("a", Pares, Estados1),
    % b es sin_datos => a no trabajable.
    Estados2 = [estado("b", sin_datos)],
    \+ tema_trabajable("a", Pares, Estados2).

% ---- AC6: ciclo reportado y codigo 1 ----
test(ciclo_se_reporta) :-
    Pares = ["a"-"b", "b"-"c", "c"-"a"],
    ciclo_prerrequisitos(Pares, Ciclo),
    assertion(Ciclo \== []),
    assertion(member("a", Ciclo)),
    assertion(member("b", Ciclo)),
    assertion(member("c", Ciclo)),
    % CLI real contra CSV temporal con ciclo: codigo 1, error: en stderr y los 3 temas aparecen.
    tmp_file(ciclo_ac6, TmpCsv),
    tmp_file(out_ac6, TmpOut),
    tmp_file(err_ac6, TmpErr),
    setup_call_cleanup(
        (   open(TmpCsv, write, Out),
            format(Out, 'tema,prerrequisito~n', []),
            format(Out, 'a,b~n', []),
            format(Out, 'b,c~n', []),
            format(Out, 'c,a~n', []),
            close(Out)
        ),
        (   format(atom(Cmd),
                   'swipl -q src/main.pl temas --catalogo tests/fixtures/catalogo_mini.json --prerrequisitos ~w --historial tests/fixtures/historial_casos.csv > ~w 2> ~w',
                   [TmpCsv, TmpOut, TmpErr]),
            shell(Cmd, Code),
            assertion(Code = 1),
            open(TmpErr, read, In),
            read_string(In, _, Err),
            close(In),
            ( sub_string(Err, _, _, _, 'error:') -> true ; assertion(false) ),
            ( sub_string(Err, _, _, _, 'a') -> true ; assertion(false) ),
            ( sub_string(Err, _, _, _, 'b') -> true ; assertion(false) ),
            ( sub_string(Err, _, _, _, 'c') -> true ; assertion(false) )
        ),
        ( borrar_si_existe(TmpCsv), borrar_si_existe(TmpOut), borrar_si_existe(TmpErr) )).

% ---- AC7: ignora comentarios y lineas vacias; linea con menos de 2 columnas error ----
test(prerrequisitos_ignora_comentarios) :-
    tmp_file(prer_ac7, Tmp),
    setup_call_cleanup(
        (   open(Tmp, write, Out),
            format(Out, 'tema,prerrequisito~n', []),
            format(Out, '# esto es un comentario~n', []),
            format(Out, '~n', []),
            format(Out, 'a,b~n', []),
            close(Out)
        ),
        (   leer_prerrequisitos(Tmp, Pares),
            assertion(member("a"-"b", Pares)),
            assertion(length(Pares, 1))
        ),
        borrar_si_existe(Tmp)).

% Caso: una sola columna, shell devuelve 1 y el stderr nombra el temporal y el numero 2.
test(error_linea_de_prerrequisitos) :-
    % Caso 1: una sola columna.
    tmp_file(prer_ac7_err1, Tmp1),
    tmp_file(out_ac7e1, TmpOut1),
    tmp_file(err_ac7e1, TmpErr1),
    setup_call_cleanup(
        (   open(Tmp1, write, Out1),
            format(Out1, 'tema,prerrequisito~n', []),
            format(Out1, 'sola_columna~n', []),
            close(Out1)
        ),
        (   format(atom(CmdA),
                   'swipl -q src/main.pl temas --catalogo tests/fixtures/catalogo_mini.json --prerrequisitos ~w --historial tests/fixtures/historial_casos.csv > ~w 2> ~w',
                   [Tmp1, TmpOut1, TmpErr1]),
            shell(CmdA, Code1),
            assertion(Code1 = 1),
            open(TmpErr1, read, In1),
            read_string(In1, _, Err1),
            close(In1),
            ( sub_string(Err1, _, _, _, "error:") -> true ; assertion(false) ),
            ( sub_string(Err1, _, _, _, Tmp1) -> true ; assertion(false) ),
            ( sub_string(Err1, _, _, _, "2") -> true ; assertion(false) )
        ),
        ( borrar_si_existe(Tmp1), borrar_si_existe(TmpOut1), borrar_si_existe(TmpErr1) )),

    % Caso 2: primera columna vacía (,b). Variables independientes del caso 1
    % (Tmp1/TmpOut1/TmpErr1 ya ligadas harían fallar open/3 y format/3 por unificación).
    tmp_file(prer_ac7_err2, Tmp2),
    tmp_file(out_ac7e2, TmpOut2),
    tmp_file(err_ac7e2, TmpErr2),
    setup_call_cleanup(
        (   open(Tmp2, write, Out2),
            format(Out2, 'tema,prerrequisito~n', []),
            format(Out2, ',b~n', []),
            close(Out2)
        ),
        (   format(atom(CmdB),
                   'swipl -q src/main.pl temas --catalogo tests/fixtures/catalogo_mini.json --prerrequisitos ~w --historial tests/fixtures/historial_casos.csv > ~w 2> ~w',
                   [Tmp2, TmpOut2, TmpErr2]),
            shell(CmdB, Code2),
            assertion(Code2 = 1),
            open(TmpErr2, read, In2),
            read_string(In2, _, Err2),
            close(In2),
            ( sub_string(Err2, _, _, _, "error:") -> true ; assertion(false) ),
            ( sub_string(Err2, _, _, _, Tmp2) -> true ; assertion(false) ),
            ( sub_string(Err2, _, _, _, "2") -> true ; assertion(false) )
        ),
        ( borrar_si_existe(Tmp2), borrar_si_existe(TmpOut2), borrar_si_existe(TmpErr2) )).

% ---- AC8: borrador real leido sin error y sin ciclos, 22 pares ----
test(borrador_de_prerrequisitos_es_valido) :-
    leer_prerrequisitos('datos/prerrequisitos.csv', Pares),
    assertion(length(Pares, 22)),
    ciclo_prerrequisitos(Pares, Ciclo),
    assertion(Ciclo = []),
    assertion(member("binary search"-"sortings", Pares)),
    assertion(member("string suffix structures"-"strings", Pares)).

% ---- AC9: umbral editable en otro archivo cambia el estado sin tocar src/ ----
test(umbral_editable_sin_tocar_codigo) :-
    tmp_file(parametros_temas, TmpParam),
    tmp_file(ac9_script, TmpScript),
    tmp_file(out_ac9, TmpOut),
    tmp_file(err_ac9, TmpErr),
    % Setup crea parametros y el script; Goal lanza el subproceso y verifica;
    % Cleanup borra los temporales. (Antes el borrado de parametros estaba en la
    % posicion de Goal y el trabajo en la de Cleanup, asi que parametros se
    % borraba antes de lanzar el subproceso: "source_sink ... does not exist".)
    setup_call_cleanup(
        (   open(TmpParam, write, Out),
            format(Out, 'ventana_estado(5).~n', []),
            format(Out, 'debil_min_intentos(2).~n', []),
            % 80%: [fallo, acierto] = 50% fallos => NO es debil (50 < 80), ni dominado (2 < 5): en_progreso.
            format(Out, 'debil_pct_fallos(80).~n', []),
            format(Out, 'dominado_min_intentos(5).~n', []),
            format(Out, 'dominado_max_fallos(1).~n', []),
            format(Out, 'temas_ignorados("implementation").~n', []),
            format(Out, 'temas_ignorados("*special").~n', []),
            format(Out, 'temas_ignorados(interactive).~n', []),
            format(Out, 'temas_ignorados(communication).~n', []),
            close(Out),
            open(TmpScript, write, Script),
            format(Script, ":- initialization(main).~n", []),
            format(Script, "main :- consult('src/temas.pl'),~n", []),
            format(Script, "    consult('src/parametros.pl'),~n", []),
            format(Script, "    consult('~w'),~n", [TmpParam]),
            format(Script, "    cargar_parametros('~w', Par),~n", [TmpParam]),
            format(Script, "    estado_tema(Par, [fallo, acierto], E), format('estado:~~w~~n', [E]), halt.~n", []),
            close(Script)
        ),
        (   format(atom(Cmd), 'swipl -q ~w > ~w 2> ~w', [TmpScript, TmpOut, TmpErr]),
            shell(Cmd, Code),
            assertion(Code = 0),
            open(TmpOut, read, In),
            read_string(In, _, Contenido),
            close(In),
            ( sub_string(Contenido, _, _, _, 'estado:en_progreso') -> true ; assertion(false) )
        ),
        ( borrar_si_existe(TmpParam),
          borrar_si_existe(TmpScript),
          borrar_si_existe(TmpOut),
          borrar_si_existe(TmpErr) )
    ).

% ---- AC10: comando temas imprime estado, intentos y trabajable por tema ----
test(comando_temas_imprime_estado) :-
    % 1) CLI real contra el fixture mini.
    tmp_file(out_temas, TmpOut),
    tmp_file(err_temas, TmpErr),
    setup_call_cleanup(
        true,
        (   format(atom(Cmd),
                   'swipl -q src/main.pl temas --catalogo tests/fixtures/catalogo_mini.json --prerrequisitos tests/fixtures/prerrequisitos_mini.csv --historial tests/fixtures/historial_casos.csv > ~w 2> ~w',
                   [TmpOut, TmpErr]),
            shell(Cmd, Code),
            assertion(Code = 0),
            open(TmpOut, read, In),
            read_string(In, _, Out),
            close(In),
            % Cada línea impresa incluye tema, estado, intentos y trabajable.
            lineas_de(Out, Lineas),
            (   Lineas = [] -> assertion(false) ; true ),
            maplist(linea_tiene_campos, Lineas),
            % 2) Orden alfabetico de los temas (cada linea empieza con 'tema: ').
            sort(Lineas, Ordenadas),
            assertion(Lineas = Ordenadas),
            % 3) Valor concreto: math con intentos: 6.
            (   member(Linea, Lineas), sub_string(Linea, _, _, _, 'tema: math') ->
                ( sub_string(Linea, _, _, _, 'intentos: 6') -> true ; assertion(false) )
            ;   assertion(false)
            ),
            ( sub_string(Out, _, _, _, 'trabajable: si') -> true ; assertion(false) )
        ),
        ( borrar_si_existe(TmpOut), borrar_si_existe(TmpErr) )),

    % 4) Caso con CSV temporal: math requiere dp => math no trabajable (dp sin_datos),
    %    dp independiente => trabajable: si.
    tmp_file(prer_ac10, TmpPrer2),
    tmp_file(out_ac10, TmpOut2),
    tmp_file(err_ac10, TmpErr2),
    setup_call_cleanup(
        (   open(TmpPrer2, write, Out2),
            format(Out2, 'tema,prerrequisito~n', []),
            format(Out2, 'math,dp~n', []),
            close(Out2)
        ),
        (   format(atom(Cmd2),
                   'swipl -q src/main.pl temas --catalogo tests/fixtures/catalogo_mini.json --prerrequisitos ~w --historial tests/fixtures/historial_casos.csv > ~w 2> ~w',
                   [TmpPrer2, TmpOut2, TmpErr2]),
            shell(Cmd2, Code2),
            assertion(Code2 = 0),
            open(TmpOut2, read, In2),
            read_string(In2, _, Out2Str),
            close(In2),
            lineas_de(Out2Str, Lineas2),
            (   member(Lm, Lineas2), sub_string(Lm, _, _, _, 'tema: math'), sub_string(Lm, _, _, _, 'trabajable: no') -> true ; assertion(false) ),
            (   member(Ld, Lineas2), sub_string(Ld, _, _, _, 'tema: dp'), sub_string(Ld, _, _, _, 'trabajable: si') -> true ; assertion(false) )
        ),
        ( borrar_si_existe(TmpPrer2), borrar_si_existe(TmpOut2), borrar_si_existe(TmpErr2) )).

lineas_de(Texto, Lineas) :-
    split_string(Texto, "\n", "", Partes),
    (   append(Pre, [""], Partes) ->
        excluir_vacias(Pre, Lineas)
    ;   excluir_vacias(Partes, Lineas)
    ).

excluir_vacias([], []).
excluir_vacias([L|Rest], Lineas) :-
    (   L = "" -> excluir_vacias(Rest, Lineas)
    ;   Lineas = [L|LineasRest], excluir_vacias(Rest, LineasRest)
    ).

linea_tiene_campos(Línea) :-
    (   sub_string(Línea, _, _, _, 'tema:') -> true ; assertion(false) ),
    (   sub_string(Línea, _, _, _, 'estado:') -> true ; assertion(false) ),
    (   sub_string(Línea, _, _, _, 'intentos:') -> true ; assertion(false) ),
    (   sub_string(Línea, _, _, _, 'trabajable:') -> true ; assertion(false) ).

cuenta_lineas(Texto, N) :-
    split_string(Texto, "\n", "", Partes),
    (   append(Pre, [""], Partes) -> length(Pre, N)
    ;   length(Partes, N)
    ).

:- end_tests(temas).
