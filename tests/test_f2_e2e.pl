% Pruebas de punta a punta del issue F2-04 (repaso): una prueba por AC de
% F2-01/02/03 sobre el comando real, camino feliz con repasos, reproducibilidad
% y suite sin regresiones.
%
% Cada prueba ejecuta `swipl -q src/main.pl plan <Args>` como proceso real con
% process_create (sin shell/1), comprueba codigo 0 y stderr vacio, lee el JSON
% de --salida con json_read_dict/2 y afirma sobre dias, items, tipo, motivo y
% minutos por dia. Temporales SIEMPRE con tmp_file_stream/3 (ruta unica) y
% borrado explicito en el cleanup de setup_call_cleanup/3: tmp_file/2 dejaba
% los ficheros en /tmp si un assertion fallaba antes del borrado manual.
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
%   Los dos temporales se crean con tmp_file_stream/3 (ruta unica garantizada)
%   y se borran en el cleanup de setup_call_cleanup/3, de modo que ni un
%   assertion fallido deje ficheros en /tmp. El texto se lee DENTRO del goal,
%   antes de que el cleanup borre los ficheros (tmp_file_stream/3 no borra al
%   cerrar el flujo). stdin(null) para que el hijo nunca herede la entrada.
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

% codigo numerico real del proceso.
f2e2e_codigo_de_estado(exit(Code), Code) :- !.
f2e2e_codigo_de_estado(_, 1).

f2e2e_cerrar(Stream) :- catch(close(Stream), _, true).

% Cierra el flujo y borra el temporal pase lo que pase en el goal: es el
% cleanup que antes se hacia a mano al final (y se saltaba si algo fallaba).
f2e2e_limpiar_temporal(Stream, Path) :-
    f2e2e_cerrar(Stream),
    (   exists_file(Path) -> delete_file(Path)
    ;   true
    ).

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
f2e2e_ningun_dia_lleva_problema(Dias, Id) :-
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
% Un problema es repaso a lo sumo una vez, así que once/1 deja la consulta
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

% El valor de tipo que devuelve el JSON es la CADENA "repaso" (json_read_dict/2
% no produce átomos): comparar con el átomo `repaso` hacía que la condición
% fuera falsa SIEMPRE y la prueba pasara sin comprobar nada (falso positivo).
% Con la flecha justo tras esa comparación, un ítem "repaso" queda OBLIGADO a
% tener ficha en f2e2e_fecha_fallo/2 y a caer en un día posterior a su fallo:
% ya no puede escapar por `; true`.
% La fecha del día también llega como cadena y @>/2 ordena por tipo (todo
% átomo es menor que toda cadena), así que comparar la cadena con el átomo del
% fallo daría FALSO siempre: se convierte antes de comparar.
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
% Complemento de repaso_nunca_el_dia_del_fallo: los fixtures compartidos
% (historial_fallos.csv) solo contienen fallos del 20 y 21 de noviembre,
% ANTERIORES a --hoy (2026-11-23), así que la regla de fecha no se ejercita
% contra un fallo caído dentro del propio plan. Aquí se crea un historial
% temporal (tmp_file_stream/3, borrado siempre) con un fallo el 2026-11-24,
% que es el día 2 del horizonte y una fecha futura respecto de --hoy, y se
% comprueba sobre el JSON real que ese problema entra como "repaso", que NO
% aparece ni el día 1 (2026-11-23) ni el día 2 (2026-11-24, el día del fallo)
% y que aparece en un día con fecha estrictamente posterior al fallo.
test(repaso_nunca_el_dia_del_fallo_dentro_del_horizonte) :-
    setup_call_cleanup(tmp_file_stream(utf8, HistPath, HistStream),
        (   format(HistStream, 'problema,fecha,minutos,ayuda,resuelto~n', []),
            format(HistStream, '2003A,2026-11-24,25,no,no~n', []),
            flush_output(HistStream),
            f2e2e_plan_historial_temporal(HistPath, Code, Stderr, Dict),
            Code =:= 0,
            f2e2e_texto_vacio(Stderr),
            f2e2e_dias_del_json(Dict, Dias),
            length(Dias, 14),
            nth1(1, Dias, Dia1),
            nth1(2, Dias, Dia2),
            f2e2e_fecha_dia_atomo(Dia1, Fecha1),
            Fecha1 == '2026-11-23',
            f2e2e_fecha_dia_atomo(Dia2, Fecha2),
            Fecha2 == '2026-11-24',
            % Entra como repaso (no como nuevo).
            f2e2e_dia_lleva_repaso_dia_alguno(Dias, '2003A'),
            % Pero ni el día 1 ni el día del fallo lo llevan.
            f2e2e_ningun_item_es(Dia1, '2003A'),
            f2e2e_ningun_item_es(Dia2, '2003A'),
            % Y todos los días que lo llevan son posteriores al fallo.
            findall(FechaDiaAtom,
                    (   member(Dia, Dias),
                        f2e2e_fecha_dia_atomo(Dia, FechaDiaAtom),
                        f2e2e_dia_lleva_repaso(Dia, '2003A')
                    ),
                    FechasRepaso),
            FechasRepaso \== [],
            forall(member(F, FechasRepaso), F @> '2026-11-24')
        ),
        (   f2e2e_cerrar(HistStream),
            f2e2e_borrar_si_existe(HistPath)
        )).

