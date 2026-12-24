% Pruebas de punta a punta del issue F2-04 (repaso): una prueba por AC de
% F2-01/02/03, camino feliz con repasos, reproducibilidad y suite sin
% regresiones.
%
% Ocho pruebas llaman directamente a cmd_plan/1 (antes lanzaban swipl como
% subproceso) y leen el JSON de --salida. La prueba de humo
% camino_feliz_con_repasos conserva la ejecucion real del CLI por subproceso
% (usa f2e2e_ejecutar_plan/4 y f2e2e_plan_fixture/3, que se mantienen).
%
% Sin get_time/1 ni aleatoriedad: --hoy es el unico origen de fecha (RNF-5).
% Ninguna prueba se salta con `\+` ni se comenta.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).

:- begin_tests(f2_e2e).

% ---------------------------------------------------------------------------
% Helpers: ejecucion real del CLI (subproceso) - solo la prueba de humo
% ---------------------------------------------------------------------------

% f2e2e_ejecutar_plan(+Args, -Code, -Stdout, -Stderr)
%   Ejecuta `swipl -q src/main.pl plan <Args...>` como proceso real.
f2e2e_ejecutar_plan(Args, Code, Stdout, Stderr) :-
    setup_call_cleanup(tmp_file_stream(utf8, OutPath, OutStream),
        setup_call_cleanup(tmp_file_stream(utf8, ErrPath, ErrStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl','plan'|Args],
                               [stdout(stream(OutStream)),
                                stderr(stream(ErrStream)),
                                stdin(null),
                                process(PID)]),
                process_wait(PID, Estado),
                f2e2e_codigo_de_estado(Estado, Code),
                f2e2e_leer_texto(OutPath, Stdout),
                f2e2e_leer_texto(ErrPath, Stderr)
            ),
            f2e2e_limpiar_temporal(ErrStream, ErrPath)),
        f2e2e_limpiar_temporal(OutStream, OutPath)).

f2e2e_codigo_de_estado(exit(Code), Code) :- !.
f2e2e_codigo_de_estado(_, 1).

f2e2e_cerrar(Stream) :- catch(close(Stream), _, true).

f2e2e_limpiar_temporal(Stream, Path) :-
    f2e2e_cerrar(Stream),
    (   exists_file(Path) -> delete_file(Path)
    ;   true
    ).

f2e2e_borrar_si_existe(F) :- ( exists_file(F) -> delete_file(F) ; true ).

f2e2e_texto_vacio(Texto) :- Texto == "".

f2e2e_leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        open(Path, read, In),
        read_string(In, _, Texto),
        close(In)
    ;   Texto = "" ).

f2e2e_leer_bytes(Path, Bytes) :-
    (   exists_file(Path) ->
        open(Path, read, In, [type(binary)]),
        read_string(In, _, Bytes),
        close(In)
    ;   Bytes = "" ).

f2e2e_leer_json_salida(Path, Dict) :-
    exists_file(Path),
    open(Path, read, In),
    json_read_dict(In, Dict),
    close(In).

% f2e2e_plan_fixture(+Code, -Stderr, -DictJSON)
%   Plan de repasos con fixtures compartidos (historial_fallos.csv) y
%   simulacro_cada_dias(0)/verificacion_cada_dias(0) por --parametros temporal.
%   Lo usa unicamente la prueba de humo camino_feliz_con_repasos.
f2e2e_plan_fixture(Code, Stderr, Dict) :-
    setup_call_cleanup(tmp_file_stream(utf8, SalidaPath, SalStream),
        setup_call_cleanup(tmp_file_stream(utf8, ParamPath, ParamStream),
            (   read_file_to_string('config/parametros.pl', Original, [encoding(utf8)]),
                (   sub_string(Original, A1, L1, D1, "simulacro_cada_dias(7).") ->
                    sub_string(Original, 0, A1, _, P1),
                    A1b is A1 + L1,
                    sub_string(Original, A1b, D1, 0, P2),
                    atom_concat(P1, "simulacro_cada_dias(0).", T1),
                    atom_concat(T1, P2, T2)
                ;   T2 = Original
                ),
                (   sub_string(T2, A2, L2, D2, "verificacion_cada_dias(7).") ->
                    sub_string(T2, 0, A2, _, P3),
                    A2b is A2 + L2,
                    sub_string(T2, A2b, D2, 0, P4),
                    atom_concat(P3, "verificacion_cada_dias(0).", T3),
                    atom_concat(T3, P4, Modificada)
                ;   Modificada = T2
                ),
                format(ParamStream, '~s', [Modificada]),
                flush_output(ParamStream),
                close(ParamStream),
                f2e2e_ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                                    '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                                    '--historial', 'tests/fixtures/historial_fallos.csv',
                                    '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                                    '--nivel', '1200',
                                    '--hoy', '2026-11-23',
                                    '--dias', '14',
                                    '--parametros', ParamPath,
                                    '--salida', SalidaPath],
                                   Code, _Stdout, Stderr),
                (   Code =:= 0, exists_file(SalidaPath) ->
                    f2e2e_leer_json_salida(SalidaPath, Dict)
                ;   Dict = null
                )
            ),
            (   catch(close(ParamStream), _, true),
                f2e2e_borrar_si_existe(ParamPath)
            )),
        (   f2e2e_cerrar(SalStream),
            f2e2e_borrar_si_existe(SalidaPath)
        )).

