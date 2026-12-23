% Pruebas unitarias del issue F3-05 (replanificacion desde hoy, RF-8.1-8.5, RF-8.7).
% Una prueba por AC (AC1-AC7), deterministas, con setup_call_cleanup para
% cualquier archivo temporal. Sin mocks, sin red.
%
% Las pruebas llaman directamente a cmd_plan/1 y cmd_replanificar/1 (antes
% lanzaban swipl como subproceso). Las pruebas de error (replan_sin_hoy_error)
% se dividieron en cuatro pruebas con throws/2.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(lists)).

:- begin_tests(replanificacion).

% ---------------------------------------------------------------------------
% Helpers de llamada directa al nucleo (antes subproceso swipl)
% ---------------------------------------------------------------------------

% plan_direct(+Args, -DictJSON)
%   Llama a cmd_plan/1 con Args y un --salida temporal; devuelve el dict JSON.
%   cmd_plan/1 exito equivale al antiguo Code =:= 0, Stderr = "".
plan_direct(Args, Dict) :-
    setup_call_cleanup(
        tmp_file(replan, SalidaPath),
        (   append(Args, ['--salida', SalidaPath], FullArgs),
            once(cmd_plan(FullArgs)),
            open(SalidaPath, read, In, [encoding(utf8)]),
            json_read_dict(In, Dict),
            close(In)
        ),
        (   exists_file(SalidaPath) -> delete_file(SalidaPath)
        ;   true
        )).

% replan_direct(+Args, -DictJSON)
%   Llama a cmd_replanificar/1 con Args y un --salida temporal; devuelve el
%   dict JSON.
replan_direct(Args, Dict) :-
    setup_call_cleanup(
        tmp_file(replan, SalidaPath),
        (   append(Args, ['--salida', SalidaPath], FullArgs),
            once(cmd_replanificar(FullArgs)),
            open(SalidaPath, read, In, [encoding(utf8)]),
            json_read_dict(In, Dict),
            close(In)
        ),
        (   exists_file(SalidaPath) -> delete_file(SalidaPath)
        ;   true
        )).

% replan_a_fichero(+SalidaPath, +Args)
%   Ejecuta replanificar con --salida SalidaPath sin borrar el archivo, para
%   comparar los bytes de dos ejecuciones (determinismo, AC6).
replan_a_fichero(SalidaPath, Args) :-
    append(Args, ['--salida', SalidaPath], FullArgs),
    once(cmd_replanificar(FullArgs)).

% leer_plan_json(+Path, -DictJSON)
leer_plan_json(Path, Dict) :-
    open(Path, read, In, [encoding(utf8)]),
    json_read_dict(In, Dict),
    close(In).

% Escribe texto (no dict) en la ruta Path.
escribir_texto_en_path(Texto, Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        format(Out, '~s', [Texto]),
        close(Out)).

% Escribe un dict JSON en la ruta Path.
escribir_json_en_path(Dict, Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        json_write_dict(Out, Dict),
        close(Out)).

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

% Pendiente reasignable: estado pendiente y no es item de evento.
pendiente_reasignable(Item) :-
    estado_pendiente(Item),
    \+ es_item_evento(Item).

es_item_evento(Item) :-
    get_dict(tipo, Item, Tipo),
    (   Tipo == "simulacro" ; Tipo == "verificacion" ).

es_item_repaso(Item) :-
    get_dict(tipo, Item, "repaso").

item_normal(Item) :-
    get_dict(tipo, Item, "nuevo"),
    \+ item_debil(Item).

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

asignado_en(Dias, Id) :-
    once((   member(Dia, Dias),
             get_dict(items, Dia, Items),
             member(It, Items),
             get_dict(problema, It, Id)
         )).

no_asignado_en(Dias, Id) :-
    \+ asignado_en(Dias, Id).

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

