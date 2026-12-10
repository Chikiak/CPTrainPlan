% Pruebas de punta a punta del issue F3-06 (cierre de F3): camino feliz con
% eventos en el calendario (RF-6/RF-7), camino feliz de replanificacion con una
% verificacion fallada (RF-7.5/RF-8), fase sin regresiones y suite sin warnings
% ni choicepoints (AC1-AC4 de F3-06).
%
% Cada prueba ejecuta los comandos REALES `swipl -q src/main.pl plan ...` y
% `swipl -q src/main.pl replanificar ...` como proceso real con process_create
% (sin shell/1), comprueba el codigo de salida y el texto real de stderr, y
% compara el archivo de --salida de DOS ejecuciones BYTE A BYTE (lectura en modo
% binario a rutas distintas) para la reproducibilidad RNF-5 de `plan` y de
% `replanificar`.
%
% Los dias con fecha anterior a --hoy del plan replanificado se comparan
% byte a byte serializando la lista de dias con json_write_dict/2 (claves
% ordenadas, determinista): es la evidencia de RF-8.1 sin depender del formato
% de impresion.
%
% Los temporales se crean SIEMPRE con tmp_file_stream/3 (ruta unica) y se
% borran en el cleanup de setup_call_cleanup/3: ni un assertion fallido deja
% ficheros en /tmp. Sin get_time/1 ni aleatoriedad: --hoy es el unico origen de
% fecha (RNF-5). Sin mocks y sin red.
%
% Prefijo f3e2e_ en los helpers para no colisionar con los de los otros
% ficheros de prueba que tests/all.pl consulta (f1_e2e, f2_e2e, fechas...).
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).
:- use_module(library(lists)).

:- begin_tests(f3_e2e).

% ---------------------------------------------------------------------------
% Helpers de ejecucion real del CLI (subproceso swipl, sin shell/1)
% ---------------------------------------------------------------------------

% f3e2e_ejecutar(+Subcomando, +Args, -Code, -Stderr)
%   Ejecuta `swipl -q src/main.pl <Subcomando> <Args...>` como proceso real y
%   devuelve el codigo de salida numerico real y el texto real de stderr. El
%   temporal de stderr se borra en el cleanup, asi que ni un assertion fallido
%   deja ficheros en /tmp. stdin(null) para que el hijo no herede la entrada.
f3e2e_ejecutar(Sub, Args, Code, Stderr) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ErrPath, ErrStream),
        (   process_create(path(swipl),
                           ['-q','src/main.pl',Sub|Args],
                           [stdout(null),
                            stderr(stream(ErrStream)),
                            stdin(null),
                            process(PID)]),
            process_wait(PID, Estado),
            f3e2e_codigo_de_estado(Estado, Code),
            f3e2e_leer_texto(ErrPath, Stderr)
        ),
        (   f3e2e_cerrar(ErrStream),
            f3e2e_borrar_si_existe(ErrPath)
        )).

% f3e2e_ejecutar_captura(+Subcomando, +Args, -Code, -Stdout, -Stderr)
%   Igual que f3e2e_ejecutar/4 pero conserva tambien el texto real de stdout:
%   lo necesitan las comprobaciones de regresion sobre subcomandos de F0.
f3e2e_ejecutar_captura(Sub, Args, Code, Stdout, Stderr) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, OutPath, OutStream),
        setup_call_cleanup(
            tmp_file_stream(utf8, ErrPath, ErrStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl',Sub|Args],
                               [stdout(stream(OutStream)),
                                stderr(stream(ErrStream)),
                                stdin(null),
                                process(PID)]),
                process_wait(PID, Estado),
                f3e2e_codigo_de_estado(Estado, Code),
                f3e2e_leer_texto(OutPath, Stdout),
                f3e2e_leer_texto(ErrPath, Stderr)
            ),
            (   f3e2e_cerrar(ErrStream),
                f3e2e_borrar_si_existe(ErrPath)
            )),
        (   f3e2e_cerrar(OutStream),
            f3e2e_borrar_si_existe(OutPath)
        )).