% ---------------------------------------------------------------------------
% Helpers: llamada directa al nucleo (antes subproceso)
% ---------------------------------------------------------------------------

% f2e2e_plan_repasos(+ArgsExtra, -DictJSON)
%   cmd_plan directo sobre historial_fallos.csv con simulacro_cada_dias(0) y
%   verificacion_cada_dias(0) (--parametros temporal). Devuelve el JSON.
f2e2e_plan_repasos(ArgsExtra, Dict) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ParamPath, ParamStream),
        (   f2e2e_escribir_parametros_repasos(ParamStream),
            flush_output(ParamStream),
            close(ParamStream),
            setup_call_cleanup(
                tmp_file(f2e2e, SalidaPath),
                (   append(ArgsExtra, ['--catalogo','tests/fixtures/catalogo_plan.json',
                                     '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                     '--historial','tests/fixtures/historial_fallos.csv',
                                     '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                                     '--nivel','1200',
                                     '--hoy','2026-11-23',
                                     '--dias','14',
                                     '--parametros',ParamPath,
                                     '--salida',SalidaPath], FullArgs),
                    once(cmd_plan(FullArgs)),
                    open(SalidaPath, read, In, [encoding(utf8)]),
                    json_read_dict(In, Dict),
                    close(In)
                ),
                (   exists_file(SalidaPath) -> delete_file(SalidaPath)
                ;   true
                )
            )
        ),
        (   catch(close(ParamStream), _, true),
            delete_file(ParamPath)
        )).

f2e2e_escribir_parametros_repasos(Stream) :-
    read_file_to_string('config/parametros.pl', Texto, [encoding(utf8)]),
    split_string(Texto, "\n", "", Lineas),
    maplist(f2e2e_ajustar_repasos, Lineas, LineasAjustadas),
    atomic_list_concat(LineasAjustadas, "\n", TextoNuevo),
    format(Stream, '~s~n', [TextoNuevo]).

f2e2e_ajustar_repasos(Linea, NuevaLinea) :-
    (   sub_string(Linea, _, _, _, "simulacro_cada_dias(") ->
        NuevaLinea = 'simulacro_cada_dias(0).'
    ;   sub_string(Linea, _, _, _, "verificacion_cada_dias(") ->
        NuevaLinea = 'verificacion_cada_dias(0).'
    ;   NuevaLinea = Linea
    ).

% f2e2e_plan_default(+ArgsExtra, -DictJSON)
%   cmd_plan directo con parametros por defecto (config/parametros.pl).
%   ArgsExtra son opciones adicionales (p. ej. ['--historial', Ruta]) que se
%   anteponen a --salida.
f2e2e_plan_default(ArgsExtra, Dict) :-
    setup_call_cleanup(
        tmp_file(f2e2e, SalidaPath),
        (   append(['--catalogo','tests/fixtures/catalogo_plan.json',
                    '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                    '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                    '--nivel','1200',
                    '--hoy','2026-11-23',
                    '--dias','14'|ArgsExtra],
                   ['--salida', SalidaPath], FullArgs),
            once(cmd_plan(FullArgs)),
            open(SalidaPath, read, In, [encoding(utf8)]),
            json_read_dict(In, Dict),
            close(In)
        ),
        (   exists_file(SalidaPath) -> delete_file(SalidaPath)
        ;   true
        )).

% f2e2e_plan_a_fichero(+SalidaPath)
%   cmd_plan directo con fixtures de repasos (historial_fallos.csv,
%   parametros por defecto) escribiendo en SalidaPath. Para reproducibilidad.
f2e2e_plan_a_fichero(SalidaPath) :-
    once(cmd_plan(['--catalogo','tests/fixtures/catalogo_plan.json',
                   '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                   '--historial','tests/fixtures/historial_fallos.csv',
                   '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                   '--nivel','1200',
                   '--hoy','2026-11-23',
                   '--dias','14',
                   '--salida',SalidaPath])).

% ---------------------------------------------------------------------------
% Helpers locales para leer el JSON de salida (sin cambios).
% ---------------------------------------------------------------------------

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

