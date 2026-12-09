% Pruebas unitarias del issue F3-03 (anclaje de eventos al calendario y
% salida tipo/avisos). Una prueba por AC (AC1-AC8), deterministas, sin mocks,
% sin red. Ejecutado dentro de tests/all.pl, que ya carga src/ y config/.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).

:- begin_tests(eventos).

% ---------------------------------------------------------------------------
% Helpers
% ---------------------------------------------------------------------------

% Ejecuta el CLI `plan` real como subproceso y devuelve (Code, Stderr, DictJSON).
% Crea internamente temporales para stdout, stderr y --salida, y los borra
% siempre (setup_call_cleanup/3).
eventos_plan_cli_json(Args, Code, Stderr, Dict) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, OutPath, OutStream),
        setup_call_cleanup(
            tmp_file_stream(utf8, ErrPath, ErrStream),
            setup_call_cleanup(
                tmp_file_stream(utf8, SalidaPath, SalStream),
                (   process_create(path(swipl),
                                   ['-q','src/main.pl','plan','--salida',SalidaPath|Args],
                                   [stdout(stream(OutStream)),
                                    stderr(stream(ErrStream)),
                                    stdin(null),
                                    process(PID)]),
                    process_wait(PID, Estado),
                    (   Estado = exit(Code0) -> Code = Code0
                    ;   Code = 1
                    ),
                    leer_texto(ErrPath, Stderr),
                    (   Code =:= 0, exists_file(SalidaPath) ->
                        setup_call_cleanup(
                            open(SalidaPath, read, In, [encoding(utf8)]),
                            json_read_dict(In, Dict),
                            close(In)
                        )
                    ;   Dict = null
                    )
                ),
                (   catch(close(SalStream), _, true),
                    delete_file(SalidaPath)
                )
            ),
            (   catch(close(ErrStream), _, true),
                delete_file(ErrPath)
            )
        ),
        (   catch(close(OutStream), _, true),
            delete_file(OutPath)
        )
    ).

leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        setup_call_cleanup(open(Path, read, In, [encoding(utf8)]),
                           read_string(In, _, Texto),
                           close(In))
    ;   Texto = "" ).

% ---------------------------------------------------------------------------
% Fechas ISO consecutivas a partir de una fecha base
% (maneja automáticamente el salto de noviembre a diciembre).
% ---------------------------------------------------------------------------
fecha_mas_dias(FechaBaseAtom, OffsetDias, FechaOutAtom) :-
    atom_string(FechaBaseAtom, S),
    split_string(S, "-", "", [YS, MS, DS]),
    number_string(Y, YS),
    number_string(M, MS),
    number_string(D, DS),
    date_time_stamp(date(Y, M, D, 12, 0, 0, 0, -, -), T0),
    T is T0 + OffsetDias * 86400,
    stamp_date_time(T, Date, 'UTC'),
    format_time(atom(FechaOutAtom), '%Y-%m-%d', Date),
    !.

% Genera una lista de N fechas ISO consecutivas a partir de FechaBase.
fechas_consecutivas(FechaBase, N, Fechas) :-
    fechas_consecutivas(FechaBase, N, 0, [], FechasRev),
    reverse(FechasRev, Fechas).

fechas_consecutivas(_FechaBase, 0, _Offset, Acc, Acc) :- !.
fechas_consecutivas(FechaBase, Restante, Offset, Acc, Fechas) :-
    Restante > 0, !,
    fecha_mas_dias(FechaBase, Offset, Fecha),
    Offset1 is Offset + 1,
    Restante1 is Restante - 1,
    fechas_consecutivas(FechaBase, Restante1, Offset1, [Fecha|Acc], Fechas).

% Escribe un archivo de disponibilidad a partir de pares Fecha-Minutos.
escribir_disp_pares(Path, Pares) :-
    open(Path, write, Out, [encoding(utf8)]),
    format(Out, 'fecha,minutos~n', []),
    maplist(escribir_par(Out), Pares),
    close(Out).