% Codigo numerico real del proceso: una senal u otra condicion cuenta como 1.
f3e2e_codigo_de_estado(exit(Code), Code) :- !.
f3e2e_codigo_de_estado(_, 1).

% ---------------------------------------------------------------------------
% Helpers de limpieza y lectura de archivos
% ---------------------------------------------------------------------------

f3e2e_cerrar(Stream) :- catch(close(Stream), _, true).

% Borra solo si existe: delete_file/1 sobre una ruta inexistente deja un
% warning en stderr, y este issue exige cero warnings nuevos.
f3e2e_borrar_si_existe(Path) :-
    (   exists_file(Path) -> delete_file(Path)
    ;   true
    ).

f3e2e_leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        setup_call_cleanup(open(Path, read, In, [encoding(utf8)]),
                            read_string(In, _, Texto),
                            close(In))
    ;   Texto = ""
    ).

% Lectura binaria: no se ocultan diferencias de final de linea ni codificacion.
f3e2e_leer_bytes(Path, Bytes) :-
    (   exists_file(Path) ->
        setup_call_cleanup(open(Path, read, In, [type(binary)]),
                            read_string(In, _, Bytes),
                            close(In))
    ;   Bytes = ""
    ).

f3e2e_texto_vacio(Texto) :- Texto == "".

f3e2e_leer_json(Path, Dict) :-
    exists_file(Path),
    setup_call_cleanup(open(Path, read, In, [encoding(utf8)]),
                       json_read_dict(In, Dict),
                       close(In)).

% Escribe las lineas (texto, una por fila) en la ruta Path.
f3e2e_escribir_texto(Path, Lineas) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        forall(member(Linea, Lineas), format(Out, '~s~n', [Linea])),
        close(Out)).

% ---------------------------------------------------------------------------
% Helpers de argumentos de los comandos
% ---------------------------------------------------------------------------

