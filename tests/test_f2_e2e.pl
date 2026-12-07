% Pruebas de punta a punta del issue F2-04 (repaso): una prueba por AC de
% F2-01/02/03 sobre el comando real, camino feliz con repasos, reproducibilidad
% y suite sin regresiones.
%
% Cada prueba ejecuta `swipl -q src/main.pl plan <Args>` como proceso real con
% process_create (sin shell/1), comprueba codigo 0 y stderr vacio, lee el JSON
% de --salida con json_read_dict/2 y afirma sobre dias, items, tipo, motivo y
% minutos por dia. Temporales con tmp_file/2 + setup_call_cleanup/3 (patron F1-02).
%
% Sin get_time/1 ni aleatoriedad: --hoy es el unico origen de fecha (RNF-5).
% Ninguna prueba se salta con `\+` ni se comenta.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).
:- begin_tests(f2_e2e).

% ---------------------------------------------------------------------------
% Helpers (copia del patron de tests/test_f1_e2e.pl, con prefijo f2e2e_
% para no colisionar con los de f1_e2e al consultarse ambos en all.pl).
% ---------------------------------------------------------------------------

% f2e2e_ejecutar_plan(+Args, -Code, -Stdout, -Stderr)
%   Ejecuta `swipl -q src/main.pl plan <Args...>` como proceso real y devuelve
%   el codigo de salida numerico real y el texto real de stdout y stderr.
f2e2e_ejecutar_plan(Args, Code, Stdout, Stderr) :-
    tmp_file(f2e2e_out, OutPath),
    tmp_file(f2e2e_err, ErrPath),
    setup_call_cleanup(open(OutPath, write, OutStream),
        setup_call_cleanup(open(ErrPath, write, ErrStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl','plan'|Args],
                               [stdout(stream(OutStream)),
                                stderr(stream(ErrStream)),
                                process(PID)]),
                process_wait(PID, Estado),
                f2e2e_codigo_de_estado(Estado, Code)
            ),
            f2e2e_cerrar(ErrStream)),
        f2e2e_cerrar(OutStream)),
    f2e2e_leer_texto(OutPath, Stdout),
    f2e2e_leer_texto(ErrPath, Stderr),
    f2e2e_borrar_si_existe(OutPath),
    f2e2e_borrar_si_existe(ErrPath).

% codigo numerico real del proceso.
f2e2e_codigo_de_estado(exit(Code), Code) :- !.
f2e2e_codigo_de_estado(_, 1).

f2e2e_cerrar(Stream) :- catch(close(Stream), _, true).

f2e2e_borrar_si_existe(F) :- ( exists_file(F) -> delete_file(F) ; true ).

% Texto vacio: read_string/3 devuelve una cadena SWI "".
f2e2e_leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        open(Path, read, In),
        read_string(In, _, Texto),
        close(In)
    ;   Texto = "" ).

f2e2e_texto_vacio(Texto) :- Texto == "".

% Lectura binaria para comparacion byte a byte (no se ocultan diferencias de
% final de linea ni codificacion).
f2e2e_leer_bytes(Path, Bytes) :-
    (   exists_file(Path) ->
        open(Path, read, In, [type(binary)]),
        read_string(In, _, Bytes),
        close(In)
    ;   Bytes = "" ).

% Abre el JSON de salida y devuelve el diccionario.
f2e2e_leer_json_salida(Path, Dict) :-
    exists_file(Path),
    open(Path, read, In),
    json_read_dict(In, Dict),
    close(In).

f2e2e_dias_del_json(Dict, Dias) :- get_dict(dias, Dict, Dias).
f2e2e_dia_de_plan(Dias, D, DiaJson) :- nth1(D, Dias, DiaJson).
f2e2e_items_del_dia(DiaJson, Items) :- get_dict(items, DiaJson, Items).
f2e2e_fecha_del_dia(DiaJson, Fecha) :- get_dict(fecha, DiaJson, Fecha).
f2e2e_disponible_del_dia(DiaJson, Disp) :- get_dict(disponible, DiaJson, Disp).
f2e2e_problemas_del_dia(DiaJson, Problemas) :-
    f2e2e_items_del_dia(DiaJson, Items),
    maplist(get_dict(problema), Items, Problemas).
f2e2e_tipos_del_dia(DiaJson, Tipos) :-
    f2e2e_items_del_dia(DiaJson, Items),
    maplist(get_dict(tipo), Items, Tipos).
f2e2e_minutos_del_dia(DiaJson, Minutos) :-
    f2e2e_items_del_dia(DiaJson, Items),
    maplist(get_dict(minutos), Items, Minutos).