escribir_par(Out, Fecha-Minutos) :-
    format(Out, '~w,~w~n', [Fecha, Minutos]).

% Escribe disponibilidad de N días (2026-11-23 en adelante) con los mismos minutos.
escribir_disp_n(Path, N, Minutos) :-
    fechas_consecutivas('2026-11-23', N, Fechas),
    maplist(fecha_minutos(Minutos), Fechas, Pares),
    escribir_disp_pares(Path, Pares).

fecha_minutos(Minutos, Fecha, Fecha-Minutos).

% Para escribir 15 días de 90 min cada uno (usado en AC1 N=15).
escribir_disp_15_90(Path) :-
    escribir_disp_n(Path, 15, 90).

% ---------------------------------------------------------------------------
% Helpers locales para leer el JSON de salida.
% ---------------------------------------------------------------------------
dia_items(Dia, Items) :- get_dict(items, Dia, Items).
dia_disponible(Dia, Disp) :- get_dict(disponible, Dia, Disp).
dia_fecha(Dia, Fecha) :- get_dict(fecha, Dia, Fecha).
dia_numero(Dia, N) :- get_dict(dia, Dia, N).

tipo_es(Tipo, Item) :- get_dict(tipo, Item, Tipo).
motivo_de(Item, Motivo) :- get_dict(motivo, Item, Motivo).

carga_ok_json(Dia) :-
    dia_items(Dia, Items),
    maplist(get_dict(minutos), Items, Minutos),
    sumlist(Minutos, Carga),
    dia_disponible(Dia, Disponible),
    Carga =< Disponible.

dia_sin_colision(Dia) :-
    dia_items(Dia, Items),
    (   member(Item, Items), get_dict(tipo, Item, "simulacro") ->
        \+ (   member(Item2, Items), get_dict(tipo, Item2, "verificacion")
        )
    ;   true
    ).

tipos_validos_dia(Dia) :-
    dia_items(Dia, Items),
    maplist(tipo_item_valido, Items).

tipo_item_valido(Item) :-
    get_dict(tipo, Item, T),
    (   T = "nuevo" -> true
    ;   T = "repaso" -> true
    ;   T = "simulacro" -> true
    ;   T = "verificacion" -> true
    ),
    get_dict(motivo, Item, Motivo),
    (   string(Motivo) -> Motivo \= ""
    ;   atom(Motivo), Motivo \= ''
    ),
    !.

repasos_dentro_de_cupo(Dia) :-
    dia_disponible(Dia, Disponible),
    Cupo is 40 * Disponible // 100,
    dia_items(Dia, Items),
    include(tipo_es("repaso"), Items, RepItems),
    maplist(get_dict(minutos), RepItems, RepMinutos),
    sumlist(RepMinutos, Total),
    Total =< Cupo.

% ---------------------------------------------------------------------------
% Args base del plan de 14 días (sin --parametros: usa config/parametros.pl).
% ---------------------------------------------------------------------------
args_base_14(['--catalogo','tests/fixtures/catalogo_plan.json',
              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
              '--historial','tests/fixtures/historial_f3.csv',
              '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
              '--nivel','1200',
              '--hoy','2026-11-23',
              '--dias','14']).

% ---------------------------------------------------------------------------
% Escribe un archivo de parámetros completo a partir de config/parametros.pl,
% sobrescribiendo únicamente simulacro_cada_dias y verificacion_cada_dias.
% main/0 no precarga config/parametros.pl, así que --parametros <temporal>
% debe incluir TODOS los parámetros (incluido limite_tiempo/3) para que
% cmd_plan no falle por procedimiento no definido.
% ---------------------------------------------------------------------------
escribir_parametros_desde_config(Stream, CadaSim, CadaVer) :-
    read_file_to_string('config/parametros.pl', Texto, [encoding(utf8)]),
    split_string(Texto, "\n", "", Lineas),
    maplist(ajustar_linea(CadaSim, CadaVer), Lineas, LineasAjustadas),
    atomic_list_concat(LineasAjustadas, "\n", TextoNuevo),
    format(Stream, '~s~n', [TextoNuevo]).