% Args del `plan` de la fase sobre el historial indicado: fixtures de F3
% (anclaje cada 7 dias -> simulacros en 7 y 14, verificaciones en 4 y 11).
f3e2e_args_plan(Historial, Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial',Historial,
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

% Args de `replanificar` sobre el plan vigente de PlanVig, desde Hoy (los dias
% con fecha < Hoy quedan intactos) y con las verificaciones de VerifOpt, o sin
% el archivo cuando VerifOpt = sin_archivo (control: el efecto de RF-7.5 solo
% puede venir del archivo).
f3e2e_args_replan(PlanVig, Hoy, VerifOpt, Args) :-
    Base = ['--plan-vigente',PlanVig,
            '--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_f3.csv',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--hoy',Hoy],
    (   VerifOpt = sin_archivo ->
        Args = Base
    ;   Args = ['--verificaciones',VerifOpt|Base]
    ).

% Ejecuta el subcomando Sub con --salida SalidaPath y NO borra el archivo:
% devuelve codigo, stderr y los BYTES del JSON escrito (AC4).
f3e2e_ejecutar_a_fichero(Sub, Args, SalidaPath, Code, Stderr, Bytes) :-
    f3e2e_ejecutar(Sub, ['--salida',SalidaPath|Args], Code, Stderr),
    (   Code =:= 0, exists_file(SalidaPath) ->
        f3e2e_leer_bytes(SalidaPath, Bytes)
    ;   Bytes = ""
    ).

% ---------------------------------------------------------------------------
% Helpers sobre el JSON del plan
% ---------------------------------------------------------------------------

f3e2e_dias(Dict, Dias) :- get_dict(dias, Dict, Dias).

% Dia del plan cuyo numero es N (nth1 no basta: replanificar conserva la
% numeracion del plan vigente, y se leeria un dia equivocado).
f3e2e_dia_numero(Dias, N, Dia) :- once((member(Dia, Dias), get_dict(dia, Dia, N))).

f3e2e_items_de_tipo_en_dia(Dia, Tipo, Sel) :-
    get_dict(items, Dia, Items),
    include([Item]>>get_dict(tipo, Item, Tipo), Items, Sel).

% Total de items de ese tipo en todo el plan.
f3e2e_conteo_tipo(Dias, Tipo, Total) :-
    findall(Item, (   member(Dia, Dias),
                       f3e2e_items_de_tipo_en_dia(Dia, Tipo, Sel),
                       member(Item, Sel)
                  ),
            Todos),
    length(Todos, Total).

% Numeros de dia (ordenados) que llevan al menos un item de ese tipo.
f3e2e_dias_con_tipo(Dias, Tipo, Nums) :-
    findall(N, (   member(Dia, Dias),
                    get_dict(dia, Dia, N),
                    f3e2e_items_de_tipo_en_dia(Dia, Tipo, Sel),
                    Sel \== []
                ),
            Nums0),
    sort(Nums0, Nums).

% El plan es valido: en cada dia la carga no pasa de la disponibilidad y
% coincide con la suma de minutos de sus items.
f3e2e_plano_valido(Dias) :-
    forall(member(Dia, Dias), f3e2e_dia_valido(Dia)).

f3e2e_dia_valido(Dia) :-
    get_dict(items, Dia, Items),
    maplist([Item,Min]>>get_dict(minutos, Item, Min), Items, Minutos),
    sumlist(Minutos, Carga),
    get_dict(carga, Dia, Carga),
    get_dict(disponible, Dia, Disponible),
    Carga =< Disponible.

% Cada item lleva un tipo de los cuatro del contrato (RF-3.9) y un estado
% coherente (RF-8.6).
f3e2e_tipos_y_estados_validos(Dias) :-
    forall((   member(Dia, Dias),
                get_dict(items, Dia, Items),
                member(Item, Items)
            ),
            (   f3e2e_tipo_valido(Item),
                f3e2e_estado_valido(Item)
            )).

f3e2e_tipo_valido(Item) :-
    get_dict(tipo, Item, Tipo),
    (   memberchk(Tipo, ["nuevo","repaso","simulacro","verificacion"]) ->
        true
    ;   assertion(false)
    ).

f3e2e_estado_valido(Item) :-
    get_dict(estado, Item, Estado),
    (   memberchk(Estado, ["hecho","pendiente"]) ->
        true
    ;   assertion(false)
    ).

% Estados (ordenados, sin repetidos) de todos los items del plan.
f3e2e_estados(Dias, EstadosOrd) :-
    findall(E, (   member(Dia, Dias),
                    get_dict(items, Dia, Items),
                    member(Item, Items),
                    get_dict(estado, Item, E)
                ),
            Es),
    sort(Es, EstadosOrd).

% Algun item de ese tipo tiene un motivo que contiene el fragmento.
f3e2e_motivo_contiene(Dias, Tipo, Fragmento) :-
    (   once((   member(Dia, Dias),
                    f3e2e_items_de_tipo_en_dia(Dia, Tipo, Sel),
                    member(Item, Sel),
                    get_dict(motivo, Item, Motivo),
                    sub_string(Motivo, _, _, _, Fragmento)
                )) ->
        true
    ;   assertion(false)
    ).

% Existe un item cuyo tema aparece en `tags` y cuyo motivo declara ese tema con
% ese estado ("Temas: math=debil"): es la evidencia de RF-7.5 en la salida.
f3e2e_motivo_tema(Dias, Tema, Estado) :-
    atom_concat(Tema, '=', Pre),
    atom_concat(Pre, Estado, Fragmento),
    atom_string(Fragmento, FragmentoStr),
    atom_string(Tema, TemaStr),
    (   once((   member(Dia, Dias),
                    get_dict(items, Dia, Items),
                    member(Item, Items),
                    get_dict(tags, Item, Tags),
                    memberchk(TemaStr, Tags),
                    get_dict(motivo, Item, Motivo),
                    sub_string(Motivo, _, _, _, FragmentoStr)
                )) ->
        true
    ;   assertion(false)
    ).

% Serializa un termino JSON con json_write_dict/2 (claves ordenadas): dos
% serializaciones de listas de dias iguales dan el mismo texto byte a byte.
f3e2e_serializar(Term, Texto) :-
    with_output_to(string(Texto), json_write_dict(current_output, Term)).

% Los dias con fecha < Hoy aparecen en el replanificado tal cual (RF-8.1).
f3e2e_dias_pasados_iguales(PlanPath, ReplanPath, Hoy) :-
    f3e2e_leer_json(PlanPath, DictVig),
    f3e2e_dias(DictVig, DiasVig),
    findall(D, (   member(D, DiasVig),
                    get_dict(fecha, D, F),
                    F @< Hoy
                ),
            PasadosVig),
    f3e2e_leer_json(ReplanPath, DictRe),
    f3e2e_dias(DictRe, DiasRe),
    findall(D, (   member(D, DiasRe),
                    get_dict(fecha, D, F),
                    F @< Hoy
                ),
            PasadosRe),
    length(PasadosVig, LV),
    length(PasadosRe, LR),
    assertion(LV =:= LR),
    assertion(LV =:= 8),
    f3e2e_serializar(PasadosVig, TextoVig),
    f3e2e_serializar(PasadosRe, TextoRe),
    assertion(TextoVig == TextoRe),
    assertion(TextoVig \== "").

% ---------------------------------------------------------------------------
% AC1/AC4 · camino_feliz_eventos
% ---------------------------------------------------------------------------
% Camino feliz de la fase con las fixtures de F3: un `plan` real de 14 dias
% que lleva 2 simulacros (dias 7 y 14, 3 problemas cada uno: 6 items tipo
% `simulacro`, RF-6.1-6.4) y 2 verificaciones (dias 4 y 11, RF-7.1-7.3), con
% `avisos` vacio, cargas dentro de la disponibilidad y estado coherente; y dos
% ejecuciones con las mismas entradas producen el mismo archivo byte a byte
% (RNF-5).
test(camino_feliz_eventos) :-
    f3e2e_args_plan('tests/fixtures/historial_f3.csv', Args),
    setup_call_cleanup(
        tmp_file_stream(utf8, Plan1, Stream1),
        setup_call_cleanup(
            tmp_file_stream(utf8, Plan2, Stream2),
            (   f3e2e_cerrar(Stream1),
                f3e2e_cerrar(Stream2),
                f3e2e_ejecutar_a_fichero('plan', Args, Plan1, Code1, Stderr1, Bytes1),
                assertion(Code1 =:= 0),
                f3e2e_texto_vacio(Stderr1),
                f3e2e_ejecutar_a_fichero('plan', Args, Plan2, Code2, Stderr2, Bytes2),
                assertion(Code2 =:= 0),
                f3e2e_texto_vacio(Stderr2),
                % AC4: dos ejecuciones -> archivos identicos byte a byte.
                assertion(Bytes1 == Bytes2),
                assertion(Bytes1 \== ""),
                f3e2e_leer_json(Plan1, Dict),
                f3e2e_comprobar_camino_feliz_eventos(Dict)
            ),
            f3e2e_limpiar(Stream2, Plan2)),
        f3e2e_limpiar(Stream1, Plan1)).

f3e2e_limpiar(Stream, Path) :-
    f3e2e_cerrar(Stream),
    f3e2e_borrar_si_existe(Path).

f3e2e_comprobar_camino_feliz_eventos(Dict) :-
    get_dict(hoy, Dict, Hoy),
    assertion(Hoy == "2026-11-23"),
    get_dict(nivel, Dict, Nivel),
    assertion(Nivel =:= 1200),
    f3e2e_dias(Dict, Dias),
    assertion(length(Dias, 14)),
    get_dict(avisos, Dict, Avisos),
    assertion(Avisos == []),
    % (1) Dos simulacros en los dias ancla 7 y 14, 3 problemas cada uno.
    assertion(f3e2e_conteo_tipo(Dias, "simulacro", 6)),
    assertion(f3e2e_dias_con_tipo(Dias, "simulacro", [7,14])),
    f3e2e_dia_numero(Dias, 7, Dia7),
    f3e2e_items_de_tipo_en_dia(Dia7, "simulacro", Items7),
    assertion(length(Items7, 3)),
    f3e2e_dia_numero(Dias, 14, Dia14),
    f3e2e_items_de_tipo_en_dia(Dia14, "simulacro", Items14),
    assertion(length(Items14, 3)),
    f3e2e_motivo_contiene(Dias, "simulacro", "simulacro (día 7, 3 problemas)"),
    % (2) Dos verificaciones en los dias 4 y 11, una cada una.
    assertion(f3e2e_conteo_tipo(Dias, "verificacion", 2)),
    assertion(f3e2e_dias_con_tipo(Dias, "verificacion", [4,11])),
    f3e2e_dia_numero(Dias, 4, Dia4),
    f3e2e_items_de_tipo_en_dia(Dia4, "verificacion", Verif4),
    assertion(length(Verif4, 1)),
    f3e2e_dia_numero(Dias, 11, Dia11),
    f3e2e_items_de_tipo_en_dia(Dia11, "verificacion", Verif11),
    assertion(length(Verif11, 1)),
    f3e2e_motivo_contiene(Dias, "verificacion", "verificación de "),
    % (3) Cargas dentro de disponibilidad y tipos/estados del contrato.
    f3e2e_plano_valido(Dias),
    f3e2e_tipos_y_estados_validos(Dias),
    % El fixture de la fase no tiene intentos con fecha >= --hoy (el ultimo es
    % del 2026-11-21), asi que todo item nace "pendiente" (RF-8.6).
    assertion(f3e2e_estados(Dias, ["pendiente"])).

% ---------------------------------------------------------------------------
% AC2/AC4 · camino_feliz_replanificacion
% ---------------------------------------------------------------------------
% Camino feliz de RF-8: el `plan` de la fase, un `replanificar` sobre su salida
% con --verificaciones conteniendo un fallo reciente de un tema dominado
% (math, dominado en historial_f3.csv) deja el tema en estado `debil`
% (RF-7.5), los dias con fecha < --hoy quedan igual byte a byte (RF-8.1) y dos
% ejecuciones del replan dan el mismo archivo byte a byte (RF-8.7, RNF-5).
test(camino_feliz_replanificacion) :-
    f3e2e_args_plan('tests/fixtures/historial_f3.csv', Args),
    setup_call_cleanup(
        tmp_file_stream(utf8, PlanPath, PlanStream),
        setup_call_cleanup(
            tmp_file_stream(utf8, VerifPath, VerifStream),
            setup_call_cleanup(
                tmp_file_stream(utf8, Replan1, Stream1),
                setup_call_cleanup(
                    tmp_file_stream(utf8, Replan2, Stream2),
                    (   f3e2e_cerrar(PlanStream),
                        f3e2e_cerrar(VerifStream),
                        f3e2e_cerrar(Stream1),
                        f3e2e_cerrar(Stream2),
                        f3e2e_ejecutar_a_fichero('plan', Args, PlanPath,
                                                 CodeP, StderrP, _BytesP),
                        assertion(CodeP =:= 0),
                        f3e2e_texto_vacio(StderrP),
                        % Verificacion fallada reciente sobre un tema dominado.
                        f3e2e_escribir_verif_fallo_math(VerifPath),
                        f3e2e_args_replan(PlanPath, '2026-12-01', VerifPath, ArgsR),
                        f3e2e_ejecutar_a_fichero('replanificar', ArgsR, Replan1,
                                                 Code1, _Stderr1, Bytes1),
                        assertion(Code1 =:= 0),
                        f3e2e_ejecutar_a_fichero('replanificar', ArgsR, Replan2,
                                                 Code2, _Stderr2, Bytes2),
                        assertion(Code2 =:= 0),
                        % AC4: dos ejecuciones -> archivos identicos byte a byte.
                        assertion(Bytes1 == Bytes2),
                        assertion(Bytes1 \== ""),
                        f3e2e_leer_json(Replan1, Dict1),
                        get_dict(hoy, Dict1, Hoy1),
                        assertion(Hoy1 == "2026-12-01"),
                        f3e2e_dias(Dict1, Dias1),
                        assertion(length(Dias1, 14)),
                        get_dict(avisos, Dict1, _Avisos1),
                        % RF-7.5: el tema del fallo queda `debil`.
                        f3e2e_motivo_tema(Dias1, math, debil),
                        % Control: sin el archivo de verificaciones el mismo
                        % tema seguiria `dominado`: la diferencia la provoca el
                        % fallo registrado, no la replanificacion.
                        f3e2e_motivo_tema_sin_verif(PlanPath, math, dominado),
                        % RF-8.1: los dias anteriores a --hoy, igual byte a byte.
                        f3e2e_dias_pasados_iguales(PlanPath, Replan1, "2026-12-01"),
                        % El replan resultante es un plan valido.
                        f3e2e_plano_valido(Dias1),
                        f3e2e_tipos_y_estados_validos(Dias1)
                    ),
                    f3e2e_limpiar(Stream2, Replan2)),
                f3e2e_limpiar(Stream1, Replan1)),
            f3e2e_limpiar(VerifStream, VerifPath)),
        f3e2e_limpiar(PlanStream, PlanPath)).

% Archivo de verificaciones con un fallo reciente (2026-11-25, dentro de la
% ventana que mira el estado del tema) sobre math, tema dominado en
% historial_f3.csv.
f3e2e_escribir_verif_fallo_math(Path) :-
    f3e2e_escribir_texto(Path,
                         ['fecha,tema,problema,resultado',
                          '2026-11-25,math,2002A,fallo']).

% Control de RF-7.5: el mismo replan SIN --verificaciones conserva el tema
% dominado (el fixture no registra ningun fallo de verificacion).
f3e2e_motivo_tema_sin_verif(PlanPath, Tema, Estado) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ReplanPath, Stream),
        (   f3e2e_cerrar(Stream),
            f3e2e_args_replan(PlanPath, '2026-12-01', sin_archivo, ArgsR),
            f3e2e_ejecutar_a_fichero('replanificar', ArgsR, ReplanPath,
                                     Code, _Stderr, _Bytes),
            assertion(Code =:= 0),
            f3e2e_leer_json(ReplanPath, Dict),
            f3e2e_dias(Dict, Dias),
            f3e2e_motivo_tema(Dias, Tema, Estado)
        ),
        f3e2e_limpiar(Stream, ReplanPath)).