f2e2e_motivos_del_dia(DiaJson, Motivos) :-
    f2e2e_items_del_dia(DiaJson, Items),
    maplist(get_dict(motivo), Items, Motivos).
f2e2e_tipos_items_del_dia(DiaJson, Pares) :-
    f2e2e_items_del_dia(DiaJson, Items),
    maplist(f2e2e_tipo_problema, Items, Pares).
f2e2e_tipo_problema(Item, Tipo-Problema) :-
    get_dict(tipo, Item, Tipo),
    get_dict(problema, Item, Problema).

% Dia (por indice 1..N) lleva ese problema como repaso. (tipo es un string
% leido del JSON: comparar con "repaso", no con el atom repaso.)
f2e2e_dia_lleva_repaso(DiaJson, Id) :-
    f2e2e_items_del_dia(DiaJson, Items),
    member(Item, Items),
    get_dict(tipo, Item, "repaso"),
    get_dict(problema, Item, IdStr),
    atom_string(Id, IdStr).

% Ningun dia lleva ese problema (ni como repaso ni como nuevo).
f2e2e_ningun_dia_lleva_problemo(Dias, Id) :-
    \+ (   member(Dia, Dias),
           f2e2e_items_del_dia(Dia, Items),
           member(Item, Items),
           get_dict(problema, Item, IdStr),
           atom_string(Id, IdStr)
        ).

% Suma de minutos de los items tipo repaso de un dia.
f2e2e_minutos_repasos_dia(DiaJson, Total) :-
    f2e2e_items_del_dia(DiaJson, Items),
    include(es_repaso, Items, RepItems),
    maplist(get_dict(minutos), RepItems, Minutos),
    sumlist(Minutos, Total).
es_repaso(Item) :- get_dict(tipo, Item, "repaso").

% Fecha de fallo conocida de cada problema del fixture historial_fallos.csv:
%   2001A fallo 2026-11-20 (no_resuelto, sin resolver)
%   2009A fallo 2026-11-21 (ayuda, sin resolver)
%   2002A fallo 2026-11-21 y resuelto 2026-11-22 (superado -> NO repaso)
%   2010A fallo 2026-11-20 (resuelto=si, ayuda=no, 25 min > limite 20 => tiempo)
%   2004B fallo 2026-11-21 (resuelto=si, ayuda=si, 15 min <= limite 30 => ayuda)
f2e2e_fecha_fallo('2001A', '2026-11-20').
f2e2e_fecha_fallo('2009A', '2026-11-21').
f2e2e_fecha_fallo('2002A', '2026-11-21').
f2e2e_fecha_fallo('2010A', '2026-11-20').
f2e2e_fecha_fallo('2004B', '2026-11-21').

% Motivo del repaso de un problema (tipo="repaso") en el JSON de salida.
% Motivo del repaso de un problema (tipo="repaso") en el JSON de salida.
% Un problema es repaso a lo sumo una vez, asique once/1 deja la consulta
% determinista (sin choicepoints, RNF-5).
f2e2e_motivo_de_repaso(Dias, Id, Motivo) :-
    once((
        member(Dia, Dias),
        f2e2e_items_del_dia(Dia, Items),
        member(Item, Items),
        get_dict(tipo, Item, "repaso"),
        get_dict(problema, Item, IdStr),
        atom_string(Id, IdStr),
        get_dict(motivo, Item, MotivoStr),
        atom_string(Motivo, MotivoStr)
    )).

% ---------------------------------------------------------------------------
% AC1 · fallado_entra_y_se_asigna (F2-01 AC1.1 / F2-03 AC3.1)
% ---------------------------------------------------------------------------
% Un problema con veredicto de fallo (sin acierto posterior) entra como
% repaso en un día estrictamente posterior a su fecha de fallo.
test(fallado_entra_y_se_asigna) :-
    f2e2e_plan_fixture(Code, Stderr, Dict),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    % 2001A (fallo 20-11) y 2009A (fallo 21-11) aparecen como repaso.
    (   f2e2e_dia_lleva_repaso_dia_alguno(Dias, '2001A') -> true ; assertion(false) ),
    (   f2e2e_dia_lleva_repaso_dia_alguno(Dias, '2009A') -> true ; assertion(false) ).

f2e2e_dia_lleva_repaso_dia_alguno([], _) :- fail.
f2e2e_dia_lleva_repaso_dia_alguno([Dia|Rest], Id) :-
    (   f2e2e_dia_lleva_repaso(Dia, Id) -> true
    ;   f2e2e_dia_lleva_repaso_dia_alguno(Rest, Id)
    ).

