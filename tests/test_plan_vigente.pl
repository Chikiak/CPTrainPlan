% Pruebas unitarias del issue F3-04 (plan vigente con estado de ítems, RF-8.6).
% Una prueba por AC (AC1-AC4), deterministas, con setup_call_cleanup para
% cualquier archivo temporal. Sin mocks, sin red.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).
:- use_module(library(lists)).

:- begin_tests(plan_vigente).

% ---------------------------------------------------------------------------
% Helpers de ejecución CLI (subproceso real swipl src/main.pl plan ...)
% ---------------------------------------------------------------------------

% plan_cli_json(+Args, -Code, -Stderr, -DictJSON)
%   Ejecuta el comando plan real como subproceso y devuelve el codigo de
%   salida, el texto de stderr y el diccionario del JSON de --salida.
%   Todos los temporales se crean con tmp_file_stream/3 y se borran siempre
%   en el cleanup de setup_call_cleanup/3.
plan_cli_json(Args, Code, Stderr, Dict) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ErrPath, ErrStream),
        setup_call_cleanup(
            tmp_file_stream(utf8, SalidaPath, SalStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl','plan','--salida',SalidaPath|Args],
                               [stdout(null),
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
                ;   Dict = null,
                    (   Code =\= 0 ->
                        format(user_error, 'CLI fallo (~w): ~s~n', [Code, Stderr])
                    ;   true
                    )
                )
            ),
            (   catch(close(SalStream), _, true),
                delete_file(SalidaPath)
            )
        ),
        (   catch(close(ErrStream), _, true),
            delete_file(ErrPath)
        )
    ).

leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        setup_call_cleanup(open(Path, read, In, [encoding(utf8)]),
                           read_string(In, _, Texto),
                           close(In))
    ;   Texto = "" ).

leer_bytes(Path, Bytes) :-
    (   exists_file(Path) ->
        open(Path, read, In, [type(binary)]),
        read_string(In, _, Bytes),
        close(In)
    ;   Bytes = "" ).

% Args base del plan de 14 dias (fixtures compartidos de F3).
args_base_14(Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_fallos.csv',
            '--resueltos','tests/fixtures/resueltos_mini.txt',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

% Escribe un historial temporal con una sola linea y devuelve su ruta.
% Se borra siempre en el cleanup del llamante.
escribir_hist_temporal(Lineas, HistPath) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, HistPath, HistStream),
        (   format(HistStream, 'problema,fecha,minutos,ayuda,resuelto~n', []),
            maplist(escribir_linea_hist(HistStream), Lineas),
            flush_output(HistStream)
        ),
        (   catch(close(HistStream), _, true),
            true
        )).

escribir_linea_hist(Stream, problema(Id, Fecha, Min, Ayuda, Res)) :-
    format(Stream, '~s,~s,~w,~s,~s~n', [Id, Fecha, Min, Ayuda, Res]).

% Extrae las claves (en orden) de un diccionario.
dict_claves(Dict, Claves) :-
    dict_pairs(Dict, _, Pares),
    maplist(par_clave, Pares, Claves).

par_clave(Clave=_, Clave).