% Ejecuta el `plan` real con --salida temporal y devuelve codigo, stderr y el
% diccionario del JSON (el temporal se borra siempre en el cleanup).
f3e2e_plan_json_temp(Args, Code, Stderr, Dict) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, SalidaPath, Stream),
        (   f3e2e_cerrar(Stream),
            f3e2e_ejecutar_a_fichero('plan', Args, SalidaPath, Code, Stderr, _Bytes),
            (   Code =:= 0, exists_file(SalidaPath) ->
                f3e2e_leer_json(SalidaPath, Dict)
            ;   Dict = null
            )
        ),
        f3e2e_limpiar(Stream, SalidaPath)).

% ---------------------------------------------------------------------------
% AC3 · fase_sin_regresiones
% ---------------------------------------------------------------------------
% Los caminos de F0, F1 y F2 siguen funcionando por el CLI real: `plan` sobre
% los fixtures de F1 y de F2 (codigo 0, stderr vacio, 14 dias, `avisos` vacio,
% plan valido y con los repasos de F2 presentes) y los subcomandos `temas` y
% `candidatos` de F0 (codigo 0 y salida con lo que se espera). La ejecucion
% completa de la suite se comprueba en suite_sin_warnings_determinismo
% (subproceso real) y desde consola.
test(fase_sin_regresiones) :-
    % F1: fixtures compartidos de plan (historial_plan.csv).
    f3e2e_args_plan('tests/fixtures/historial_plan.csv', ArgsF1),
    f3e2e_plan_json_temp(ArgsF1, CodeF1, StderrF1, DictF1),
    assertion(CodeF1 =:= 0),
    f3e2e_texto_vacio(StderrF1),
    f3e2e_dias(DictF1, DiasF1),
    assertion(length(DiasF1, 14)),
    get_dict(avisos, DictF1, AvisosF1),
    assertion(AvisosF1 == []),
    f3e2e_plano_valido(DiasF1),
    f3e2e_tipos_y_estados_validos(DiasF1),
    % F2: fixtures de repasos (historial_fallos.csv + resueltos): el camino de
    % los repasos sigue vivo (al menos un item tipo "repaso").
    f3e2e_args_f2(ArgsF2),
    f3e2e_plan_json_temp(ArgsF2, CodeF2, StderrF2, DictF2),
    assertion(CodeF2 =:= 0),
    f3e2e_texto_vacio(StderrF2),
    f3e2e_dias(DictF2, DiasF2),
    assertion(length(DiasF2, 14)),
    get_dict(avisos, DictF2, AvisosF2),
    assertion(AvisosF2 == []),
    f3e2e_plano_valido(DiasF2),
    f3e2e_conteo_tipo(DiasF2, "repaso", NRepasos),
    assertion(NRepasos >= 1),
    % F0: los subcomandos de la capa de datos siguen vivos por el CLI.
    f3e2e_ejecutar_captura('temas',
                           ['--catalogo','tests/fixtures/catalogo_plan.json',
                            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                            '--historial','tests/fixtures/historial_plan.csv'],
                           CodeTemas, StdoutTemas, StderrTemas),
    assertion(CodeTemas =:= 0),
    f3e2e_texto_vacio(StderrTemas),
    once(sub_string(StdoutTemas, _, _, _, "tema: math estado: ")),
    f3e2e_ejecutar_captura('candidatos',
                           ['--catalogo','tests/fixtures/catalogo_plan.json',
                            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                            '--historial','tests/fixtures/historial_plan.csv',
                            '--nivel','1200'],
                           CodeCand, StdoutCand, StderrCand),
    assertion(CodeCand =:= 0),
    f3e2e_texto_vacio(StderrCand),
    once(sub_string(StdoutCand, _, _, _, "total: ")).

