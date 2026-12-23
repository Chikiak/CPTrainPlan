% Pruebas de punta a punta del issue F3-06 (cierre de F3): camino feliz con
% eventos en el calendario (RF-6/RF-7), camino feliz de replanificacion con una
% verificacion fallada (RF-7.5/RF-8), fase sin regresiones y suite sin warnings
% ni choicepoints (AC1-AC4 de F3-06).
%
% camino_feliz_eventos, camino_feliz_replanificacion y fase_sin_regresiones
% llaman directamente a cmd_plan/1 y cmd_replanificar/1 (antes lanzaban swipl
% como subproceso) y leen el JSON de --salida.
%
% suite_sin_warnings_determinismo conserva la ejecucion de runners temporales
% como subproceso (es una de las 2-3 pruebas de humo por subproceso).
%
% Sin get_time/1 ni aleatoriedad: --hoy es el unico origen de fecha (RNF-5).
% Sin mocks y sin red.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(lists)).

:- begin_tests(f3_e2e).

% ---------------------------------------------------------------------------
% Helpers: llamada directa al nucleo (antes subproceso)
% ---------------------------------------------------------------------------

% plan_direct(+Args, -DictJSON)
%   Llama a cmd_plan/1 con Args y un --salida temporal; devuelve el dict JSON.
plan_direct(Args, Dict) :-
    setup_call_cleanup(
        tmp_file(f3e2e, SalidaPath),
        (   append(Args, ['--salida', SalidaPath], FullArgs),
            once(cmd_plan(FullArgs)),
            leer_plan_json(SalidaPath, Dict)
        ),
        delete_file(SalidaPath)).

% replan_direct(+Args, -DictJSON)
%   Llama a cmd_replanificar/1 con Args y un --salida temporal.
replan_direct(Args, Dict) :-
    setup_call_cleanup(
        tmp_file(f3e2e, SalidaPath),
        (   append(Args, ['--salida', SalidaPath], FullArgs),
            once(cmd_replanificar(FullArgs)),
            leer_plan_json(SalidaPath, Dict)
        ),
        delete_file(SalidaPath)).

% replan_a_fichero(+SalidaPath, +Args)
%   Ejecuta replanificar con --salida SalidaPath sin borrar el archivo, para
%   comparar dicts de dos ejecuciones (determinismo, RF-8.7 / RNF-5).
replan_a_fichero(SalidaPath, Args) :-
    append(Args, ['--salida', SalidaPath], FullArgs),
    cmd_replanificar(FullArgs).

leer_plan_json(Path, Dict) :-
    open(Path, read, In, [encoding(utf8)]),
    json_read_dict(In, Dict),
    close(In).

% Escribe texto en la ruta Path.
escribir_texto_en_path(Texto, Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        format(Out, '~s', [Texto]),
        close(Out)).

% ---------------------------------------------------------------------------
% Helpers de argumentos de los comandos (sin cambios)
% ---------------------------------------------------------------------------