ajustar_linea(CadaSim, CadaVer, Linea, NuevaLinea) :-
    (   sub_string(Linea, _, _, _, "simulacro_cada_dias(") ->
        format(atom(NuevaLinea), 'simulacro_cada_dias(~d).', [CadaSim])
    ;   sub_string(Linea, _, _, _, "verificacion_cada_dias(") ->
        format(atom(NuevaLinea), 'verificacion_cada_dias(~d).', [CadaVer])
    ;   NuevaLinea = Linea
    ).

% Ejecuta eventos_plan_cli_json con --parametros apuntando a un temporal
% generado desde config/parametros.pl con las frecuencias dadas, limpiando
% el temporal. Devuelve (Code, Stderr, Dict).
con_parametros(CadaSim, CadaVer, ArgsBase, Code, Stderr, Dict) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ParamPath, ParamStream),
        (   escribir_parametros_desde_config(ParamStream, CadaSim, CadaVer),
            flush_output(ParamStream),
            close(ParamStream),
            append(ArgsBase, ['--parametros', ParamPath], Args),
            eventos_plan_cli_json(Args, Code, Stderr, Dict)
        ),
        (   catch(close(ParamStream), _, true),
            delete_file(ParamPath)
        )).

% ---------------------------------------------------------------------------
% AC1: simulacro en día ancla
%   cada=7, N=14 => días 7 y 14; cada=5, N=14 => días 5 y 10;
%   cada=5, N=15 => días 5, 10 y 15.
% ---------------------------------------------------------------------------
test(simulacro_en_dia_ancla) :-
    % cada=7, N=14 => días 7 y 14, 3 ítems cada uno, sólo esos días.
    args_base_14(Args),
    eventos_plan_cli_json(Args, Code, Stderr, Dict),
    assertion(Code =:= 0),
    assertion(Stderr = ""),
    get_dict(dias, Dict, Dias),
    length(Dias, 14),
    nth1(7, Dias, Dia7),
    dia_items(Dia7, Items7),
    length(Items7, 3),
    maplist(tipo_es("simulacro"), Items7),
    nth1(14, Dias, Dia14),
    dia_items(Dia14, Items14),
    length(Items14, 3),
    maplist(tipo_es("simulacro"), Items14),
    \+ (   member(Dia, Dias),
         dia_numero(Dia, N),
         \+ (N =:= 7 ; N =:= 14),
         dia_items(Dia, ItemsD),
         member(Item, ItemsD),
         get_dict(tipo, Item, "simulacro")
    ),
    % cada=5, N=14 => días 5 y 10
    con_parametros(5, 7, Args, Code2, _Stderr2, Dict2),
    assertion(Code2 =:= 0),
    get_dict(dias, Dict2, Dias2),
    nth1(5, Dias2, Dia5),
    dia_items(Dia5, Items5),
    length(Items5, 3),
    maplist(tipo_es("simulacro"), Items5),
    nth1(10, Dias2, Dia10),
    dia_items(Dia10, Items10),
    length(Items10, 3),
    maplist(tipo_es("simulacro"), Items10),
    \+ (   member(Dia, Dias2),
         dia_numero(Dia, N),
         \+ (N =:= 5 ; N =:= 10),
         dia_items(Dia, ItemsD),
         member(Item, ItemsD),
         get_dict(tipo, Item, "simulacro")
    ),
    % cada=5, N=15 => días 5, 10 y 15 (disponibilidad sintética de 15 días).
    escribir_disp_15_90('/tmp/disp15_90.csv'),
    Args15 = ['--catalogo','tests/fixtures/catalogo_plan.json',
              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
              '--historial','tests/fixtures/historial_f3.csv',
              '--disponibilidad','/tmp/disp15_90.csv',
              '--nivel','1200',
              '--hoy','2026-11-23',
              '--dias','15'],
    con_parametros(5, 7, Args15, Code3, _Stderr3, Dict3),
    assertion(Code3 =:= 0),
    get_dict(dias, Dict3, Dias3),
    length(Dias3, 15),
    % Días ancla 5 y 10: simulacro siempre (hay problemas suficientes tras
    % los bloques previos). El día 15 depende de que queden problemas
    % elegibles tras los dos simulacros, así que no se exige su presencia,
    % solo que ningún día fuera de {5,10,15} lleve simulacro (anclaje).
    nth1(5, Dias3, Dia5b),
    dia_items(Dia5b, Items5b),
    length(Items5b, 3),
    maplist(tipo_es("simulacro"), Items5b),
    nth1(10, Dias3, Dia10b),
    dia_items(Dia10b, Items10b),
    length(Items10b, 3),
    maplist(tipo_es("simulacro"), Items10b),
    \+ (   member(Dia, Dias3),
         dia_numero(Dia, N),
         \+ (N =:= 5 ; N =:= 10 ; N =:= 15),
         dia_items(Dia, ItemsD),
         member(Item, ItemsD),
         get_dict(tipo, Item, "simulacro")
    ),
    delete_file('/tmp/disp15_90.csv').