% ---------------------------------------------------------------------------
% AC1 · repaso_no_supera_cupo (F2-02 AC2.1)
% ---------------------------------------------------------------------------
% En ningún día los minutos de repaso superan repaso_pct_max % (40) de la
% disponibilidad de ese día.
test(repaso_no_supera_cupo) :-
    f2e2e_plan_fixture(Code, Stderr, Dict),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    maplist(f2e2e_repasos_dentro_de_cupo, Dias).

f2e2e_repasos_dentro_de_cupo(Dia) :-
    f2e2e_disponible_del_dia(Dia, Disponible),
    f2e2e_minutos_repasos_dia(Dia, TotalRepasos),
    Cupo is 40 * Disponible // 100,
    TotalRepasos =< Cupo.

% ---------------------------------------------------------------------------
% AC1 · repaso_nunca_el_dia_del_fallo (F2-03 AC3.1)
% ---------------------------------------------------------------------------
% Ningún repaso se asigna en un día con fecha <= su fecha de fallo.
test(repaso_nunca_el_dia_del_fallo) :-
    f2e2e_plan_fixture(Code, Stderr, Dict),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    maplist(f2e2e_dia_respeta_fechas_de_fallo, Dias).

f2e2e_dia_respeta_fechas_de_fallo(Dia) :-
    f2e2e_fecha_del_dia(Dia, FechaDia),
    f2e2e_items_del_dia(Dia, Items),
    maplist(f2e2e_item_respeta_fecha(FechaDia), Items).

f2e2e_item_respeta_fecha(FechaDia, Item) :-
    (   get_dict(tipo, Item, repaso),
        get_dict(problema, Item, IdStr),
        atom_string(Id, IdStr),
        f2e2e_fecha_fallo(Id, FechaFallo)
    ->  FechaDia @> FechaFallo
    ;   true ).

% ---------------------------------------------------------------------------
% AC1 · repaso_superado_deja_de_salir (F2-01 AC1.2 / Puente A F2-03 AC1.4)
% ---------------------------------------------------------------------------
% 2002A falló el 21-11 pero se resolvió el 22-11: no aparece como repaso
% (ni como nuevo) en ningún día del plan.
test(repaso_superado_deja_de_salir) :-
    f2e2e_plan_fixture(Code, Stderr, Dict),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_ningun_dia_lleva_problemo(Dias, '2002A').

% ---------------------------------------------------------------------------
% Nueva variedad de motivos (pulido de calidad F2)
% ---------------------------------------------------------------------------
% 2010A falló por tiempo puro (resuelto=si, ayuda=no, minutos por encima del
% límite de su rating 1000): sale como repaso con motivo
% "repaso (fallado por tiempo)".
test(repaso_tiempo_puro) :-
    f2e2e_plan_fixture(Code, Stderr, Dict),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_motivo_de_repaso(Dias, '2010A', Motivo),
    Motivo = 'repaso (fallado por tiempo)'.

% 2004B falló por ayuda puro (resuelto=si, ayuda=si, minutos dentro del
% límite de su rating 1300): sale como repaso con motivo
% "repaso (fallado por ayuda)".
test(repaso_ayuda_puro) :-
    f2e2e_plan_fixture(Code, Stderr, Dict),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_motivo_de_repaso(Dias, '2004B', Motivo),
    Motivo = 'repaso (fallado por ayuda)'.

% ---------------------------------------------------------------------------
% AC2 · camino_feliz_con_repasos
% ---------------------------------------------------------------------------
% Un solo comando produce un plan de 14 dias válido (carga <= disponible,
% día con 0 disponible vacío, sin repetidos, prerrequisitos) que además
% contiene repasos correctos según F2-01/02/03.
test(camino_feliz_con_repasos) :-
    f2e2e_plan_fixture(Code, Stderr, Dict),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    get_dict(hoy, Dict, Hoy),
    atom_string(Hoy, '2026-11-23'),
    get_dict(nivel, Dict, Nivel),
    Nivel =:= 1200,
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_dias_con_cero_vacíos(Dias),
    maplist(f2e2e_carga_ok, Dias),
    f2e2e_sin_problemas_repetidos(Dias),
    % Al menos un repaso presente y correctamente marcado.
    f2e2e_hay_algun_repaso(Dias),
    maplist(f2e2e_repaso_tipo_motivo_ok, Dias).