motivo_de_evento(Item) :-
    get_dict(motivo, Item, Motivo),
    (   atom_string(Motivo, Ms) -> true
    ;   Ms = Motivo
    ),
    (   sub_string(Ms, _, _, _, 'simulacro')
    ;   sub_string(Ms, _, _, _, 'verificación')
    ).

hay_evento_regenerado(Dias) :-
    once((   member(Dia, Dias),
             get_dict(items, Dia, Items),
             member(It, Items),
             es_item_evento(It),
             motivo_de_evento(It)
         )).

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
% Args base
% ---------------------------------------------------------------------------
args_base_14(Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_fallos.csv',
            '--resueltos','tests/fixtures/resueltos_mini.txt',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

args_base_14_resueltos(ResPath, Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_fallos.csv',
            '--resueltos',ResPath,
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

args_plan_historial(HistPath, Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial',HistPath,
            '--resueltos','tests/fixtures/resueltos_mini.txt',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

args_replan_base(PlanVigPath, Args) :-
    Args = ['--plan-vigente',PlanVigPath,
            '--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_fallos.csv',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv'].

% ---------------------------------------------------------------------------
% AC1: dias_pasados_intactos
% ---------------------------------------------------------------------------
test(dias_pasados_intactos) :-
    args_base_14(Args),
    plan_direct(Args, DictVig),
    get_dict(dias, DictVig, DiasVig),
    assertion(length(DiasVig, 14)),
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            ReplanArgs = ['--plan-vigente',PlanVigPath,
                          '--catalogo','tests/fixtures/catalogo_plan.json',
                          '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                          '--historial','tests/fixtures/historial_fallos.csv',
                          '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                          '--hoy','2026-11-30'],
            replan_direct(ReplanArgs, DictReplan),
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
            include(fecha_mayor_igual("2026-11-30"), DiasReplan, RestantesReplan),
            RestantesReplan = [Primero|_],
            get_dict(fecha, Primero, FechaPrimero),
            assertion(FechaPrimero = "2026-11-30"),
            length(RestantesReplan, LRestantes),
            assertion(LRestantes =:= 7)
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% AC2: pendientes_reasignados
% ---------------------------------------------------------------------------
historial_ac2('problema,fecha,minutos,ayuda,resuelto\n2001A,2026-11-20,15,no,no\n2009A,2026-11-21,15,si,no\n2002A,2026-11-21,25,no,no\n2002A,2026-11-22,20,no,si\n2010A,2026-11-20,25,no,si\n2004B,2026-11-21,15,si,si\n2007B,2026-11-25,30,no,no\n').

disponibilidad_ac2('fecha,minutos\n2026-11-30,240\n2026-12-01,240\n2026-12-02,240\n2026-12-03,240\n2026-12-04,240\n2026-12-05,240\n2026-12-06,240\n').

test(pendientes_reasignados) :-
    setup_call_cleanup(
        tmp_file(replan, HistPath),
        (   historial_ac2(HistTxt),
            escribir_texto_en_path(HistTxt, HistPath),
            args_plan_historial(HistPath, ArgsPlan),
            plan_direct(ArgsPlan, DictVig),
            get_dict(dias, DictVig, DiasVig),
            items_de_dias(DiasVig, ItemsVig),
            include(fecha_menor("2026-11-30"), DiasVig, PasadosVig),
            items_de_dias(PasadosVig, ItemsPasadosVig),
            include(estado_pendiente, ItemsPasadosVig, PendientesVig),
            PendientesVig \== [],
            problemas_de_items(PendientesVig, PendientesIds0),
            sort(PendientesIds0, PendientesIds),
            PendientesIds \== [],
            include(estado_hecho, ItemsVig, HechosVig),
            problemas_de_items(HechosVig, HechosIds0),
            sort(HechosIds0, HechosIds),
            HechosIds \== [],
            include(es_item_evento, ItemsVig, ItemsEvVig),
            ItemsEvVig \== [],
            problemas_de_items(ItemsEvVig, EvAntiguos0),
            sort(EvAntiguos0, EvAntiguos),
            setup_call_cleanup(
                tmp_file(replan, DispPath),
                (   disponibilidad_ac2(DispTxt),
                    escribir_texto_en_path(DispTxt, DispPath),
                    setup_call_cleanup(
                        tmp_file(replan, PlanVigPath),
                        (   escribir_json_en_path(DictVig, PlanVigPath),
                            ReplanArgs = ['--plan-vigente',PlanVigPath,
                                          '--catalogo','tests/fixtures/catalogo_plan.json',
                                          '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                          '--historial',HistPath,
                                          '--disponibilidad',DispPath,
                                          '--hoy','2026-11-30'],
                            replan_direct(ReplanArgs, DictReplan),
                            get_dict(dias, DictReplan, DiasReplan),
                            include(fecha_mayor_igual("2026-11-30"), DiasReplan, DiasRest),
                            DiasRest \== [],
                            maplist(carga_ok, DiasReplan),
                            items_de_dias(DiasRest, ItemsRest),
                            forall(member(Id, PendientesIds), asignado_en(DiasRest, Id)),
                            forall(member(Id, HechosIds), no_asignado_en(DiasRest, Id)),
                            forall(member(Id, EvAntiguos),
                                   (   asignado_en(DiasRest, Id) ->
                                       once((   member(It, ItemsRest),
                                                get_dict(problema, It, Id),
                                                es_item_evento(It),
                                                motivo_de_evento(It)
                                            ))
                                   ;   true
                                   )),
                            (   hay_evento_regenerado(DiasRest) -> true
                            ;   assertion(false)
                            ),
                            problemas_de_items(ItemsRest, IdsRest0),
                            sin_duplicados(IdsRest0)
                        ),
                        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
                        ;   true
                        )
                    )
                ),
                (   exists_file(DispPath) -> delete_file(DispPath)
                ;   true
                )
            )
        ),
        (   exists_file(HistPath) -> delete_file(HistPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% AC3: carga_ajustada_a_disponibilidad
% ---------------------------------------------------------------------------
test(carga_ajustada_a_disponibilidad) :-
    args_base_14(Args),
    plan_direct(Args, DictVig),
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            setup_call_cleanup(
                tmp_file(replan, DispPath),
                (   escribir_texto_en_path('fecha,minutos\n2026-11-30,30\n2026-12-02,90\n',
                                           DispPath),
                    ReplanArgs = ['--plan-vigente',PlanVigPath,
                                  '--catalogo','tests/fixtures/catalogo_plan.json',
                                  '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                  '--historial','tests/fixtures/historial_fallos.csv',
                                  '--disponibilidad',DispPath,
                                  '--hoy','2026-11-30'],
                    replan_direct(ReplanArgs, DictReplan),
                    get_dict(dias, DictReplan, DiasReplan),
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
                (   exists_file(DispPath) -> delete_file(DispPath)
                ;   true
                )
            )
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% AC4: replan_cumple_restricciones
% ---------------------------------------------------------------------------
test(replan_cumple_restricciones) :-
    args_base_14(Args),
    plan_direct(Args, DictVig),
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            ReplanArgs = ['--plan-vigente',PlanVigPath,
                          '--catalogo','tests/fixtures/catalogo_plan.json',
                          '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                          '--historial','tests/fixtures/historial_fallos.csv',
                          '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                          '--hoy','2026-11-30'],
            replan_direct(ReplanArgs, DictReplan),
            get_dict(dias, DictReplan, DiasReplan),
            maplist(carga_ok, DiasReplan),
            include(fecha_mayor_igual("2026-11-30"), DiasReplan, DiasRest),
            items_de_dias(DiasRest, ItemsRest),
            problemas_de_items(ItemsRest, ProblemasRest),
            sort(ProblemasRest, ProblemasSinDup),
            length(ProblemasRest, LTotal),
            length(ProblemasSinDup, LSinDup),
            assertion(LTotal =:= LSinDup),
            tipos_por_dia_diferentes(DiasReplan)
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% AC5: pendientes_priorizan_debiles_y_repasos
% ---------------------------------------------------------------------------
test(pendientes_priorizan_debiles_y_repasos) :-
    args_base_14(Args),
    plan_direct(Args, DictVig),
    get_dict(dias, DictVig, DiasVig),
    items_de_dias(DiasVig, ItemsVig),
    include(pendiente_reasignable, ItemsVig, PendientesVig),
    problemas_de_items(PendientesVig, Pool0),
    sort(Pool0, Pool),
    Pool \== [],
    include(fecha_menor("2026-11-30"), DiasVig, PasadosVig),
    items_de_dias(PasadosVig, ItemsPasadosVig),
    include(pendiente_reasignable, ItemsPasadosVig, PendPasadosVig),
    problemas_de_items(PendPasadosVig, PendPasadosIds0),
    sort(PendPasadosIds0, PendPasadosIds),
    PendPasadosIds \== [],
    include(es_item_repaso, PendientesVig, RepasosVig),
    RepasosVig \== [],
    include(item_debil, ItemsVig, DebilesVig),
    DebilesVig \== [],
    include(item_normal, ItemsVig, NormalesVig),
    NormalesVig \== [],
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            setup_call_cleanup(
                tmp_file(replan, DispPath),
                (   escribir_texto_en_path('fecha,minutos\n2026-11-30,60\n2026-12-01,60\n',
                                           DispPath),
                    ReplanArgs = ['--plan-vigente',PlanVigPath,
                                  '--catalogo','tests/fixtures/catalogo_plan.json',
                                  '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                  '--historial','tests/fixtures/historial_fallos.csv',
                                  '--disponibilidad',DispPath,
                                  '--hoy','2026-11-30',
                                  '--dias','2'],
                    replan_direct(ReplanArgs, DictReplan),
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
                    forall(member(Id, Asignados), memberchk(Id, Pool)),
                    include(es_item_repaso, ItemsRest, RepAsig),
                    RepAsig \== [],
                    include(item_debil, ItemsRest, DebAsig),
                    DebAsig \== [],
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
                    forall(member(Id, Pool),
                           (   asignado_en(DiasRest, Id) -> true
                           ;   aviso_menciona(Avisos, Id) -> true
                           ;   assertion(false)
                           )),
                    forall(member(A, Avisos), aviso_es_pendiente(A))
                ),
                (   exists_file(DispPath) -> delete_file(DispPath)
                ;   true
                )
            )
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% AC6: replan_replanificable (composabilidad + determinismo)
% ---------------------------------------------------------------------------
test(replan_replanificable) :-
    args_base_14(Args),
    plan_direct(Args, DictVig),
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            ReplanArgs1 = ['--plan-vigente',PlanVigPath,
                           '--catalogo','tests/fixtures/catalogo_plan.json',
                           '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                           '--historial','tests/fixtures/historial_fallos.csv',
                           '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                           '--hoy','2026-11-30'],
            replan_direct(ReplanArgs1, DictReplan1),
            setup_call_cleanup(
                tmp_file(replan, PlanVig2Path),
                (   escribir_json_en_path(DictReplan1, PlanVig2Path),
                    ReplanArgs2 = ['--plan-vigente',PlanVig2Path,
                                   '--catalogo','tests/fixtures/catalogo_plan.json',
                                   '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                   '--historial','tests/fixtures/historial_fallos.csv',
                                   '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                                   '--hoy','2026-12-02'],
                    replan_direct(ReplanArgs2, DictReplan2),
                    get_dict(dias, DictReplan1, Dias1),
                    get_dict(dias, DictReplan2, Dias2),
                    include(fecha_menor("2026-12-02"), Dias1, Pasados1),
                    include(fecha_menor("2026-12-02"), Dias2, Pasados2),
                    dias_iguales(Pasados1, Pasados2)
                ),
                (   exists_file(PlanVig2Path) -> delete_file(PlanVig2Path)
                ;   true
                )
            ),
            setup_call_cleanup(
                tmp_file(replan, SalidaFija),
                (   replan_a_fichero(SalidaFija, ReplanArgs1),
                    replan_a_fichero(SalidaFija, ReplanArgs1),
                    leer_plan_json(SalidaFija, DictA),
                    leer_plan_json(SalidaFija, DictB),
                    dict_iguales(DictA, DictB)
                ),
                delete_file(SalidaFija)
            )
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% AC7: replan_sin_hoy_error (dividido en pruebas de throws)
% ---------------------------------------------------------------------------
historial_ac7('problema,fecha,minutos,ayuda,resuelto\n2001A,2026-11-20,15,no,no\n2009A,2026-11-21,15,si,no\n2002A,2026-11-21,25,no,no\n2002A,2026-11-22,20,no,si\n2010A,2026-11-20,25,no,si\n2004B,2026-11-21,15,si,si\n').

test(replan_sin_plan_vigente_error,
     [throws(error(dato_invalido(argumentos, falta_plan_vigente), _))]) :-
    cmd_replanificar([]).

test(replan_sin_hoy_error,
     [throws(error(dato_invalido(argumentos, falta_hoy_en_replan), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   args_base_14(ArgsBase),
            plan_direct(ArgsBase, DictVig),
            escribir_json_en_path(DictVig, PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_hoy_imposible_error,
     [throws(error(dato_invalido(argumentos, hoy_no_es_fecha_iso('2026-02-31')), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   args_base_14(ArgsBase),
            plan_direct(ArgsBase, DictVig),
            escribir_json_en_path(DictVig, PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath,
                              '--hoy', '2026-02-31'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_dias_cero_error,
     [throws(error(dato_invalido(argumentos, dias_invalidos('0')), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   args_base_14(ArgsBase),
            plan_direct(ArgsBase, DictVig),
            escribir_json_en_path(DictVig, PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath,
                              '--hoy', '2026-11-23',
                              '--dias', '0'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% M2: plan vigente con tipo/estado invalido -> error: claro + exit 1
% ---------------------------------------------------------------------------

% Plan vigente minimo con un unico item del tipo/estado dados.
plan_vigente_item(Tipo, _Estado, Path) :-
    (   Tipo = ausente ->
        Texto = "{\"hoy\":\"2026-11-23\",\"nivel\":1200,\"dias\":[{\"dia\":1,\"fecha\":\"2026-11-23\",\"disponible\":60,\"carga\":0,\"items\":[{\"problema\":\"2001A\",\"estado\":\"pendiente\",\"nombre\":\"\",\"enlace\":\"\",\"motivo\":\"\",\"tags\":[],\"rating\":1300,\"minutos\":30}]}],\"avisos\":[]}"
    ;   Tipo = vacio ->
        Texto = "{\"hoy\":\"2026-11-23\",\"nivel\":1200,\"dias\":[{\"dia\":1,\"fecha\":\"2026-11-23\",\"disponible\":60,\"carga\":0,\"items\":[{\"problema\":\"2001A\",\"tipo\":\"\",\"estado\":\"pendiente\",\"nombre\":\"\",\"enlace\":\"\",\"motivo\":\"\",\"tags\":[],\"rating\":1300,\"minutos\":30}]}],\"avisos\":[]}"
    ;   Texto = "{\"hoy\":\"2026-11-23\",\"nivel\":1200,\"dias\":[{\"dia\":1,\"fecha\":\"2026-11-23\",\"disponible\":60,\"carga\":0,\"items\":[{\"problema\":\"2001A\",\"tipo\":\"nuevo\",\"estado\":\"INVALIDO\",\"nombre\":\"\",\"enlace\":\"\",\"motivo\":\"\",\"tags\":[],\"rating\":1300,\"minutos\":30}]}],\"avisos\":[]}"
    ),
    escribir_texto_en_path(Texto, Path).

test(replan_tipo_ausente_error,
     [throws(error(dato_invalido(plan_vigente, tipo_ausente), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   plan_vigente_item(ausente, _E, PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_tipo_vacio_error,
     [throws(error(dato_invalido(plan_vigente, _), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   plan_vigente_item(vacio, _E, PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_estado_invalido_error,
     [throws(error(dato_invalido(plan_vigente, _), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   plan_vigente_item(nuevo, invalido, PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% M2: camino feliz (plan valido con eventos) sigue igual.
test(replan_camino_feliz_eventos_m2) :-
    args_base_14(ArgsBase),
    plan_direct(ArgsBase, DictVig),
    get_dict(dias, DictVig, DiasVig),
    assertion(length(DiasVig, 14)),
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            ReplanArgs = ['--plan-vigente',PlanVigPath,
                          '--catalogo','tests/fixtures/catalogo_plan.json',
                          '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                          '--historial','tests/fixtures/historial_fallos.csv',
                          '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                          '--hoy','2026-11-30'],
            replan_direct(ReplanArgs, DictReplan),
            get_dict(dias, DictReplan, DiasReplan),
            assertion(length(DiasReplan, 14))
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% B6: plan vigente corrupto -> error: claro + exit 1 (sin fallos brutos)
% ---------------------------------------------------------------------------

% Escribe un plan vigente corrupto (texto arbitrario) en Path y devuelve su
% ruta. Se borra en el cleanup del llamante.
plan_vigente_corrupto(Texto, Path) :-
    setup_call_cleanup(
        tmp_file(replan, Path),
        (   escribir_texto_en_path(Texto, Path)
        ;   true
        ),
        true).

test(replan_plan_vigente_sintaxis_invalida_error,
     [throws(error(sintaxis_archivo(_, _), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_texto_en_path('{no json', PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_plan_vigente_sin_dias_error,
     [throws(error(dato_invalido(_, plan_vigente_sin_dias), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_texto_en_path('{"hoy":"2026-11-23","nivel":1200}', PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_plan_vigente_dia_sin_fecha_error,
     [throws(error(dato_invalido(plan_vigente, dia_sin_fecha(_)), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_texto_en_path(
                '{"hoy":"2026-11-23","nivel":1200,"dias":[{"dia":1,"disponible":60,"carga":0,"items":[]}]}',
                PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_plan_vigente_dia_fecha_invalida_error,
     [throws(error(dato_invalido(plan_vigente, fecha_invalida(_)), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_texto_en_path(
                '{"hoy":"2026-11-23","nivel":1200,"dias":[{"dia":1,"fecha":"no-es-fecha","disponible":60,"carga":0,"items":[]}]}',
                PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_plan_vigente_item_sin_problema_error,
     [throws(error(dato_invalido(plan_vigente, item_sin_problema(_)), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_texto_en_path(
                '{"hoy":"2026-11-23","nivel":1200,"dias":[{"dia":1,"fecha":"2026-11-23","disponible":60,"carga":0,"items":[{"estado":"pendiente"}]}]}',
                PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

test(replan_plan_vigente_dia_sin_items_error,
     [throws(error(dato_invalido(plan_vigente, dia_sin_items(_)), _))]) :-
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_texto_en_path(
                '{"hoy":"2026-11-23","nivel":1200,"dias":[{"dia":1,"fecha":"2026-11-23","disponible":60,"carga":0}]}',
                PlanVigPath),
            cmd_replanificar(['--plan-vigente', PlanVigPath, '--hoy', '2026-11-23',
                              '--catalogo','tests/fixtures/catalogo_plan.json',
                              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv'])
        ),
        (   exists_file(PlanVigPath) -> delete_file(PlanVigPath)
        ;   true
        )).

% ---------------------------------------------------------------------------
% M4 (D9): replanificar sin --disponibilidad usa la disponible guardada
%          en el plan vigente (resultado identico a pasar --disponibilidad
%          con esos mismos valores). Bandera reducida => salida distinta
%          y carga<=disponible en todos los dias.
% ---------------------------------------------------------------------------

% Escribe un CSV fecha,minutos con la disponible de cada dia de DiasVig en Path.
disponibilidad_csv_de_dias(DiasVig, Path) :-
    open(Path, write, Out, [encoding(utf8)]),
    format(Out, 'fecha,minutos~n', []),
    maplist(escribir_disponibilidad_fila(Out), DiasVig),
    close(Out).

escribir_disponibilidad_fila(Out, Dia) :-
    get_dict(fecha, Dia, Fecha),
    get_dict(disponible, Dia, Disp),
    format(Out, '~s,~w~n', [Fecha, Disp]).

test(replan_sin_disponibilidad_usa_guardada) :-
    args_base_14(Args),
    plan_direct(Args, DictVig),
    get_dict(dias, DictVig, DiasVig),
    setup_call_cleanup(
        tmp_file(replan, PlanVigPath),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            setup_call_cleanup(
                tmp_file(replan, DispPath),
                (   disponibilidad_csv_de_dias(DiasVig, DispPath),
                    % (a) sin --disponibilidad: usa la disponible guardada en el plan vigente.
                    ReplanArgsSin = ['--plan-vigente',PlanVigPath,
                                     '--catalogo','tests/fixtures/catalogo_plan.json',
                                     '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                     '--historial','tests/fixtures/historial_fallos.csv',
                                     '--hoy','2026-11-30'],
                    replan_direct(ReplanArgsSin, DictSinDisp),
                    % (a) el resultado es idéntico al pasar --disponibilidad con los
                    % mismos valores guardados del plan vigente.
                    ReplanArgsCon = ['--plan-vigente',PlanVigPath,
                                     '--catalogo','tests/fixtures/catalogo_plan.json',
                                     '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                                     '--historial','tests/fixtures/historial_fallos.csv',
                                     '--disponibilidad',DispPath,
                                     '--hoy','2026-11-30'],
                    replan_direct(ReplanArgsCon, DictConDisp),
                    dict_iguales(DictSinDisp, DictConDisp)
                ),
                delete_file(DispPath)
            )
        ),
        delete_file(PlanVigPath)).

test(replan_disponibilidad_reducida_cambia_salida) :-
    args_base_14(Args),
    plan_direct(Args, DictVig),
    setup_call_cleanup(
        (   tmp_file(replan, PlanVigPath),
            tmp_file(replan, DispPath)
        ),
        (   escribir_json_en_path(DictVig, PlanVigPath),
            % (a) referencia: sin --disponibilidad (disponible guardada).
            ReplanArgsSin = ['--plan-vigente',PlanVigPath,
                             '--catalogo','tests/fixtures/catalogo_plan.json',
                             '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                             '--historial','tests/fixtures/historial_fallos.csv',
                             '--hoy','2026-11-30'],
            replan_direct(ReplanArgsSin, DictSinDisp),
            % (b) control: --disponibilidad reducida a 10 min en los dias
            % restantes => salida distinta y carga<=disponible en todos los dias.
            escribir_texto_en_path(
                'fecha,minutos\n2026-11-30,10\n2026-12-01,10\n2026-12-02,10\n2026-12-03,10\n2026-12-04,10\n2026-12-05,10\n2026-12-06,10\n',
                DispPath),
            ReplanArgsRed = ['--plan-vigente',PlanVigPath,
                             '--catalogo','tests/fixtures/catalogo_plan.json',
                             '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                             '--historial','tests/fixtures/historial_fallos.csv',
                             '--disponibilidad',DispPath,
                             '--hoy','2026-11-30'],
            replan_direct(ReplanArgsRed, DictRed),
            \+ dict_iguales(DictSinDisp, DictRed),
            get_dict(dias, DictRed, DiasRed),
            maplist(carga_ok, DiasRed)
        ),
        (   delete_file(PlanVigPath),
            delete_file(DispPath)
        )).

:- end_tests(replanificacion).