f2e2e_dia_lleva_repaso(DiaJson, Id) :-
    f2e2e_items_del_dia(DiaJson, Items),
    member(Item, Items),
    get_dict(tipo, Item, "repaso"),
    get_dict(problema, Item, IdStr),
    atom_string(Id, IdStr).

f2e2e_ningun_dia_lleva_problema(Dias, Id) :-
    \+ (   member(Dia, Dias),
           f2e2e_items_del_dia(Dia, Items),
           member(Item, Items),
           get_dict(problema, Item, IdStr),
           atom_string(Id, IdStr)
        ).

f2e2e_minutos_repasos_dia(DiaJson, Total) :-
    f2e2e_items_del_dia(DiaJson, Items),
    include(es_repaso, Items, RepItems),
    maplist(get_dict(minutos), RepItems, Minutos),
    sumlist(Minutos, Total).
es_repaso(Item) :- get_dict(tipo, Item, "repaso").

f2e2e_fecha_fallo('2001A', '2026-11-20').
f2e2e_fecha_fallo('2009A', '2026-11-21').
f2e2e_fecha_fallo('2002A', '2026-11-21').
f2e2e_fecha_fallo('2010A', '2026-11-20').
f2e2e_fecha_fallo('2004B', '2026-11-21').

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

f2e2e_hay_algun_repaso([Dia|Rest]) :-
    (   f2e2e_items_del_dia(Dia, Items),
        member(Item, Items),
        get_dict(tipo, Item, "repaso") -> true
    ;   f2e2e_hay_algun_repaso(Rest) ).

f2e2e_repaso_tipo_motivo_ok(Dia) :-
    f2e2e_items_del_dia(Dia, Items),
    maplist(f2e2e_item_tipo_motivo_ok, Items).

f2e2e_item_tipo_motivo_ok(Item) :-
    get_dict(tipo, Item, Tipo),
    (   Tipo == "repaso" ->
        get_dict(motivo, Item, Motivo),
        sub_string(Motivo, 0, _, _, "repaso (fallado por ")
    ;   Tipo == "nuevo",
        get_dict(motivo, Item, Motivo),
        Motivo \== ""
    ).

% ---------------------------------------------------------------------------
% AC1 · fallado_entra_y_se_asigna (F2-01 AC1.1 / F2-03 AC3.1)
% ---------------------------------------------------------------------------
test(fallado_entra_y_se_asigna) :-
    f2e2e_plan_repasos([], Dict),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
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
test(repaso_no_supera_cupo) :-
    f2e2e_plan_repasos([], Dict),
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
test(repaso_nunca_el_dia_del_fallo) :-
    f2e2e_plan_repasos([], Dict),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    maplist(f2e2e_dia_respeta_fechas_de_fallo, Dias).

f2e2e_dia_respeta_fechas_de_fallo(Dia) :-
    f2e2e_fecha_del_dia(Dia, FechaDia),
    f2e2e_items_del_dia(Dia, Items),
    maplist(f2e2e_item_respeta_fecha(FechaDia), Items).

f2e2e_item_respeta_fecha(FechaDia, Item) :-
    (   get_dict(tipo, Item, "repaso") ->
        get_dict(problema, Item, IdStr),
        atom_string(Id, IdStr),
        f2e2e_fecha_fallo(Id, FechaFallo),
        atom_string(FechaDiaAtom, FechaDia),
        FechaDiaAtom @> FechaFallo
    ;   true ).

% ---------------------------------------------------------------------------
% AC1 · repaso_nunca_el_dia_del_fallo con el fallo DENTRO del horizonte
% ---------------------------------------------------------------------------
test(repaso_nunca_el_dia_del_fallo_dentro_del_horizonte) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, HistPath, HistStream),
        (   format(HistStream, 'problema,fecha,minutos,ayuda,resuelto~n', []),
            format(HistStream, '2003A,2026-11-24,25,no,no~n', []),
            flush_output(HistStream),
            close(HistStream),
            f2e2e_plan_default(['--historial', HistPath], Dict),
            f2e2e_dias_del_json(Dict, Dias),
            length(Dias, 14),
            nth1(1, Dias, Dia1),
            nth1(2, Dias, Dia2),
            f2e2e_fecha_dia_atomo(Dia1, Fecha1),
            Fecha1 == '2026-11-23',
            f2e2e_fecha_dia_atomo(Dia2, Fecha2),
            Fecha2 == '2026-11-24',
            f2e2e_dia_lleva_repaso_dia_alguno(Dias, '2003A'),
            f2e2e_ningun_item_es(Dia1, '2003A'),
            f2e2e_ningun_item_es(Dia2, '2003A'),
            findall(FechaDiaAtom,
                    (   member(Dia, Dias),
                        f2e2e_fecha_dia_atomo(Dia, FechaDiaAtom),
                        f2e2e_dia_lleva_repaso(Dia, '2003A')
                    ),
                    FechasRepaso),
            FechasRepaso \== [],
            forall(member(F, FechasRepaso), F @> '2026-11-24')
        ),
        (   catch(close(HistStream), _, true),
            (   exists_file(HistPath) -> delete_file(HistPath)
            ;   true
            )
        )).