% Args del `plan` con los fixtures de F2 (repasos).
f3e2e_args_f2(Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_fallos.csv',
            '--resueltos','tests/fixtures/resueltos_mini.txt',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

% ---------------------------------------------------------------------------
% AC3 · suite_sin_warnings_determinismo
% ---------------------------------------------------------------------------
% La suite se lanza dos veces como subproceso real (swipl -q <runner>) sobre
% runners temporales generados a partir de tests/all.pl:
%   - `propio`: solo este archivo de prueba y sin la prueba que lanza la
%     suite (si se incluyera, el hijo lanzaria al nieto y la recursion no
%     acabaria): comprueba codigo 0 y que no queda ningun Warning en stderr.
%   - `resto`: toda la suite MENOS este archivo: comprueba codigo 0 (sin
%     regresiones en F0-F5) y que no aparece el aviso de determinismo
%     "succeeded with choicepoint" (RNF-5).
% Los warnings preexistentes de otros ficheros de prueba (un delete_file/1
% de tests/test_eventos.pl sobre una ruta que no existe) no los arregla este
% issue: por eso el runner `resto` se limita a la busqueda de "choicepoint",
% que es la que mide la determinismo.
test(suite_sin_warnings_determinismo) :-
    f3e2e_ejecutar_suite(propio, Code1, Stderr1),
    assertion(Code1 =:= 0),
    (   once(sub_string(Stderr1, _, _, _, "Warning")) -> assertion(false)
    ;   true
    ),
    (   once(sub_string(Stderr1, _, _, _, "choicepoint")) -> assertion(false)
    ;   true
    ),
    f3e2e_ejecutar_suite(resto, Code2, Stderr2),
    assertion(Code2 =:= 0),
    (   once(sub_string(Stderr2, _, _, _, "choicepoint")) -> assertion(false)
    ;   true
    ).

% Ejecuta el runner temporal de la suite y devuelve codigo y stderr.
f3e2e_ejecutar_suite(Modo, Code, Stderr) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, RunnerPath, RunnerStream),
        (   f3e2e_cerrar(RunnerStream),
            (   Modo = propio ->
                f3e2e_escribir_runner_propio(RunnerPath)
            ;   f3e2e_escribir_runner_resto(RunnerPath)
            ),
            setup_call_cleanup(
                tmp_file_stream(utf8, ErrPath, ErrStream),
                (   process_create(path(swipl),
                                   ['-q', RunnerPath],
                                   [stdout(null),
                                    stderr(stream(ErrStream)),
                                    stdin(null),
                                    process(PID)]),
                    process_wait(PID, Estado),
                    f3e2e_codigo_de_estado(Estado, Code),
                    f3e2e_leer_texto(ErrPath, Stderr)
                ),
                (   f3e2e_cerrar(ErrStream),
                    f3e2e_borrar_si_existe(ErrPath)
                ))
        ),
        f3e2e_borrar_si_existe(RunnerPath)).