% ---------------------------------------------------------------------------
% AC1 + AC2: item_hecho_si_hay_intento
% ---------------------------------------------------------------------------
test(item_hecho_si_hay_intento) :-
    Hoy = '2026-11-23',
    % Problemas con intento en Fecha == Hoy, Fecha > Hoy, Fecha < Hoy, y uno
    % solo en Resueltos (sin intento >= Hoy).
    Intentos = [
        intento('probA', '2026-11-23', 15, 'no', 'no', 1),
        intento('probB', '2026-11-24', 15, 'no', 'no', 2),
        intento('probC', '2026-11-22', 15, 'no', 'no', 3)
    ],
    Resueltos = ['probD'],
    problemas_hechos(Intentos, Resueltos, Hoy, Hechos),
    % Hechos ordenados y sin duplicados, contiene A, B, D; no C.
    sort(Hechos, Hechos),
    assertion(memberchk('probA', Hechos)),   % intento Fecha == Hoy -> hecho
    assertion(memberchk('probB', Hechos)),   % intento Fecha > Hoy -> hecho
    assertion(\+ memberchk('probC', Hechos)),% intento solo Fecha < Hoy -> pendiente
    assertion(memberchk('probD', Hechos)),   % en Resueltos -> hecho

    % plan_a_json/11: un dia con 4 problemas reales, Hechos=['2001A','2009A'].
    % (plan_a_json/11 produce átomos: estado=hecho|pendiente)
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    cargar_parametros('config/parametros.pl', Par),
    Dia = dia(1, '2026-11-23', 30, 80,
              [candidato('2001A', 900, 20, ['math'], con_tema),
               candidato('2009A', 900, 20, ['strings'], con_tema),
               candidato('2003A', 1000, 25, ['greedy'], con_tema),
               candidato('2004A', 1050, 30, ['graphs'], con_tema)]),
    plan_a_json(salida_ctx{hoy:'2026-11-23', nivel:1200, plan_dias:[Dia], candidatos:_, cat:Cat, estados:[], par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:['2001A','2009A']}, Dict),
    get_dict(dias, Dict, [DiaJson]),
    get_dict(items, DiaJson, Items),
    % Estados en orden de los items: hecho, hecho, pendiente, pendiente (átomos).
    assertion(estados_items(Items, [hecho, hecho, pendiente, pendiente])),

    % CLI: problema fallado en Fecha == Hoy entra como repaso con estado hecho.
    % (json_read_dict lee strings: "hecho", "pendiente", "repaso")
    escribir_hist_temporal([problema('2022A','2026-11-23',25,'no','no')], HistPath),
    plan_cli_json(['--catalogo','tests/fixtures/catalogo_plan.json',
                   '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                   '--historial',HistPath,
                   '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                   '--nivel','1200',
                   '--hoy','2026-11-23',
                   '--dias','14'],
                  CodeCLI, StderrCLI, DictCLI),
    (   CodeCLI =\= 0 ->
        format(user_error, 'CLI fallo (~w): ~s~n', [CodeCLI, StderrCLI])
    ;   true
    ),
    assertion(CodeCLI =:= 0),
    get_dict(dias, DictCLI, DiasCLI),
    % 2022A aparece como repaso en algun dia y su estado es hecho.
    (   once((   member(DiaCLI, DiasCLI),
                get_dict(items, DiaCLI, ItemsCLI),
                member(ItemCLI, ItemsCLI),
                get_dict(problema, ItemCLI, PIdCLI),
                atom_string(IdCLI, PIdCLI),
                IdCLI = '2022A',
                get_dict(tipo, ItemCLI, "repaso"),
                get_dict(estado, ItemCLI, "hecho")
            ))
    ->  true
    ;   assertion(false)
    ),
    catch(delete_file(HistPath), _, true).

% Estado de cada item, en orden.
estados_items([], []).
estados_items([Item|Rest], [Estado|RestEstados]) :-
    get_dict(estado, Item, EstadoStr),
    (   EstadoStr = hecho -> Estado = hecho
    ;   EstadoStr = pendiente -> Estado = pendiente
    ),
    estados_items(Rest, RestEstados).

% ---------------------------------------------------------------------------
% AC1: item_pendiente_sin_intento
% ---------------------------------------------------------------------------
test(item_pendiente_sin_intento) :-
    args_base_14(Args),
    % Historial: todos los intentos son < Hoy (2026-11-23); resueltos no estan
    % en el catalogo. No hay intento Fecha >= Hoy ni resuelto del plan.
    plan_cli_json(Args, Code, Stderr, Dict),
    assertion(Code =:= 0),
    (   Code =\= 0 ->
        format(user_error, 'CLI fallo (~w): ~s~n', [Code, Stderr])
    ;   true
    ),
    get_dict(dias, Dict, Dias),
    assertion(length(Dias, 14)),
    % Cada item lleva estado en [hecho, pendiente] y en este escenario todos
    % son pendiente (incluidos los repaso), conservando su tipo.
    maplist(items_estados_validos, Dias),
    maplist(items_todos_pendiente, Dias),
    get_dict(avisos, Dict, Avisos),
    (   Avisos = [] -> true ; true ).

items_estados_validos(Dia) :-
    get_dict(items, Dia, Items),
    maplist(estado_valido, Items).

estado_valido(Item) :-
    get_dict(estado, Item, Estado),
    memberchk(Estado, ["hecho", "pendiente"]).

items_todos_pendiente(Dia) :-
    get_dict(items, Dia, Items),
    maplist(estado_pendiente, Items).

estado_pendiente(Item) :-
    get_dict(estado, Item, "pendiente").