f3e2e_args_plan(Historial, Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial',Historial,
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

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
% Helpers sobre el JSON del plan (sin cambios)
% ---------------------------------------------------------------------------

f3e2e_dias(Dict, Dias) :- get_dict(dias, Dict, Dias).

f3e2e_dia_numero(Dias, N, Dia) :- once((member(Dia, Dias), get_dict(dia, Dia, N))).

f3e2e_items_de_tipo_en_dia(Dia, Tipo, Sel) :-
    get_dict(items, Dia, Items),
    include([Item]>>get_dict(tipo, Item, Tipo), Items, Sel).

f3e2e_conteo_tipo(Dias, Tipo, Total) :-
    findall(Item, (   member(Dia, Dias),
                       f3e2e_items_de_tipo_en_dia(Dia, Tipo, Sel),
                       member(Item, Sel)
                  ),
            Todos),
    length(Todos, Total).

f3e2e_dias_con_tipo(Dias, Tipo, Nums) :-
    findall(N, (   member(Dia, Dias),
                    get_dict(dia, Dia, N),
                    f3e2e_items_de_tipo_en_dia(Dia, Tipo, Sel),
                    Sel \== []
                ),
        Nums0),
    sort(Nums0, Nums).

f3e2e_plano_valido(Dias) :-
    forall(member(Dia, Dias), f3e2e_dia_valido(Dia)).

f3e2e_dia_valido(Dia) :-
    get_dict(items, Dia, Items),
    maplist([Item,Min]>>get_dict(minutos, Item, Min), Items, Minutos),
    sumlist(Minutos, Carga),
    get_dict(carga, Dia, Carga),
    get_dict(disponible, Dia, Disponible),
    Carga =< Disponible.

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
    (   memberchk(Tipo, ["nuevo","repaso","simulacro","verificacion"]) -> true
    ;   assertion(false)
    ).

f3e2e_estado_valido(Item) :-
    get_dict(estado, Item, Estado),
    (   memberchk(Estado, ["hecho","pendiente"]) -> true
    ;   assertion(false)
    ).

f3e2e_estados(Dias, EstadosOrd) :-
    findall(E, (   member(Dia, Dias),
                    get_dict(items, Dia, Items),
                    member(Item, Items),
                    get_dict(estado, Item, E)
                ),
        Es),
    sort(Es, EstadosOrd).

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

f3e2e_serializar(Term, Texto) :-
    with_output_to(string(Texto), json_write_dict(current_output, Term)).

f3e2e_dias_pasados_iguales(PlanPath, ReplanPath, Hoy) :-
    leer_plan_json(PlanPath, DictVig),
    f3e2e_dias(DictVig, DiasVig),
    findall(D, (   member(D, DiasVig),
                    get_dict(fecha, D, F),
                    F @< Hoy
                ),
        PasadosVig),
    leer_plan_json(ReplanPath, DictRe),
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
test(camino_feliz_eventos) :-
    f3e2e_args_plan('tests/fixtures/historial_f3.csv', Args),
    plan_direct(Args, Dict),
    f3e2e_comprobar_camino_feliz_eventos(Dict).

f3e2e_comprobar_camino_feliz_eventos(Dict) :-
    get_dict(hoy, Dict, Hoy),
    assertion(Hoy == "2026-11-23"),
    get_dict(nivel, Dict, Nivel),
    assertion(Nivel =:= 1200),
    f3e2e_dias(Dict, Dias),
    assertion(length(Dias, 14)),
    get_dict(avisos, Dict, Avisos),
    assertion(Avisos == []),
    assertion(f3e2e_conteo_tipo(Dias, "simulacro", 6)),
    assertion(f3e2e_dias_con_tipo(Dias, "simulacro", [7,14])),
    f3e2e_dia_numero(Dias, 7, Dia7),
    f3e2e_items_de_tipo_en_dia(Dia7, "simulacro", Items7),
    assertion(length(Items7, 3)),
    f3e2e_dia_numero(Dias, 14, Dia14),
    f3e2e_items_de_tipo_en_dia(Dia14, "simulacro", Items14),
    assertion(length(Items14, 3)),
    f3e2e_motivo_contiene(Dias, "simulacro", "simulacro (2026-11-29, 3 problemas)"),
    assertion(f3e2e_conteo_tipo(Dias, "verificacion", 2)),
    assertion(f3e2e_dias_con_tipo(Dias, "verificacion", [4,11])),
    f3e2e_dia_numero(Dias, 4, Dia4),
    f3e2e_items_de_tipo_en_dia(Dia4, "verificacion", Verif4),
    assertion(length(Verif4, 1)),
    f3e2e_dia_numero(Dias, 11, Dia11),
    f3e2e_items_de_tipo_en_dia(Dia11, "verificacion", Verif11),
    assertion(length(Verif11, 1)),
    f3e2e_motivo_contiene(Dias, "verificacion", "verificación de "),
    f3e2e_plano_valido(Dias),
    f3e2e_tipos_y_estados_validos(Dias),
    assertion(f3e2e_estados(Dias, ["pendiente"])).

% ---------------------------------------------------------------------------
% AC2/AC4 · camino_feliz_replanificacion
% ---------------------------------------------------------------------------
test(camino_feliz_replanificacion) :-
    f3e2e_args_plan('tests/fixtures/historial_f3.csv', Args),
    plan_direct(Args, DictVig),
    setup_call_cleanup(
        tmp_file(f3e2e, PlanPath),
        (   setup_call_cleanup(
                open(PlanPath, write, Out, [encoding(utf8)]),
                json_write_dict(Out, DictVig),
                close(Out)
            ),
            setup_call_cleanup(
                tmp_file(f3e2e, VerifPath),
                (   f3e2e_escribir_verif_fallo_math(VerifPath),
                    f3e2e_args_replan(PlanPath, '2026-12-01', VerifPath, ArgsR),
                    setup_call_cleanup(
                        tmp_file(f3e2e, ReplanPath),
                        (   append(ArgsR, ['--salida', ReplanPath], FullArgsR),
                            cmd_replanificar(FullArgsR),
                            leer_plan_json(ReplanPath, Dict1),
                            get_dict(hoy, Dict1, Hoy1),
                            assertion(Hoy1 == "2026-12-01"),
                            f3e2e_dias(Dict1, Dias1),
                            assertion(length(Dias1, 14)),
                            f3e2e_motivo_tema(Dias1, math, debil),
                            f3e2e_motivo_tema_sin_verif(PlanPath, math, dominado),
                            f3e2e_dias_pasados_iguales(PlanPath, ReplanPath, "2026-12-01"),
                            f3e2e_plano_valido(Dias1),
                            f3e2e_tipos_y_estados_validos(Dias1)
                        ),
                        delete_file(ReplanPath)
                    )
                ),
                delete_file(VerifPath)
            )
        ),
        delete_file(PlanPath)
    ).

% Archivo de verificaciones con un fallo reciente (2026-11-25) sobre math.
f3e2e_escribir_verif_fallo_math(Path) :-
    f3e2e_escribir_texto(Path,
                         ['fecha,tema,problema,resultado',
                          '2026-11-25,math,2002A,fallo']).

% Escribe las lineas (texto, una por fila) en la ruta Path.
f3e2e_escribir_texto(Path, Lineas) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        forall(member(Linea, Lineas), format(Out, '~s~n', [Linea])),
        close(Out)).