% Ejecuta el CLI con el historial temporal de HistPath y devuelve codigo,
% stderr y el diccionario del plan. El JSON de --salida es tambien temporal y
% se borra siempre (borrado explicito en el cleanup).
f2e2e_plan_historial_temporal(HistPath, Code, Stderr, Dict) :-
    setup_call_cleanup(tmp_file_stream(utf8, SalidaPath, SalStream),
        (   f2e2e_ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                                 '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                                 '--historial', HistPath,
                                 '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                                 '--nivel', '1200',
                                 '--hoy', '2026-11-23',
                                 '--dias', '14',
                                 '--salida', SalidaPath],
                                Code, _Stdout, Stderr),
            (   Code =:= 0, exists_file(SalidaPath) ->
                f2e2e_leer_json_salida(SalidaPath, Dict)
            ;   Dict = null
            )
        ),
        (   f2e2e_cerrar(SalStream),
            f2e2e_borrar_si_existe(SalidaPath)
        )).

% Fecha del día como átomo: el JSON la entrega como cadena y @>/2 (igual que
% ==/2 contra un átomo) no compara contenido entre cadena y átomo.
f2e2e_fecha_dia_atomo(DiaJson, FechaAtom) :-
    f2e2e_fecha_del_dia(DiaJson, FechaStr),
    atom_string(FechaAtom, FechaStr).

% Ningún ítem de ese día (repaso o nuevo) es el problema Id.
f2e2e_ningun_item_es(DiaJson, Id) :-
    f2e2e_problemas_del_dia(DiaJson, Problemas),
    atom_string(Id, IdStr),
    \+ memberchk(IdStr, Problemas).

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
    f2e2e_ningun_dia_lleva_problema(Dias, '2002A').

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
    maplist(f2e2e_repaso_tipo_motivo_ok, Dias),
    % Los repasos tambien cumplen F2-02 y F2-03 en este plan: cupo diario y
    % fecha de fallo respetada (mismo patron que tests/test_f1_e2e.pl).
    maplist(f2e2e_repasos_dentro_de_cupo, Dias),
    maplist(f2e2e_dia_respeta_fechas_de_fallo, Dias).

% El plan de los fixtures compartidos (historial_fallos.csv). El temporal de
% --salida se crea con tmp_file_stream/3 y se borra en el cleanup, así que ni
% un assertion fallido deja ficheros en /tmp.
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

% Al menos un día del plan lleva un ítem tipo "repaso" (aridad /1: la cláusula
% base con aridad /2 no la llamaba nadie y quedaba como código muerto).
f2e2e_hay_algun_repaso([Dia|Rest]) :-
    (   f2e2e_items_del_dia(Dia, Items),
        member(Item, Items),
        get_dict(tipo, Item, "repaso") -> true
    ;   f2e2e_hay_algun_repaso(Rest) ).

f2e2e_repaso_tipo_motivo_ok(Dia) :-
    f2e2e_items_del_dia(Dia, Items),
    maplist(f2e2e_item_tipo_motivo_ok, Items).

% Antes esto era una tautología: la rama `; true` dejaba pasar cualquier ítem
% (tipo y motivo sin comprobar). Ahora un ítem "repaso" está OBLIGADO a llevar
% un motivo que nombra el fallo ("repaso (fallado por ...") y un ítem "nuevo"
% está OBLIGADO a llevar tipo "nuevo" y motivo no vacío.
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
% AC3 · reproducibilidad_dos_ejecuciones (byte a byte, RNF-5)
% ---------------------------------------------------------------------------
test(reproducibilidad_dos_ejecuciones) :-
    setup_call_cleanup(tmp_file_stream(utf8, Salida1, Sal1),
        setup_call_cleanup(tmp_file_stream(utf8, Salida2, Sal2),
            (   f2e2e_plan_completo_fichero(Salida1, Code1, Stderr1),
                Code1 =:= 0,
                f2e2e_texto_vacio(Stderr1),
                f2e2e_plan_completo_fichero(Salida2, Code2, Stderr2),
                Code2 =:= 0,
                f2e2e_texto_vacio(Stderr2),
                % Comparación byte a byte real (modo binario), no de strings.
                f2e2e_leer_bytes(Salida1, Bytes1),
                f2e2e_leer_bytes(Salida2, Bytes2),
                Bytes1 == Bytes2,
                Bytes1 \== ""
            ),
            (   f2e2e_cerrar(Sal2),
                f2e2e_borrar_si_existe(Salida2)
            )),
        (   f2e2e_cerrar(Sal1),
            f2e2e_borrar_si_existe(Salida1)
        )).

% Igual que f2e2e_plan_fixture/3 pero sin leer el JSON: escribe el plan
% completo en SalidaPath y devuelve tambien el texto REAL de stderr, para que
% la reproducibilidad se verifique sin que quede oculta una escritura de error.
f2e2e_plan_completo_fichero(SalidaPath, Code, Stderr) :-
    f2e2e_ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                         '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                         '--historial', 'tests/fixtures/historial_fallos.csv',
                         '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                         '--nivel', '1200',
                         '--hoy', '2026-11-23',
                         '--dias', '14',
                         '--salida', SalidaPath],
                        Code, _Stdout, Stderr).

% ---------------------------------------------------------------------------
% AC4 · suite_sin_regresiones
% ---------------------------------------------------------------------------
% El comando plan real sigue funcionando sobre los fixtures compartidos de
% F0/F1 (codigo 0, archivo valido con 14 dias), evidenciando que F2 no
% introdujo regresiones. La ejecución completa de all.pl se hace desde consola.
test(suite_sin_regresiones) :-
    setup_call_cleanup(tmp_file_stream(utf8, SalidaPath, SalStream),
        (   f2e2e_ejecutar_plan(['--catalogo', 'tests/fixtures/catalogo_plan.json',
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
            length(Dias, 14)
        ),
        (   f2e2e_cerrar(SalStream),
            f2e2e_borrar_si_existe(SalidaPath)
        )).

:- end_tests(f2_e2e).