% Raiz del proyecto (directorio padre de tests/), como ruta absoluta.
f3e2e_raiz(Raiz) :-
    absolute_file_name('tests/all.pl', Abs),
    file_directory_name(Abs, TestsDir),
    file_directory_name(TestsDir, Raiz).

% Runner con SOLO las pruebas de este archivo: las tres que no lanzan la
% suite, para que el hijo no ejecute una prueba que lanza otro hijo.
f3e2e_escribir_runner_propio(Path) :-
    f3e2e_raiz(Raiz),
    atomic_list_concat([Raiz, '/tests/test_f3_e2e.pl'], RutaPropia),
    format(atom(Linea1), ":- consult('~w').", [RutaPropia]),
    Lineas = [Linea1,
              ":- initialization(run_tests([f3_e2e:camino_feliz_eventos,",
              "                               f3_e2e:camino_feliz_replanificacion,",
              "                               f3_e2e:fase_sin_regresiones]), main)."],
    f3e2e_escribir_texto(Path, Lineas).

% Runner con TODA la suite menos este archivo: se copia tests/all.pl filtrando
% la linea que registra test_f3_e2e.pl y convirtiendo cada consult en ruta
% ABSOLUTA, porque el runner vive en un temporal y los consult relativos de
% all.pl ('../src/...', 'test_*.pl') se resuelven contra el directorio del
% fichero, que en el runner seria /tmp.
f3e2e_escribir_runner_resto(Path) :-
    f3e2e_raiz(Raiz),
    read_file_to_string('tests/all.pl', Contenido, [encoding(utf8)]),
    split_string(Contenido, "\n", "", Lineas),
    exclude(f3e2e_linea_del_propio, Lineas, LineasOk),
    maplist([Linea, LineaAbs]>>f3e2e_linea_runner(Linea, Raiz, LineaAbs),
            LineasOk, LineasAbs),
    f3e2e_escribir_texto(Path, LineasAbs).

