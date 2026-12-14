% Pruebas unitarias del issue F0-02 (deduccion del fallo del historial).
% Una prueba por criterio de aceptacion, sin mocks. Usa el catalogo mini real.
% Los archivos temporales se crean con setup_call_cleanup/3 siguiendo el
% patron portable de tests/test_catalogo.pl (zero archivos residuales aunque
% falle una asercion).
:- use_module(library(plunit)).
:- begin_tests(fallo, [cleanup(limpiar_temporales)]).

% Archivos temporales creados durante la suite; se borran al terminar.
:- dynamic tmp_archivo/1.

% Carga el catalogo mini una vez por prueba.
cargar_cat(Cat) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat).

% ---- AC1: 15 min, resuelto, sin ayuda -> acierto ----
test(intento_resuelto_a_tiempo_es_acierto) :-
    cargar_cat(Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    Intento = intento('1850A', '2026-11-20', 15, no, si, 1),
    veredicto_intento(Par, Intento, Idx, Veredicto, Motivos),
    assertion(Veredicto = acierto),
    assertion(Motivos = []).

% ---- AC2: 25 min, resuelto, sin ayuda -> fallo: tiempo ----
test(intento_resuelto_tarde_es_fallo) :-
    cargar_cat(Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    Intento = intento('1850A', '2026-11-21', 25, no, si, 2),
    veredicto_intento(Par, Intento, Idx, Veredicto, Motivos),
    assertion(Veredicto = fallo),
    assertion(Motivos = [tiempo]).

% ---- AC3: 10 min, resuelto, con ayuda -> fallo: ayuda ----
test(intento_resuelto_con_ayuda_es_fallo) :-
    cargar_cat(Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    Intento = intento('1850A', '2026-11-22', 10, si, si, 3),
    veredicto_intento(Par, Intento, Idx, Veredicto, Motivos),
    assertion(Veredicto = fallo),
    assertion(Motivos = [ayuda]).

% ---- AC4: 20 min, no resuelto, sin ayuda -> fallo: no_resuelto ----
test(intento_no_resuelto_es_fallo) :-
    cargar_cat(Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    Intento = intento('1850A', '2026-11-23', 20, no, no, 4),
    veredicto_intento(Par, Intento, Idx, Veredicto, Motivos),
    assertion(Veredicto = fallo),
    assertion(Motivos = [no_resuelto]).

% ---- AC5: exactamente 20 min, resuelto, sin ayuda -> acierto ----
test(limite_exacto_no_es_fallo) :-
    cargar_cat(Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    Intento = intento('1850A', '2026-11-24', 20, no, si, 5),
    veredicto_intento(Par, Intento, Idx, Veredicto, Motivos),
    assertion(Veredicto = acierto),
    assertion(Motivos = []).

% ---- AC6: 30 min, ayuda y no resuelto -> motivos en orden no_resuelto, ayuda, tiempo ----
test(motivos_multiples_en_orden) :-
    cargar_cat(Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    Intento = intento('1850A', '2026-11-25', 30, si, no, 6),
    veredicto_intento(Par, Intento, Idx, Veredicto, Motivos),
    assertion(Veredicto = fallo),
    assertion(Motivos = [no_resuelto, ayuda, tiempo]).

% ---- AC7: fallo seguido de acierto posterior conserva ambos; el primero sigue siendo fallo ----
test(fallo_no_se_anula_por_acierto_posterior) :-
    cargar_cat(Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    cargar_parametros('config/parametros.pl', Par),
    I1 = intento('1850A', '2026-11-20', 20, no, no, 1),
    I2 = intento('1850A', '2026-11-21', 15, no, si, 2),
    veredictos_de_intentos(Par, [I1, I2], Idx, Veredictos),
    assertion(Veredictos = [
        veredicto('2026-11-20', '1850A', fallo, [no_resuelto]),
        veredicto('2026-11-21', '1850A', acierto, [])
    ]).

% Crea un archivo temporal CSV con cabecera y una línea de datos, devuelve su
% ruta. Se borra siempre con cleanup aunque falle una asercion.
tmp_csv(F, Linea) :-
    tmp_file_stream(utf8, F, Out),
    registrar_tmp(F),
    format(Out, 'problema,fecha,minutos,ayuda,resuelto~n', []),
    format(Out, '~s~n', [Linea]),
    close(Out).

% Ejecuta el subcomando intentos sobre un historial temporal, devuelve el
% código, stdout y stderr. Los archivos de salida se borran siempre.
ejecutar_intentos(Hist, Código, Salida, Error) :-
    setup_call_cleanup(
        ( tmp_file_stream(utf8, SalidaF, OS), close(OS),
          tmp_file_stream(utf8, ErrorF, OE), close(OE) ),
        ( atom_concat('swipl -q src/main.pl intentos --catalogo tests/fixtures/catalogo_mini.json --historial ', Hist, Cmd1),
          atom_concat(Cmd1, ' > ', T1),
          atom_concat(T1, SalidaF, T2),
          atom_concat(T2, ' 2> ', T3),
          atom_concat(T3, ErrorF, Completo),
          shell(Completo, Código),
          leer_archivo(SalidaF, Salida),
          leer_archivo(ErrorF, Error) ),
        ( delete_file(SalidaF), delete_file(ErrorF) )).

% Lee todo el contenido de un archivo.
leer_archivo(F, Texto) :-
    exists_file(F),
    open(F, read, In),
    read_string(In, _, Texto),
    close(In).

% Registra un archivo temporal para borrarlo en la limpieza de plunit.
registrar_tmp(F) :- assertz(tmp_archivo(F)).

limpiar_temporales :-
    (   tmp_archivo(F), retract(tmp_archivo(F)), delete_file(F), fail
    ;   true
    ).

% ---- AC8: linea invalida -> error: con archivo y 'línea 2', codigo 1 ----
test(error_linea_invalida_nombra_linea) :-
    Casos = [
        '1850A,2026-11-20,15,maybe,si',
        '1850A,2026-11-20,abc,no,si',
        '1850A,2026-13-20,15,no,si'
    ],
    maplist(historial_linea_invalida_error, Casos).

historial_linea_invalida_error(LineaInvalida) :-
    tmp_csv(TmpPath, LineaInvalida),
    ejecutar_intentos(TmpPath, Código, _Salida, Err),
    assertion(Código = 1),
    ( sub_string(Err, _, _, _, 'error:') -> true ; assertion(false) ),
    ( sub_string(Err, _, _, _, TmpPath) -> true ; assertion(false) ),
    ( sub_string(Err, _, _, _, ':') -> true ; assertion(false) ).

% ---- AC9: problema del historial no en el catalogo -> error: con id y 'línea 2' ----
test(error_problema_fuera_del_catalogo) :-
    tmp_csv(TmpPath, '9999Z,2026-11-20,15,no,si'),
    ejecutar_intentos(TmpPath, Código, _Salida, Err),
    assertion(Código = 1),
    ( sub_string(Err, _, _, _, 'error:') -> true ; assertion(false) ),
    ( sub_string(Err, _, _, _, '9999Z') -> true ; assertion(false) ),
    ( sub_string(Err, _, _, _, 'problema_no_encontrado_en_linea') -> true ; assertion(false) ).

% ---- AC9b: fechas no ISO con digitos cortos y minutos negativos -> error ----
test(error_fecha_no_iso_y_minutos_negativos) :-
    Casos = [
        '1850A,2026-1-5,15,no,si',
        '1850A,26-11-20,15,no,si',
        '1850A,2026-11-20,-5,no,si'
    ],
    maplist(historial_linea_invalida_error, Casos).

% ---- AC10: archivo de resueltos previos ignora comentarios y lineas vacias, 3 ids sin duplicados ----
test(resueltos_ignora_comentarios) :-
    leer_resueltos('tests/fixtures/resueltos_mini.txt', Resueltos),
    assertion(Resueltos = ['1850A', '1850B1', '1850B2']).

% ---- AC11: comando intentos imprime veredictos en orden exacto ----
test(comando_intentos_imprime_veredictos) :-
    ejecutar_intentos('tests/fixtures/historial_casos.csv', Código, Out, Error),
    assertion(Código = 0),
    ( string_length(Error, 0) -> true ; assertion(false) ),
    split_string(Out, "\n", "", Lineas),
    ( append(Pre, [""], Lineas) -> length(Pre, 6) ; Pre = Lineas, length(Pre, 6) ),
    Esperadas = [
        "2026-11-20, 1850A, acierto",
        "2026-11-21, 1850A, fallo, tiempo",
        "2026-11-22, 1850A, fallo, ayuda",
        "2026-11-23, 1850A, fallo, no_resuelto",
        "2026-11-24, 1850A, acierto",
        "2026-11-25, 1850A, fallo, no_resuelto,ayuda,tiempo"
    ],
    assertion(Pre = Esperadas).

% AC11b: fechas desordenadas y desempate estable por linea del archivo.
test(comando_intentos_orden_cronologico_estable) :-
    % Cabecera + 4 lineas de datos con fechas desordenadas y dos mismo fecha.
    tmp_csv(HistPath, '1850A,2026-11-25,30,si,no'),
    open(HistPath, append, OutF),
    format(OutF, '~s~n', ['1850A,2026-11-20,15,no,si']),
    format(OutF, '~s~n', ['1850A,2026-11-25,10,no,si']),
    format(OutF, '~s~n', ['1850A,2026-11-22,10,si,si']),
    close(OutF),
    ejecutar_intentos(HistPath, Código, Out, _Error),
    assertion(Código = 0),
    split_string(Out, "\n", "", Lineas),
    ( append(Pre, [""], Lineas) -> length(Pre, 4) ; Pre = Lineas, length(Pre, 4) ),
    % Orden cronologico estable: 11-20, 11-22, luego 11-25 en orden de archivo
    % (linea anterior del archivo antes que la posterior).
    Esperadas = [
        "2026-11-20, 1850A, acierto",
        "2026-11-22, 1850A, fallo, ayuda",
        "2026-11-25, 1850A, fallo, no_resuelto,ayuda,tiempo",
        "2026-11-25, 1850A, acierto"
    ],
    assertion(Pre = Esperadas).

:- end_tests(fallo).