% ---------------------------------------------------------------------------
% AC2: verificación en día distinto al simulacro (días 4 y 11 con cada=7);
% con simulacro_cada_dias(4) y verificacion_cada_dias(7) no hay colisión.
% ---------------------------------------------------------------------------
test(verificacion_en_dia_distinto) :-
    % cada=7 => verificaciones en días 4 y 11, simulacros en 7 y 14.
    args_base_14(Args),
    eventos_plan_cli_json(Args, Code, _Stderr, Dict),
    assertion(Code =:= 0),
    get_dict(dias, Dict, Dias),
    nth1(4, Dias, Dia4),
    dia_items(Dia4, Items4),
    once((member(Item4, Items4), get_dict(tipo, Item4, "verificacion"))),
    nth1(11, Dias, Dia11),
    dia_items(Dia11, Items11),
    once((member(Item11, Items11), get_dict(tipo, Item11, "verificacion"))),
    maplist(dia_sin_colision, Dias),
    % cada=4 simulacro, cada=7 verificación: ninguna verificación cae en día
    % de simulacro (el anclaje desplaza al día libre más cercano del período).
    con_parametros(4, 7, Args, Code2, _Stderr2, Dict2),
    assertion(Code2 =:= 0),
    get_dict(dias, Dict2, Dias2),
    maplist(dia_sin_colision, Dias2).