% Control de RF-7.5: el mismo replan SIN --verificaciones conserva el tema
% dominado.
f3e2e_motivo_tema_sin_verif(PlanPath, Tema, Estado) :-
    setup_call_cleanup(
        tmp_file(f3e2e, ReplanPath),
        (   f3e2e_args_replan(PlanPath, '2026-12-01', sin_archivo, ArgsR),
            append(ArgsR, ['--salida', ReplanPath], FullArgs),
            once(cmd_replanificar(FullArgs)),
            leer_plan_json(ReplanPath, Dict),
            f3e2e_dias(Dict, Dias),
            f3e2e_motivo_tema(Dias, Tema, Estado)
        ),
        delete_file(ReplanPath)).

% ---------------------------------------------------------------------------
% AC3 · fase_sin_regresiones
% ---------------------------------------------------------------------------
test(fase_sin_regresiones) :-
    % F1: fixtures compartidos de plan (historial_plan.csv).
    f3e2e_args_plan('tests/fixtures/historial_plan.csv', ArgsF1),
    plan_direct(ArgsF1, DictF1),
    f3e2e_dias(DictF1, DiasF1),
    assertion(length(DiasF1, 14)),
    get_dict(avisos, DictF1, AvisosF1),
    assertion(AvisosF1 == []),
    f3e2e_plano_valido(DiasF1),
    f3e2e_tipos_y_estados_validos(DiasF1),
    % F2: fixtures de repasos.
    f3e2e_args_f2(ArgsF2),
    plan_direct(ArgsF2, DictF2),
    f3e2e_dias(DictF2, DiasF2),
    assertion(length(DiasF2, 14)),
    get_dict(avisos, DictF2, AvisosF2),
    assertion(AvisosF2 == []),
    f3e2e_plano_valido(DiasF2),
    f3e2e_conteo_tipo(DiasF2, "repaso", NRepasos),
    assertion(NRepasos >= 1),
    % F0: los subcomandos temas y candidatos de la capa de datos.
    f3e2e_cmd_temas_stdout(StdoutTemas),
    once(sub_string(StdoutTemas, _, _, _, "tema: math estado: ")),
    f3e2e_cmd_candidatos_stdout(StdoutCand),
    once(sub_string(StdoutCand, _, _, _, "total: ")).

