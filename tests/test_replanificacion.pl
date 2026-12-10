% Pruebas unitarias del issue F3-05 (replanificacion desde hoy, RF-8.1-8.5, RF-8.7).
% Una prueba por AC (AC1-AC7), deterministas, con setup_call_cleanup para
% cualquier archivo temporal. Sin mocks, sin red.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(process)).
:- use_module(library(lists)).

:- begin_tests(replanificacion).

% ---------------------------------------------------------------------------
% Helpers de ejecucion CLI (subproceso real swipl src/main.pl ...)
% Todos los cuerpos de setup_call_cleanup/3 van entre parentesis externos: sin
% ellos, el cuerpo se interpreta como argumentos extra (setup_call_cleanup/9).
% ---------------------------------------------------------------------------

% plan_cli_json(+Args, -Code, -Stderr, -DictJSON)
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
                        format(user_error, 'CLI plan fallo (~w): ~s~n', [Code, Stderr])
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

% replan_cli_json(+Args, -Code, -Stderr, -DictJSON)
replan_cli_json(Args, Code, Stderr, Dict) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ErrPath, ErrStream),
        setup_call_cleanup(
            tmp_file_stream(utf8, SalidaPath, SalStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl','replanificar','--salida',SalidaPath|Args],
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
                        format(user_error, 'CLI replan fallo (~w): ~s~n', [Code, Stderr])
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

% replan_en_ruta(+RutaSalida, +Args, -Code, -Stderr, -Bytes)
%   Ejecuta replanificar con --salida RutaSalida y NO borra el archivo, para
%   poder comparar los bytes de dos ejecuciones (determinismo, AC6).
replan_en_ruta(RutaSalida, Args, Code, Stderr, Bytes) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, ErrPath, ErrStream),
        (   process_create(path(swipl),
                           ['-q','src/main.pl','replanificar','--salida',RutaSalida|Args],
                           [stdout(null),
                            stderr(stream(ErrStream)),
                            stdin(null),
                            process(PID)]),
            process_wait(PID, Estado),
            (   Estado = exit(Code0) -> Code = Code0
            ;   Code = 1
            ),
            leer_texto(ErrPath, Stderr),
            (   Code =:= 0, exists_file(RutaSalida) ->
                leer_bytes(RutaSalida, Bytes)
            ;   Bytes = ""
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
        setup_call_cleanup(open(Path, read, In, [type(binary)]),
                           read_string(In, _, Bytes),
                           close(In))
    ;   Bytes = "" ).

% Escribe texto (no dict) en la ruta Path (el stream temporal ya esta cerrado).
escribir_texto_en_path(Texto, Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        format(Out, '~s', [Texto]),
        close(Out)
    ).

% Escribe un dict JSON en la ruta Path (Path ya existe/esta lista para escribir).
escribir_json_en_path(Dict, Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        json_write_dict(Out, Dict),
        close(Out)
    ).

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

% Args base con --resueltos propio (para controlar que un hecho no se reasigna).
args_base_14_resueltos(ResPath, Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_fallos.csv',
            '--resueltos',ResPath,
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

% Args del plan con un historial propio (AC2: un intento posterior al hoy del
% plan deja al menos un item hecho en el plan vigente).
args_plan_historial(HistPath, Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial',HistPath,
            '--resueltos','tests/fixtures/resueltos_mini.txt',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

% Args de replanificar sin --historial/--resueltos (solo catalogo y prerrequisitos).
args_replan_base(PlanVigPath, Args) :-
    Args = ['--plan-vigente',PlanVigPath,
            '--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_fallos.csv',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv'].

% ---------------------------------------------------------------------------
% Helpers de comparacion
% ---------------------------------------------------------------------------

dict_iguales(A, B) :-
    dict_pairs(A, _, PA),
    dict_pairs(B, _, PB),
    sort(PA, SortedA),
    sort(PB, SortedB),
    SortedA = SortedB.

dias_iguales([], []).
dias_iguales([A|As], [B|Bs]) :-
    dict_iguales(A, B),
    dias_iguales(As, Bs).

fechas_de_dias([], []).
fechas_de_dias([D|Rest], [F|RestF]) :-
    get_dict(fecha, D, F),
    fechas_de_dias(Rest, RestF).

items_de_dias([], []).
items_de_dias([D|Rest], Todos) :-
    get_dict(items, D, Its),
    items_de_dias(Rest, RestIts),
    append(Its, RestIts, Todos).

estado_pendiente(Item) :-
    get_dict(estado, Item, "pendiente").

estado_hecho(Item) :-
    get_dict(estado, Item, "hecho").

% Pendiente reasignable: estado pendiente y no es item de evento (los eventos
% pendientes antiguos se descartan y se regeneran, no se reasignan).
pendiente_reasignable(Item) :-
    estado_pendiente(Item),
    \+ es_item_evento(Item).

% Items que son de evento especial (simulacro o verificacion).
es_item_evento(Item) :-
    get_dict(tipo, Item, Tipo),
    (   Tipo == "simulacro" ; Tipo == "verificacion" ).

es_item_repaso(Item) :-
    get_dict(tipo, Item, "repaso").

% Un item "normal": nuevo y sin ningun tema en estado debil.
item_normal(Item) :-
    get_dict(tipo, Item, "nuevo"),
    \+ item_debil(Item).

% Un item es debil si su motivo nombra un tema en estado debil.
item_debil(Item) :-
    get_dict(motivo, Item, Motivo),
    (   atom_string(Motivo, Ms) -> true
    ;   Ms = Motivo
    ),
    sub_string(Ms, _, _, _, 'debil').

problemas_de_items([], []).
problemas_de_items([It|Rest], [P|RestP]) :-
    get_dict(problema, It, P),
    problemas_de_items(Rest, RestP).

ids_de_dias(Dias, Ids) :-
    items_de_dias(Dias, Items),
    problemas_de_items(Items, Ids0),
    sort(Ids0, Ids).

carga_ok(Dia) :-
    get_dict(disponible, Dia, Disp),
    get_dict(carga, Dia, Carga),
    Carga =< Disp.

% La carga del dia coincide con la suma de minutos de sus items.
carga_coherente(Dia) :-
    get_dict(items, Dia, Items),
    get_dict(carga, Dia, Carga),
    findall(M, (member(It, Items), get_dict(minutos, It, M)), Minutos),
    sum_list(Minutos, Suma),
    assertion(Carga =:= Suma).

fecha_menor(Limite, Dia) :-
    get_dict(fecha, Dia, Fecha),
    (   atom_string(LimiteAtom, Limite) -> LimiteCmp = LimiteAtom
    ;   LimiteCmp = Limite
    ),
    (   atom_string(FechaAtom, Fecha) -> FechaCmp = FechaAtom
    ;   FechaCmp = Fecha
    ),
    FechaCmp @< LimiteCmp.

fecha_mayor_igual(Limite, Dia) :-
    get_dict(fecha, Dia, Fecha),
    (   atom_string(LimiteAtom, Limite) -> LimiteCmp = LimiteAtom
    ;   LimiteCmp = Limite
    ),
    (   atom_string(FechaAtom, Fecha) -> FechaCmp = FechaAtom
    ;   FechaCmp = Fecha
    ),
    FechaCmp @>= LimiteCmp.

% Cierto (determinista) si Id esta asignado en algun dia de Dias.
asignado_en(Dias, Id) :-
    once((   member(Dia, Dias),
             get_dict(items, Dia, Items),
             member(It, Items),
             get_dict(problema, It, Id)
         )).

no_asignado_en(Dias, Id) :-
    \+ asignado_en(Dias, Id).

% Numero de dia (clave dia del JSON) en el que esta asignado Id.
dia_que_asigna(Dias, Id, DiaNum) :-
    once((   member(Dia, Dias),
             get_dict(dia, Dia, DiaNum),
             get_dict(items, Dia, Items),
             member(It, Items),
             get_dict(problema, It, Id)
         )).

sin_duplicados(Ids) :-
    sort(Ids, SinDup),
    length(Ids, LTotal),
    length(SinDup, LSinDup),
    assertion(LTotal =:= LSinDup).

% Un item de evento regenerado tiene motivo de evento (simulacro/verificacion).
motivo_de_evento(Item) :-
    get_dict(motivo, Item, Motivo),
    (   atom_string(Motivo, Ms) -> true
    ;   Ms = Motivo
    ),
    (   sub_string(Ms, _, _, _, 'simulacro')
    ;   sub_string(Ms, _, _, _, 'verificación')
    ).

% Hay al menos un evento regenerado en la ventana restante (RF-8.5/D10).
hay_evento_regenerado(Dias) :-
    once((   member(Dia, Dias),
             get_dict(items, Dia, Items),
             member(It, Items),
             es_item_evento(It),
             motivo_de_evento(It)
         )).

% Los avisos que nombran un pendiente concreto (sufijo del mensaje).
aviso_menciona(Avisos, Id) :-
    once((   member(A, Avisos),
             (   atom_string(A, As) -> true
             ;   As = A
             ),
             (   atom_string(Ids, Id) -> true
             ;   Ids = Id
             ),
             sub_string(As, _, _, 0, Ids)
         )).

aviso_es_pendiente(Aviso) :-
    (   atom_string(Aviso, As) -> true
    ;   As = Aviso
    ),
    sub_string(As, _, _, _, 'pendiente').

tipos_por_dia_diferentes([]).
tipos_por_dia_diferentes([D|Rest]) :-
    get_dict(items, D, Items),
    maplist(get_dict(tipo), Items, Tipos),
    (   (memberchk(simulacro, Tipos), memberchk(verificacion, Tipos)) -> assertion(false)
    ;   true
    ),
    tipos_por_dia_diferentes(Rest).

% ---------------------------------------------------------------------------
% AC1: dias_pasados_intactos
% ---------------------------------------------------------------------------
test(dias_pasados_intactos) :-
    args_base_14(Args),
    plan_cli_json(Args, CodeP, StderrP, DictVig),
    assertion(CodeP =:= 0),
    (   CodeP =\= 0 ->
        format(user_error, 'plan fallo (~w): ~s~n', [CodeP, StderrP])
    ;   true
    ),
    get_dict(dias, DictVig, DiasVig),
    assertion(length(DiasVig, 14)),
    setup_call_cleanup(
        tmp_file_stream(utf8, PlanVigPath, PVStream),
        (   catch(close(PVStream), _, true),
            escribir_json_en_path(DictVig, PlanVigPath),
            ReplanArgs = ['--plan-vigente',PlanVigPath,
                          '--catalogo','tests/fixtures/catalogo_plan.json',
                          '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                          '--historial','tests/fixtures/historial_fallos.csv',
                          '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                          '--hoy','2026-11-30'],
            replan_cli_json(ReplanArgs, CodeR, StderrR, DictReplan),
            assertion(CodeR =:= 0),
            (   CodeR =\= 0 ->
                format(user_error, 'replan fallo (~w): ~s~n', [CodeR, StderrR])
            ;   true
            ),
            get_dict(dias, DictReplan, DiasReplan),
            get_dict(hoy, DictReplan, HoyReplan),
            assertion(HoyReplan = "2026-11-30"),
            include(fecha_menor("2026-11-30"), DiasVig, PasadosVig),
            include(fecha_menor("2026-11-30"), DiasReplan, PasadosReplan),
            length(PasadosVig, LV),
            length(PasadosReplan, LR),
            assertion(LV =:= LR),
            assertion(LV =:= 7),
            dias_iguales(PasadosVig, PasadosReplan),
            % El primer dia restante (>= hoy) empieza justo en --hoy.
            include(fecha_mayor_igual("2026-11-30"), DiasReplan, RestantesReplan),
            RestantesReplan = [Primero|_],
            get_dict(fecha, Primero, FechaPrimero),
            assertion(FechaPrimero = "2026-11-30"),
            length(RestantesReplan, LRestantes),
            assertion(LRestantes =:= 7)
        ),
        (   catch(close(PVStream), _, true),
            delete_file(PlanVigPath)
        )).

% ---------------------------------------------------------------------------
% AC2: pendientes_reasignados
%   Endurecido: se comprueban los IDs concretos. Los pendientes de dias
%   anteriores a --hoy quedan asignados en dias >= --hoy; los hechos no se
%   reasignan; los eventos pendientes antiguos se descartan y se regeneran.
%   El historial anade un intento de 2007B el 2026-11-25 (posterior al hoy del
%   plan) para que el plan vigente tenga al menos un item hecho, y la
%   disponibilidad restante es holgada para que todos los pendientes quepan.
% ---------------------------------------------------------------------------
historial_ac2('problema,fecha,minutos,ayuda,resuelto\n2001A,2026-11-20,15,no,no\n2009A,2026-11-21,15,si,no\n2002A,2026-11-21,25,no,no\n2002A,2026-11-22,20,no,si\n2010A,2026-11-20,25,no,si\n2004B,2026-11-21,15,si,si\n2007B,2026-11-25,30,no,no\n').

disponibilidad_ac2('fecha,minutos\n2026-11-30,240\n2026-12-01,240\n2026-12-02,240\n2026-12-03,240\n2026-12-04,240\n2026-12-05,240\n2026-12-06,240\n').

test(pendientes_reasignados) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, HistPath, HistStream),
        (   catch(close(HistStream), _, true),
            historial_ac2(HistTxt),
            escribir_texto_en_path(HistTxt, HistPath),
            args_plan_historial(HistPath, ArgsPlan),
            plan_cli_json(ArgsPlan, CodeP, StderrP, DictVig),
            assertion(CodeP =:= 0),
            (   CodeP =\= 0 ->
                format(user_error, 'plan fallo (~w): ~s~n', [CodeP, StderrP])
            ;   true
            ),
            get_dict(dias, DictVig, DiasVig),
            items_de_dias(DiasVig, ItemsVig),
            % IDs concretos que estaban pendiente en dias anteriores al hoy del replan.
            include(fecha_menor("2026-11-30"), DiasVig, PasadosVig),
            items_de_dias(PasadosVig, ItemsPasadosVig),
            include(estado_pendiente, ItemsPasadosVig, PendientesVig),
            PendientesVig \== [],
            problemas_de_items(PendientesVig, PendientesIds0),
            sort(PendientesIds0, PendientesIds),
            PendientesIds \== [],
            % Los hechos del plan vigente: nunca se reasignan.
            include(estado_hecho, ItemsVig, HechosVig),
            problemas_de_items(HechosVig, HechosIds0),
            sort(HechosIds0, HechosIds),
            HechosIds \== [],
            % Eventos pendientes antiguos (simulacro/verificacion): se descartan.
            include(es_item_evento, ItemsVig, ItemsEvVig),
            ItemsEvVig \== [],
            problemas_de_items(ItemsEvVig, EvAntiguos0),
            sort(EvAntiguos0, EvAntiguos),
            setup_call_cleanup(
                tmp_file_stream(utf8, DispPath, DStream),
                (   catch(close(DStream), _, true),
                    disponibilidad_ac2(DispTxt),
                    escribir_texto_en_path(DispTxt, DispPath),
                    setup_call_cleanup(
                        tmp_file_stream(utf8, PlanVigPath, PVStream),
                        (   catch(close(PVStream), _, true),
                            escribir_json_en_path(DictVig, PlanVigPath),
                            ReplanArgs = ['--plan-vigente',PlanVigPath,
                                          '--catalogo','tests/fixtures/catalogo_plan.json',
                                          '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                          '--historial',HistPath,
                                          '--disponibilidad',DispPath,
                                          '--hoy','2026-11-30'],
                            replan_cli_json(ReplanArgs, CodeR, StderrR, DictReplan),
                            assertion(CodeR =:= 0),
                            (   CodeR =\= 0 ->
                                format(user_error, 'replan fallo (~w): ~s~n', [CodeR, StderrR])
                            ;   true
                            ),
                            get_dict(dias, DictReplan, DiasReplan),
                            include(fecha_mayor_igual("2026-11-30"), DiasReplan, DiasRest),
                            DiasRest \== [],
                            maplist(carga_ok, DiasReplan),
                            items_de_dias(DiasRest, ItemsRest),
                            % 1. Cada pendiente concreto de un dia pasado queda asignado
                            %    en un dia >= hoy del replan.
                            forall(member(Id, PendientesIds), asignado_en(DiasRest, Id)),
                            % 2. Ningun hecho se reasigna a los dias restantes.
                            forall(member(Id, HechosIds), no_asignado_en(DiasRest, Id)),
                            % 3. Un evento antiguo solo puede reaparecer como evento
                            %    regenerado (tipo y motivo de evento), nunca como
                            %    pendiente nuevo o repaso.
                            forall(member(Id, EvAntiguos),
                                   (   asignado_en(DiasRest, Id) ->
                                       once((   member(It, ItemsRest),
                                                get_dict(problema, It, Id),
                                                es_item_evento(It),
                                                motivo_de_evento(It)
                                            ))
                                   ;   true
                                   )),
                            % 4. Hay al menos un evento regenerado en la ventana restante.
                            (   hay_evento_regenerado(DiasRest) -> true
                            ;   format(user_error, 'no hay evento regenerado en la ventana~n'),
                                assertion(false)
                            ),
                            % 5. Sin duplicados dentro de la ventana reasignada.
                            problemas_de_items(ItemsRest, IdsRest0),
                            sin_duplicados(IdsRest0)
                        ),
                        (   catch(close(PVStream), _, true),
                            delete_file(PlanVigPath)
                        )
                    )
                ),
                (   catch(close(DStream), _, true),
                    delete_file(DispPath)
                )
            )
        ),
        (   catch(close(HistStream), _, true),
            delete_file(HistPath)
        )).

% ---------------------------------------------------------------------------
% AC3: carga_ajustada_a_disponibilidad
% ---------------------------------------------------------------------------
test(carga_ajustada_a_disponibilidad) :-
    args_base_14(Args),
    plan_cli_json(Args, CodeP, _StderrP, DictVig),
    assertion(CodeP =:= 0),
    setup_call_cleanup(
        tmp_file_stream(utf8, PlanVigPath, PVStream),
        (   catch(close(PVStream), _, true),
            escribir_json_en_path(DictVig, PlanVigPath),
            setup_call_cleanup(
                tmp_file_stream(utf8, DispPath, DStream),
                (   catch(close(DStream), _, true),
                    escribir_texto_en_path('fecha,minutos\n2026-11-30,30\n2026-12-02,90\n',
                                           DispPath),
                    ReplanArgs = ['--plan-vigente',PlanVigPath,
                                  '--catalogo','tests/fixtures/catalogo_plan.json',
                                  '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                  '--historial','tests/fixtures/historial_fallos.csv',
                                  '--disponibilidad',DispPath,
                                  '--hoy','2026-11-30'],
                    replan_cli_json(ReplanArgs, CodeR, _StderrR, DictReplan),
                    assertion(CodeR =:= 0),
                    (   CodeR =\= 0 ->
                        format(user_error, 'replan fallo: ~n')
                    ;   true
                    ),
                    get_dict(dias, DictReplan, DiasReplan),
                    % El dia con disponibilidad recortada no se pasa de 30.
                    (   once((   member(D, DiasReplan),
                                get_dict(fecha, D, "2026-11-30"),
                                get_dict(disponible, D, 30),
                                get_dict(carga, D, Carga),
                                Carga =< 30
                            )) -> true
                    ;   assertion(false)
                    ),
                    maplist(carga_ok, DiasReplan)
                ),
                (   catch(close(DStream), _, true),
                    delete_file(DispPath)
                )
            )
        ),
        (   catch(close(PVStream), _, true),
            delete_file(PlanVigPath)
        )).

% ---------------------------------------------------------------------------
% AC4: replan_cumple_restricciones
% ---------------------------------------------------------------------------
test(replan_cumple_restricciones) :-
    args_base_14(Args),
    plan_cli_json(Args, CodeP, _StderrP, DictVig),
    assertion(CodeP =:= 0),
    setup_call_cleanup(
        tmp_file_stream(utf8, PlanVigPath, PVStream),
        (   catch(close(PVStream), _, true),
            escribir_json_en_path(DictVig, PlanVigPath),
            ReplanArgs = ['--plan-vigente',PlanVigPath,
                          '--catalogo','tests/fixtures/catalogo_plan.json',
                          '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                          '--historial','tests/fixtures/historial_fallos.csv',
                          '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                          '--hoy','2026-11-30'],
            replan_cli_json(ReplanArgs, CodeR, StderrR, DictReplan),
            assertion(CodeR =:= 0),
            (   CodeR =\= 0 ->
                format(user_error, 'replan fallo (~w): ~s~n', [CodeR, StderrR])
            ;   true
            ),
            get_dict(dias, DictReplan, DiasReplan),
            maplist(carga_ok, DiasReplan),
            include(fecha_mayor_igual("2026-11-30"), DiasReplan, DiasRest),
            % Sin problemas repetidos dentro de la ventana reasignada.
            items_de_dias(DiasRest, ItemsRest),
            problemas_de_items(ItemsRest, ProblemasRest),
            sort(ProblemasRest, ProblemasSinDup),
            length(ProblemasRest, LTotal),
            length(ProblemasSinDup, LSinDup),
            assertion(LTotal =:= LSinDup),
            % Un dia no lleva simulacro y verificacion a la vez.
            tipos_por_dia_diferentes(DiasReplan)
        ),
        (   catch(close(PVStream), _, true),
            delete_file(PlanVigPath)
        )).

% ---------------------------------------------------------------------------
% AC5: pendientes_priorizan_debiles_y_repasos
%   Endurecido: con disponibilidad restante muy justa y pendientes de los tres
%   tipos (repaso, tema debil y normales), los repasos y el debil se asignan
%   antes que los normales, ningun candidato nuevo del catalogo entra en la
%   ventana (no puede desplazar a un pendiente), los que no caben salen en
%   avisos y el codigo de salida es 0.
% ---------------------------------------------------------------------------
test(pendientes_priorizan_debiles_y_repasos) :-
    args_base_14(Args),
    plan_cli_json(Args, CodeP, StderrP, DictVig),
    assertion(CodeP =:= 0),
    (   CodeP =\= 0 ->
        format(user_error, 'plan fallo (~w): ~s~n', [CodeP, StderrP])
    ;   true
    ),
    get_dict(dias, DictVig, DiasVig),
    items_de_dias(DiasVig, ItemsVig),
    % Pool de pendientes reasignables: pendientes que no son de evento (los
    % items de evento se descartan y se regeneran, no se reasignan).
    include(pendiente_reasignable, ItemsVig, PendientesVig),
    problemas_de_items(PendientesVig, Pool0),
    sort(Pool0, Pool),
    Pool \== [],
    % Pendientes de los dias anteriores al hoy del replan.
    include(fecha_menor("2026-11-30"), DiasVig, PasadosVig),
    items_de_dias(PasadosVig, ItemsPasadosVig),
    include(pendiente_reasignable, ItemsPasadosVig, PendPasadosVig),
    problemas_de_items(PendPasadosVig, PendPasadosIds0),
    sort(PendPasadosIds0, PendPasadosIds),
    PendPasadosIds \== [],
    % Los tres tipos estan presentes: repaso, tema debil y normal.
    include(es_item_repaso, PendientesVig, RepasosVig),
    RepasosVig \== [],
    include(item_debil, ItemsVig, DebilesVig),
    DebilesVig \== [],
    include(item_normal, ItemsVig, NormalesVig),
    NormalesVig \== [],
    setup_call_cleanup(
        tmp_file_stream(utf8, PlanVigPath, PVStream),
        (   catch(close(PVStream), _, true),
            escribir_json_en_path(DictVig, PlanVigPath),
            % Disponibilidad muy justa: 2 dias de 60 minutos (2 x 60 = 120).
            setup_call_cleanup(
                tmp_file_stream(utf8, DispPath, DStream),
                (   catch(close(DStream), _, true),
                    escribir_texto_en_path('fecha,minutos\n2026-11-30,60\n2026-12-01,60\n',
                                           DispPath),
                    ReplanArgs = ['--plan-vigente',PlanVigPath,
                                  '--catalogo','tests/fixtures/catalogo_plan.json',
                                  '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                  '--historial','tests/fixtures/historial_fallos.csv',
                                  '--disponibilidad',DispPath,
                                  '--hoy','2026-11-30',
                                  '--dias','2'],
                    replan_cli_json(ReplanArgs, CodeR, StderrR, DictReplan),
                    assertion(CodeR =:= 0),
                    (   CodeR =\= 0 ->
                        format(user_error, 'replan fallo (~w): ~s~n', [CodeR, StderrR])
                    ;   true
                    ),
                    get_dict(dias, DictReplan, DiasReplan),
                    get_dict(avisos, DictReplan, Avisos),
                    include(fecha_mayor_igual("2026-11-30"), DiasReplan, DiasRest),
                    length(DiasRest, LR2),
                    assertion(LR2 =:= 2),
                    maplist(carga_ok, DiasReplan),
                    maplist(carga_coherente, DiasRest),
                    items_de_dias(DiasRest, ItemsRest),
                    problemas_de_items(ItemsRest, Asignados0),
                    sort(Asignados0, Asignados),
                    sin_duplicados(Asignados0),
                    Asignados \== [],
                    % 1. Todo lo asignado en la ventana es un pendiente: ningun
                    %    candidato nuevo del catalogo entra ni desplaza.
                    forall(member(Id, Asignados), memberchk(Id, Pool)),
                    % 2. Se asignan repasos y al menos un pendiente de tema debil.
                    include(es_item_repaso, ItemsRest, RepAsig),
                    RepAsig \== [],
                    include(item_debil, ItemsRest, DebAsig),
                    DebAsig \== [],
                    % 3. Repasos y debiles caen en dias anteriores o iguales a
                    %    los de cualquier normal asignado (repaso/debil primero).
                    include(item_normal, ItemsRest, NorAsig),
                    forall(member(ItN, NorAsig),
                           (   get_dict(problema, ItN, IdN),
                               dia_que_asigna(DiasRest, IdN, DN),
                               forall(member(ItP, RepAsig),
                                      (   get_dict(problema, ItP, IdP),
                                          dia_que_asigna(DiasRest, IdP, DP),
                                          assertion(DP =< DN)
                                      )),
                               forall(member(ItD, DebAsig),
                                      (   get_dict(problema, ItD, IdD),
                                          dia_que_asigna(DiasRest, IdD, DD),
                                          assertion(DD =< DN)
                                      ))
                           )),
                    %    avisos son de pendientes).
                    forall(member(Id, Pool),
                           (   asignado_en(DiasRest, Id) -> true
                           ;   aviso_menciona(Avisos, Id) -> true
                           ;   format(user_error, 'pendiente sin aviso: ~w~n', [Id]),
                               assertion(false)
                           )),
                    forall(member(A, Avisos), aviso_es_pendiente(A))
                ),
                (   catch(close(DStream), _, true),
                    delete_file(DispPath)
                )
            )
        ),
        (   catch(close(PVStream), _, true),
            delete_file(PlanVigPath)
        )).

% ---------------------------------------------------------------------------
% AC6: replan_replanificable (composabilidad + determinismo)
% ---------------------------------------------------------------------------
test(replan_replanificable) :-
    args_base_14(Args),
    plan_cli_json(Args, CodeP, _StderrP, DictVig),
    assertion(CodeP =:= 0),
    setup_call_cleanup(
        tmp_file_stream(utf8, PlanVigPath, PVStream),
        (   catch(close(PVStream), _, true),
            escribir_json_en_path(DictVig, PlanVigPath),
            ReplanArgs1 = ['--plan-vigente',PlanVigPath,
                           '--catalogo','tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                           '--historial','tests/fixtures/historial_fallos.csv',
                           '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                           '--hoy','2026-11-30'],
            replan_cli_json(ReplanArgs1, Code1, Stderr1, DictReplan1),
            assertion(Code1 =:= 0),
            (   Code1 =\= 0 -> format(user_error, 'replan1 fallo (~w): ~s~n', [Code1, Stderr1]) ; true ),
            setup_call_cleanup(
                tmp_file_stream(utf8, PlanVig2Path, PV2Stream),
                (   catch(close(PV2Stream), _, true),
                    escribir_json_en_path(DictReplan1, PlanVig2Path),
                    ReplanArgs2 = ['--plan-vigente',PlanVig2Path,
                                   '--catalogo','tests/fixtures/catalogo_plan.json',
                                   '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                   '--historial','tests/fixtures/historial_fallos.csv',
                                   '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                                   '--hoy','2026-12-02'],
                    replan_cli_json(ReplanArgs2, Code2, Stderr2, DictReplan2),
                    assertion(Code2 =:= 0),
                    (   Code2 =\= 0 -> format(user_error, 'replan2 fallo (~w): ~s~n', [Code2, Stderr2]) ; true ),
                    get_dict(dias, DictReplan1, Dias1),
                    get_dict(dias, DictReplan2, Dias2),
                    include(fecha_menor("2026-12-02"), Dias1, Pasados1),
                    include(fecha_menor("2026-12-02"), Dias2, Pasados2),
                    dias_iguales(Pasados1, Pasados2)
                ),
                (   catch(close(PV2Stream), _, true),
                    delete_file(PlanVig2Path)
                )
            ),
            % Mismos bytes en dos ejecuciones identicas (determinismo).
            setup_call_cleanup(
                tmp_file_stream(utf8, SalidaFija, SFStream),
                (   catch(close(SFStream), _, true),
                    delete_file(SalidaFija),
                    replan_en_ruta(SalidaFija, ReplanArgs1, CodeA, StA, BytesA),
                    assertion(CodeA =:= 0),
                    (   CodeA =\= 0 -> format(user_error, 'run1 fallo (~w): ~s~n', [CodeA, StA]) ; true ),
                    replan_en_ruta(SalidaFija, ReplanArgs1, CodeB, StB, BytesB),
                    assertion(CodeB =:= 0),
                    (   CodeB =\= 0 -> format(user_error, 'run2 fallo (~w): ~s~n', [CodeB, StB]) ; true ),
                    assertion(BytesA == BytesB),
                    assertion(BytesA \== ""),
                    delete_file(SalidaFija)
                ),
                (   catch(close(SFStream), _, true),
                    true
                )
            )
        ),
        (   catch(close(PVStream), _, true),
            delete_file(PlanVigPath)
        )).

% ---------------------------------------------------------------------------
% AC7: replan_sin_hoy_error
% ---------------------------------------------------------------------------
test(replan_sin_hoy_error) :-
    args_base_14(Args),
    plan_cli_json(Args, CodeP, _StderrP, DictVig),
    assertion(CodeP =:= 0),
    setup_call_cleanup(
        tmp_file_stream(utf8, PlanVigPath, PVStream),
        (   catch(close(PVStream), _, true),
            escribir_json_en_path(DictVig, PlanVigPath),
            replan_cli_json(['--plan-vigente',PlanVigPath], Code1, Stderr1, _D1),
            assertion(Code1 =:= 1),
            (   sub_string(Stderr1, _, _, _, 'error:') -> true
            ;   format(user_error, 'esperaba error: en stderr, obtuve: ~s~n', [Stderr1]),
                assertion(false)
            ),
            replan_cli_json(['--plan-vigente',PlanVigPath,'--hoy','2026-02-31'],
                            Code2, Stderr2, _D2),
            assertion(Code2 =:= 1),
            (   sub_string(Stderr2, _, _, _, 'error:') -> true
            ;   assertion(false)
            ),
            replan_cli_json(['--plan-vigente',PlanVigPath,'--hoy','2026-11-23','--dias','0'],
                            Code3, Stderr3, _D3),
            assertion(Code3 =:= 1),
            (   sub_string(Stderr3, _, _, _, 'error:') -> true
            ;   assertion(false)
            ),
            replan_cli_json(['--plan-vigente',PlanVigPath,'--hoy','2026-12-07'],
                            Code4, Stderr4, _D4),
            assertion(Code4 =:= 1),
            (   sub_string(Stderr4, _, _, _, 'error:') -> true
            ;   assertion(false)
            )
        ),
        (   catch(close(PVStream), _, true),
            delete_file(PlanVigPath)
        )).

:- end_tests(replanificacion).