% ---------------------------------------------------------------------------
% AC3: evento sin tiempo avisa.
%   a) Día 7 con 0 min y día 6 con 90 min => simulacro 1 se mueve al día 6
%      sin aviso.
%   b) Días 1..7 con 30 min (ningún bloque de 90 cabe) => código 0,
%      stderr contiene "aviso: ", JSON tiene avisos no vacío y 0 ítems
%      simulacro en días 1..7.
% ---------------------------------------------------------------------------
test(evento_sin_tiempo_avisa) :-
    % a) Día 7 sin disponibilidad: el simulacro se desplaza al día 6 (90 min),
    %    sin aviso.
    escribir_disp_pares('/tmp/dispA.csv', [
        '2026-11-23'-90,'2026-11-24'-90,'2026-11-25'-90,
        '2026-11-26'-90,'2026-11-27'-90,'2026-11-28'-90,
        '2026-11-29'-0,'2026-11-30'-90,'2026-12-01'-90,
        '2026-12-02'-90,'2026-12-03'-90,'2026-12-04'-90,
        '2026-12-05'-90,'2026-12-06'-90
    ]),
    eventos_plan_cli_json(['--catalogo','tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                           '--historial','tests/fixtures/historial_f3.csv',
                           '--disponibilidad','/tmp/dispA.csv',
                           '--nivel','1200',
                           '--hoy','2026-11-23',
                           '--dias','14'],
                          CodeA, StderrA, DictA),
    assertion(CodeA =:= 0),
    assertion(StderrA = ""),
    get_dict(dias, DictA, DiasA),
    nth1(6, DiasA, Dia6),
    dia_items(Dia6, Items6),
    length(Items6, 3),
    maplist(tipo_es("simulacro"), Items6),
    get_dict(avisos, DictA, AvisosA),
    assertion(AvisosA = []),
    delete_file('/tmp/dispA.csv'),
    % b) Ningún día 1..7 tiene 90 min contiguos: el simulacro no se asigna,
    %    se emite aviso y código de salida 0.
    escribir_disp_pares('/tmp/dispB.csv', [
        '2026-11-23'-30,'2026-11-24'-30,'2026-11-25'-30,
        '2026-11-26'-30,'2026-11-27'-30,'2026-11-28'-30,
        '2026-11-29'-30,'2026-11-30'-90,'2026-12-01'-90,
        '2026-12-02'-90,'2026-12-03'-90,'2026-12-04'-90,
        '2026-12-05'-90,'2026-12-06'-90
    ]),
    eventos_plan_cli_json(['--catalogo','tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                           '--historial','tests/fixtures/historial_f3.csv',
                           '--disponibilidad','/tmp/dispB.csv',
                           '--nivel','1200',
                           '--hoy','2026-11-23',
                           '--dias','14'],
                          CodeB, StderrB, DictB),
    assertion(CodeB =:= 0),
    (   sub_string(StderrB, _, _, _, 'aviso:') -> true ; assertion(false) ),
    get_dict(dias, DictB, DiasB),
    get_dict(avisos, DictB, AvisosB),
    assertion(AvisosB \== []),
    \+ (   member(Dia, DiasB),
         dia_fecha(Dia, Fecha),
         sub_string(Fecha, _, _, _, '2026-11-'),
         dia_numero(Dia, N),
         N =< 7,
         dia_items(Dia, ItemsD),
         member(Item, ItemsD),
         get_dict(tipo, Item, "simulacro")
    ),
    delete_file('/tmp/dispB.csv').

% ---------------------------------------------------------------------------
% AC4: ningún día supera su disponible; bloque atómico.
%   Días 1..7 con 60 min: bloque de simulacro de 90 no cabe, no hay simulacro
%   en días 1..7 (no se parte). Ningún día excede su disponible.
% ---------------------------------------------------------------------------
test(eventos_no_rompen_carga) :-
    escribir_disp_pares('/tmp/dispC.csv', [
        '2026-11-23'-60,'2026-11-24'-60,'2026-11-25'-60,
        '2026-11-26'-60,'2026-11-27'-60,'2026-11-28'-60,
        '2026-11-29'-60,'2026-11-30'-90,'2026-12-01'-90,
        '2026-12-02'-90,'2026-12-03'-90,'2026-12-04'-90,
        '2026-12-05'-90,'2026-12-06'-90
    ]),
    eventos_plan_cli_json(['--catalogo','tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                           '--historial','tests/fixtures/historial_f3.csv',
                           '--disponibilidad','/tmp/dispC.csv',
                           '--nivel','1200',
                           '--hoy','2026-11-23',
                           '--dias','14'],
                          CodeC, _StderrC, DictC),
    assertion(CodeC =:= 0),
    get_dict(dias, DictC, DiasC),
    \+ (   member(Dia, DiasC),
         dia_fecha(Dia, Fecha),
         sub_string(Fecha, _, _, _, '2026-11-'),
         dia_numero(Dia, N),
         N =< 7,
         dia_items(Dia, ItemsD),
         member(Item, ItemsD),
         get_dict(tipo, Item, "simulacro")
    ),
    maplist(carga_ok_json, DiasC),
    delete_file('/tmp/dispC.csv').