f2e2e_fecha_dia_atomo(DiaJson, FechaAtom) :-
    f2e2e_fecha_del_dia(DiaJson, FechaStr),
    atom_string(FechaAtom, FechaStr).

f2e2e_ningun_item_es(DiaJson, Id) :-
    f2e2e_problemas_del_dia(DiaJson, Problemas),
    atom_string(Id, IdStr),
    \+ memberchk(IdStr, Problemas).

% ---------------------------------------------------------------------------
% AC1 · repaso_superado_deja_de_salir (F2-01 AC1.2 / Puente A F2-03 AC1.4)
% ---------------------------------------------------------------------------
test(repaso_superado_deja_de_salir) :-
    f2e2e_plan_repasos([], Dict),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_ningun_dia_lleva_problema(Dias, '2002A').

% ---------------------------------------------------------------------------
% Nueva variedad de motivos (pulido de calidad F2)
% ---------------------------------------------------------------------------
test(repaso_tiempo_puro) :-
    f2e2e_plan_repasos([], Dict),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_motivo_de_repaso(Dias, '2010A', Motivo),
    Motivo = 'repaso (fallado por tiempo)'.

test(repaso_ayuda_puro) :-
    f2e2e_plan_repasos([], Dict),
    f2e2e_dias_del_json(Dict, Dias),
    length(Dias, 14),
    f2e2e_motivo_de_repaso(Dias, '2004B', Motivo),
    Motivo = 'repaso (fallado por ayuda)'.

% ---------------------------------------------------------------------------
% AC2 · camino_feliz_con_repasos  (prueba de humo: CLI real por subproceso)
% ---------------------------------------------------------------------------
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
    f2e2e_hay_algun_repaso(Dias),
    maplist(f2e2e_repaso_tipo_motivo_ok, Dias),
    maplist(f2e2e_repasos_dentro_de_cupo, Dias),
    maplist(f2e2e_dia_respeta_fechas_de_fallo, Dias).

% ---------------------------------------------------------------------------
% AC3 · reproducibilidad_dos_ejecuciones (byte a byte, RNF-5)
% ---------------------------------------------------------------------------
test(reproducibilidad_dos_ejecuciones) :-
    setup_call_cleanup(
        tmp_file(f2e2e, Salida1),
        setup_call_cleanup(
            tmp_file(f2e2e, Salida2),
            (   f2e2e_plan_a_fichero(Salida1),
                f2e2e_plan_a_fichero(Salida2),
                f2e2e_leer_bytes(Salida1, Bytes1),
                f2e2e_leer_bytes(Salida2, Bytes2),
                Bytes1 == Bytes2,
                Bytes1 \== ""
            ),
            delete_file(Salida2)),
        delete_file(Salida1)).

% ---------------------------------------------------------------------------
% AC4 · suite_sin_regresiones
% ---------------------------------------------------------------------------
test(suite_sin_regresiones) :-
    f2e2e_plan_default(['--historial', 'tests/fixtures/historial_plan.csv'], Dict),
    f2e2e_dias_del_json(Dict, Dias),
    assertion(length(Dias, 14)),
    % Fechas consecutivas desde hoy (2026-11-23 .. 2026-12-06).
    % json_read_dict devuelve las fechas como cadenas, no como átomos.
    FechasEsperadas = ["2026-11-23","2026-11-24","2026-11-25","2026-11-26","2026-11-27","2026-11-28","2026-11-29","2026-11-30","2026-12-01","2026-12-02","2026-12-03","2026-12-04","2026-12-05","2026-12-06"],
    maplist(f2e2e_fecha_del_dia, Dias, FechasReales),
    assertion(FechasReales == FechasEsperadas),
    % Cada ítem tiene tipo y estado válidos (constraint dura del contrato).
    maplist(f2e2e_items_tipo_estado_validos, Dias),
    % La carga nunca excede la disponibilidad (constraint dura).
    maplist(f2e2e_carga_ok, Dias),
    % Ningún problema se repite entre días.
    f2e2e_sin_problemas_repetidos(Dias).

f2e2e_items_tipo_estado_validos(Dia) :-
    f2e2e_items_del_dia(Dia, Items),
    maplist(f2e2e_item_tipo_estado_valido, Items).

f2e2e_item_tipo_estado_valido(Item) :-
    get_dict(tipo, Item, Tipo),
    memberchk(Tipo, ["nuevo","repaso","simulacro","verificacion"]),
    get_dict(estado, Item, Estado),
    memberchk(Estado, ["hecho","pendiente"]).

:- end_tests(f2_e2e).