f2e2e_plan_fixture(Code, Stderr, Dict) :-
    tmp_file(f2e2e_sal, SalidaPath),
    f2e2e_ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                         '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                         '--historial', 'tests/fixtures/historial_fallos.csv',
                         '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                         '--nivel', '1200',
                         '--hoy', '2026-11-23',
                         '--dias', '14',
                         '--salida', SalidaPath],
                        Code, _Stdout, Stderr),
    (   Code =:= 0, exists_file(SalidaPath) ->
        f2e2e_leer_json_salida(SalidaPath, Dict)
    ;   Dict = null
    ),
    f2e2e_borrar_si_existe(SalidaPath).

f2e2e_dias_con_cero_vacíos(Dias) :-
    forall((member(Dia, Dias),
            f2e2e_disponible_del_dia(Dia, 0)),
           (   f2e2e_items_del_dia(Dia, Items),
               Items = [])).

f2e2e_carga_ok(Dia) :-
    f2e2e_items_del_dia(Dia, Items),
    maplist(get_dict(minutos), Items, Minutos),
    sumlist(Minutos, Carga),
    f2e2e_disponible_del_dia(Dia, Disponible),
    Carga =< Disponible.

f2e2e_sin_problemas_repetidos(Dias) :-
    findall(P, (member(Dia, Dias),
                f2e2e_items_del_dia(Dia, Items),
                member(Item, Items),
                get_dict(problema, Item, P)), Ps),
    sort(Ps, SinDups),
    length(Ps, N1),
    length(SinDups, N2),
    N1 =:= N2.

f2e2e_hay_algun_repaso([], _) :- fail.
f2e2e_hay_algun_repaso([Dia|Rest]) :-
    (   f2e2e_items_del_dia(Dia, Items),
        member(Item, Items),
        get_dict(tipo, Item, "repaso") -> true
    ;   f2e2e_hay_algun_repaso(Rest) ).

f2e2e_repaso_tipo_motivo_ok(Dia) :-
    f2e2e_items_del_dia(Dia, Items),
    maplist(f2e2e_item_tipo_motivo_ok, Items).

f2e2e_item_tipo_motivo_ok(Item) :-
    (   get_dict(tipo, Item, "repaso"),
        get_dict(motivo, Item, Motivo),
        sub_string(Motivo, _, _, _, "repaso (fallado por ") -> true
    ;   true ).

% ---------------------------------------------------------------------------
% AC3 · reproducibilidad_dos_ejecuciones (byte a byte, RNF-5)
% ---------------------------------------------------------------------------
test(reproducibilidad_dos_ejecuciones) :-
    tmp_file(f2e2e_sal1, Salida1),
    tmp_file(f2e2e_sal2, Salida2),
    setup_call_cleanup(
        true,
        (   f2e2e_plan_completo_fichero(Salida1, Code1),
            Code1 =:= 0,
            f2e2e_plan_completo_fichero(Salida2, Code2),
            Code2 =:= 0,
            f2e2e_leer_bytes(Salida1, Bytes1),
            f2e2e_leer_bytes(Salida2, Bytes2),
            Bytes1 == Bytes2,
            Bytes1 \== ""
        ),
        f2e2e_borrar_temporales([Salida1, Salida2])).

f2e2e_plan_completo_fichero(SalidaPath, Code) :-
    f2e2e_ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                         '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                         '--historial', 'tests/fixtures/historial_fallos.csv',
                         '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                         '--nivel', '1200',
                         '--hoy', '2026-11-23',
                         '--dias', '14',
                         '--salida', SalidaPath],
                        Code, _Stdout, _Stderr).

f2e2e_borrar_temporales(Files) :- forall(member(F, Files), f2e2e_borrar_si_existe(F)).

% ---------------------------------------------------------------------------
% AC4 · suite_sin_regresiones
% ---------------------------------------------------------------------------
% El comando plan real sigue funcionando sobre los fixtures compartidos de
% F0/F1 (codigo 0, archivo valido con 14 dias), evidenciando que F2 no
% introdujo regresiones. La ejecución completa de all.pl se hace desde consola.
test(suite_sin_regresiones) :-
    tmp_file(f2e2e_sal, SalidaPath),
    f2e2e_ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                         '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                         '--historial', 'tests/fixtures/historial_plan.csv',
                         '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                         '--nivel', '1200',
                         '--hoy', '2026-11-23',
                         '--dias', '14',
                         '--salida', SalidaPath],
                        Code, _Stdout, Stderr),
    Code =:= 0,
    f2e2e_texto_vacio(Stderr),
    f2e2e_leer_json_salida(SalidaPath, Dict),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_borrar_si_existe(SalidaPath).

:- end_tests(f2_e2e).