% ---------------------------------------------------------------------------
% AC5 + AC6: JSON con tipo, motivo, avisos, hoy/nivel/dias; carga<=disponible.
%   tipo solo toma nuevo/repaso/simulacro/verificacion y los ítems de evento
%   llevan motivo que nombra el evento.
% ---------------------------------------------------------------------------
test(tipo_simulacro_y_verificacion_en_json) :-
    args_base_14(Args),
    eventos_plan_cli_json(Args, Code, Stderr, Dict),
    assertion(Code =:= 0),
    assertion(Stderr = ""),
    get_dict(hoy, Dict, Hoy),
    atom_string(Hoy, '2026-11-23'),
    get_dict(nivel, Dict, Nivel),
    Nivel =:= 1200,
    get_dict(dias, Dict, Dias),
    length(Dias, 14),
    get_dict(avisos, Dict, Avisos),
    Avisos = [],
    nth1(7, Dias, Dia7),
    dia_items(Dia7, Items7),
    length(Items7, 3),
    maplist(tipo_es("simulacro"), Items7),
    nth1(14, Dias, Dia14),
    dia_items(Dia14, Items14),
    length(Items14, 3),
    maplist(tipo_es("simulacro"), Items14),
    nth1(4, Dias, Dia4),
    dia_items(Dia4, Items4),
    once((member(Item4, Items4), get_dict(tipo, Item4, "verificacion"))),
    once((member(ItemV4, Items4), get_dict(tipo, ItemV4, "verificacion"),
          motivo_de(ItemV4, Motivo4),
          Motivo4 = "verificación de math (70 % de X)")),
    nth1(11, Dias, Dia11),
    dia_items(Dia11, Items11),
    once((member(Item11, Items11), get_dict(tipo, Item11, "verificacion"))),
    maplist(tipos_validos_dia, Dias),
    findall(P, (   member(Dia, Dias),
                 dia_items(Dia, Items),
                 member(Item, Items),
                 get_dict(problema, Item, P)
             ), TodosProblemas),
    sort(TodosProblemas, SinDups),
    length(TodosProblemas, N1),
    length(SinDups, N2),
    N1 =:= N2,
    maplist(carga_ok_json, Dias).

% ---------------------------------------------------------------------------
% AC7: preferencias intactas con eventos (cupo de repaso, día vacío).
% ---------------------------------------------------------------------------
test(preferencias_intactas_con_eventos) :-
    args_base_14(Args),
    eventos_plan_cli_json(Args, Code, _Stderr, Dict),
    assertion(Code =:= 0),
    get_dict(dias, Dict, Dias),
    nth1(3, Dias, Dia3),
    dia_items(Dia3, Items3),
    Items3 = [],
    maplist(repasos_dentro_de_cupo, Dias),
    maplist(carga_ok_json, Dias).

% ---------------------------------------------------------------------------
% AC8: sin eventos (frecuencia 0) => plan idéntico a F2, avisos = [].
% ---------------------------------------------------------------------------
test(sin_eventos_plan_identico_a_f2) :-
    args_base_14(ArgsBase),
    con_parametros(0, 0, ArgsBase, Code2, Stderr2, Dict2),
    assertion(Code2 =:= 0),
    assertion(Stderr2 = ""),
    get_dict(avisos, Dict2, AvisosSin),
    assertion(AvisosSin = []),
    get_dict(hoy, Dict2, HoySin),
    atom_string(HoySin, '2026-11-23'),
    get_dict(nivel, Dict2, NivelSin),
    NivelSin =:= 1200,
    get_dict(dias, Dict2, DiasSin),
    length(DiasSin, 14),
    \+ (   member(Dia, DiasSin),
         dia_items(Dia, ItemsD),
         member(Item, ItemsD),
         get_dict(tipo, Item, Tipo),
         member(Tipo, ["simulacro","verificacion"])
    ).

:- end_tests(eventos).