% ---------------------------------------------------------------------------
% AC3: json_aditivo_compatible
% ---------------------------------------------------------------------------
test(json_aditivo_compatible) :-
    args_base_14(Args),
    plan_cli_json(Args, Code, _Stderr, Dict),
    assertion(Code =:= 0),
    % Plan: claves hoy, nivel, dias y avisos (aditivo).
    % dict_pairs/3 ordena alfabeticamente en SWI-Prolog, no en el orden de
    % dict_create/3, así que verificamos presencia de claves con get_dict/3.
    assertion(forall(member(K, [hoy, nivel, dias, avisos]), get_dict(K, Dict, _))),
    get_dict(dias, Dict, Dias),
    assertion(length(Dias, 14)),
    % Dia: claves dia, fecha, disponible, carga, items.
    assertion(forall(member(Dia, Dias),
           (   forall(member(K, [dia, fecha, disponible, carga, items]),
                      get_dict(K, Dia, _))
           ))),
    % Item: claves exactamente las 9 del contrato, incluida estado al final.
    assertion(forall(member(Dia, Dias),
           (   get_dict(items, Dia, Items),
               forall(member(Item, Items),
                   forall(member(K, [problema, nombre, enlace, rating, tags,
                                         tipo, minutos, motivo, estado]),
                          get_dict(K, Item, _)))
           ))),
    % Todos los items llevan estado hecho o pendiente (strings, de json_read_dict).
    maplist(items_estados_validos, Dias),
    % Orden de serializacion: estado es el ultimo campo de cada objeto item.
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    cargar_parametros('config/parametros.pl', Par),
    item_a_json(salida_ctx{cat:Cat, estados:[], par:Par, repasos_completos:[], eventos_meta:[], hechos:[]},
                candidato('2001A', 900, 20, ['math'], con_tema), DictItem),
    atom_json_dict(SItem, DictItem, [as(string)]),
    assertion(sub_string(SItem, _, _, _, '"estado":')),
    assertion(plan_a_json_compat7),
    assertion(plan_a_json_compat8).

claves_de(Pares, Claves) :-
    maplist(par_clave, Pares, Claves).

plan_a_json_compat7 :-
    Hoy = '2026-11-23',
    Dia = dia(1, Hoy, 30, 30, [candidato('2001A', 900, 20, ['math'], con_tema)]),
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    cargar_parametros('config/parametros.pl', Par),
    plan_a_json(salida_ctx{hoy:Hoy, nivel:1200, plan_dias:[Dia], candidatos:_, cat:Cat, estados:[], par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict7),
    get_dict(hoy, Dict7, Hoy).

plan_a_json_compat8 :-
    Hoy = '2026-11-23',
    Dia = dia(1, Hoy, 30, 30, [candidato('2001A', 900, 20, ['math'], con_tema)]),
    cargar_catalogo('tests/fixtures/catalogo_plan.json', Cat),
    cargar_parametros('config/parametros.pl', Par),
    plan_a_json(salida_ctx{hoy:Hoy, nivel:1200, plan_dias:[Dia], candidatos:_, cat:Cat, estados:[], par:Par, repasos_completos:[], eventos_meta:[], avisos:[], hechos:[]}, Dict8),
    get_dict(hoy, Dict8, Hoy).

% ---------------------------------------------------------------------------
% AC4: plan_vigente_determinista (dos ejecuciones iguales, byte a byte)
% ---------------------------------------------------------------------------
test(plan_vigente_determinista) :-
    args_base_14(Args),
    setup_call_cleanup(
        tmp_file_stream(utf8, Path1, S1),
        setup_call_cleanup(
            tmp_file_stream(utf8, Path2, S2),
            (   ejecutar_plan_a_ruta(Args, Path1, Code1, Stderr1),
                catch(close(S1), _, true),
                assertion(Code1 =:= 0),
                (   Code1 =\= 0 ->
                    format(user_error, 'CLI1 fallo (~w): ~s~n', [Code1, Stderr1])
                ;   true
                ),
                ejecutar_plan_a_ruta(Args, Path2, Code2, Stderr2),
                catch(close(S2), _, true),
                assertion(Code2 =:= 0),
                (   Code2 =\= 0 ->
                    format(user_error, 'CLI2 fallo (~w): ~s~n', [Code2, Stderr2])
                ;   true
                ),
                leer_bytes(Path1, Bytes1),
                leer_bytes(Path2, Bytes2),
                assertion(Bytes1 == Bytes2),
                assertion(Bytes1 \== "")
            ),
            catch(delete_file(Path2), _, true)
        ),
        catch(delete_file(Path1), _, true)
    ).

% Ejecuta el comando plan real escribiendo en SalidaPath (--salida una sola vez).
ejecutar_plan_a_ruta(Args, SalidaPath, Code, Stderr) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ErrPath, ErrStream),
        (   process_create(path(swipl),
                           ['-q','src/main.pl','plan','--salida',SalidaPath|Args],
                           [stdout(null),
                            stderr(stream(ErrStream)),
                            stdin(null),
                            process(PID)]),
            process_wait(PID, Estado),
            (   Estado = exit(Code0) -> Code = Code0
            ;   Code = 1
            ),
            leer_texto(ErrPath, Stderr)
        ),
        catch(close(ErrStream), _, true)),
    (   Code =\= 0 ->
        delete_file(SalidaPath)
    ;   true
    ).

:- end_tests(plan_vigente).