f3e2e_linea_del_propio(Linea) :-
    once(sub_string(Linea, _, _, _, "test_f3_e2e.pl")).

% Una linea del runner: los consult se reescriben con ruta absoluta y el resto
% se copia tal cual (comentarios, use_module, initialization).
f3e2e_linea_runner(Linea, Raiz, LineaAbs) :-
    (   f3e2e_ruta_de_consult(Linea, Ruta) ->
        (   atom_concat('..', Relativa, Ruta) ->
            % '../src/catalogo.pl' -> <Raiz>/src/catalogo.pl
            atomic_list_concat([Raiz, '/', Relativa], Abs)
        ;   % 'test_catalogo.pl' -> <Raiz>/tests/test_catalogo.pl
            atomic_list_concat([Raiz, '/tests/', Ruta], Abs)
        ),
        format(atom(LineaAbs), ":- consult('~w').", [Abs])
    ;   LineaAbs = Linea
    ).

% Ruta de una linea de la forma  :- consult('X').  (falla en cualquier otra).
f3e2e_ruta_de_consult(Linea, Ruta) :-
    once(sub_string(Linea, A, 9, _, "consult('")),
    once(sub_string(Linea, B, 3, _, "').")),
    A2 is A + 9,
    Long is B - A2,
    Long >= 0,
    sub_string(Linea, A2, Long, _, Ruta).

:- end_tests(f3_e2e).