f3e2e_cmd_temas_stdout(Stdout) :-
    with_output_to(string(Stdout),
        cmd_temas(['--catalogo','tests/fixtures/catalogo_plan.json',
                   '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                   '--historial','tests/fixtures/historial_plan.csv'])).

f3e2e_cmd_candidatos_stdout(Stdout) :-
    with_output_to(string(Stdout),
        cmd_candidatos(['--catalogo','tests/fixtures/catalogo_plan.json',
                        '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                        '--historial','tests/fixtures/historial_plan.csv',
                        '--nivel','1200'])).

% ---------------------------------------------------------------------------
% AC3 · suite_sin_warnings_determinismo  (humo por subproceso)
% ---------------------------------------------------------------------------
% La suite se lanza dos veces como subproceso real (swipl -q <runner>) sobre
% runners temporales generados a partir de tests/all.pl:
%   - `propio`: solo este archivo de prueba (sin la prueba que lanza la
%     suite, para evitar recursión infinita): comprueba codigo 0 y sin
%     Warning en stderr.
%   - `resto`: toda la suite MENOS este archivo: comprueba codigo 0 y que no
%     aparece el aviso de determinismo "succeeded with choicepoint".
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
    (   once(sub_string(Stderr2, _, _, _, "Warning: /")) -> assertion(false)
    ;   true
    ),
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
                    (   Estado = exit(Code0) -> Code = Code0
                    ;   Code = 1
                    ),
                    f3e2e_leer_texto(ErrPath, Stderr)
                ),
                (   f3e2e_cerrar(ErrStream),
                    f3e2e_borrar_si_existe(ErrPath)
                ))
        ),
        f3e2e_borrar_si_existe(RunnerPath)).

f3e2e_cerrar(Stream) :- catch(close(Stream), _, true).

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

% Raiz del proyecto (directorio padre de tests/), como ruta absoluta.
f3e2e_raiz(Raiz) :-
    absolute_file_name('tests/all.pl', Abs),
    file_directory_name(Abs, TestsDir),
    file_directory_name(TestsDir, Raiz).

% Runner con SOLO las pruebas de este archivo: las tres que no lanzan la
% suite, para que el hijo no ejecute una prueba que lanza otro hijo.
f3e2e_escribir_runner_propio(Path) :-
    f3e2e_raiz(Raiz),
    read_file_to_string('tests/all.pl', Contenido, [encoding(utf8)]),
    split_string(Contenido, "\n", "", LineasAll),
    include(f3e2e_linea_src_consult, LineasAll, LineasSrc),
    maplist([Linea, LineaAbs]>>f3e2e_linea_runner(Linea, Raiz, LineaAbs),
            LineasSrc, LineasSrcAbs),
    atomic_list_concat([Raiz, '/tests/test_f3_e2e.pl'], RutaPropia),
    format(atom(LineaTest), ":- consult('~w').", [RutaPropia]),
    append(LineasSrcAbs, [LineaTest,
              ":- initialization((run_tests([f3_e2e:camino_feliz_eventos,",
              "                               f3_e2e:camino_feliz_replanificacion,",
              "                               f3_e2e:fase_sin_regresiones]), halt))."],
         Lineas),
    f3e2e_escribir_texto(Path, Lineas).

f3e2e_linea_src_consult(Linea) :-
    sub_string(Linea, _, _, _, "../src/").

% Runner con TODA la suite menos este archivo.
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

f3e2e_linea_runner(Linea, Raiz, LineaAbs) :-
    (   f3e2e_ruta_de_consult(Linea, Ruta) ->
        (   atom_concat('..', Relativa, Ruta) ->
            atomic_list_concat([Raiz, '/', Relativa], Abs)
        ;   atomic_list_concat([Raiz, '/tests/', Ruta], Abs)
        ),
        format(atom(LineaAbs), ":- consult('~w').", [Abs])
    ;   LineaAbs = Linea
    ).

f3e2e_ruta_de_consult(Linea, Ruta) :-
    once(sub_string(Linea, A, 9, _, "consult('")),
    once(sub_string(Linea, B, 3, _, "').")),
    A2 is A + 9,
    Long is B - A2,
    Long >= 0,
    sub_string(Linea, A2, Long, _, Ruta).

:- end_tests(f3_e2e).
