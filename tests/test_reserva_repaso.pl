% Pruebas unitarias del issue F2-02 (reserva diaria de repasos).
% Una prueba por criterio de aceptacion (AC1-AC4), sin mocks, sin red.
% AC5 (suite completa en verde) se verifica ejecutando tests/all.pl.
%
% Patrones respetados:
%  - Como los tests hermanos (test_preferencias.pl), re-consulta
%    ../config/parametros.pl: fichero autonomo individualmente y limpio en all.pl.
%  - AC4 ejecuta el comando real `src/main.pl plan ... --parametros <temporal>`
%    para verificar que cambiar repaso_pct_max cambia el plan sin tocar src/.
%  - AC3 verifica multiples pases de rellenar_repasos/9 (regresion del bug #1:
%    que ningun ítem del pase 1 desaparece en el pase 2 y que Carga coincide
%    exactamente con la suma de costes de Items).
:- use_module(library(plunit)).
:- use_module(library(process)).
:- use_module(library(json)).
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/pesos.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- consult('../src/plan.pl').
:- consult('../src/preferencias.pl').

catalogo_json_ac4('{"status":"OK","result":{"problems":[{"contestId":2001,"index":"A","name":"Repaso barato uno","rating":900,"tags":["math"]},{"contestId":2001,"index":"B","name":"Repaso barato dos","rating":1000,"tags":["dp"]},{"contestId":6001,"index":"A","name":"Nuevo banda","rating":1400,"tags":["dp"]},{"contestId":6002,"index":"A","name":"Nuevo banda dos","rating":1500,"tags":["math"]}]}}').

:- begin_tests(reserva_repaso).

% ---------------------------------------------------------------------------
% Datos sinteticos (dentro de la prueba)
% ---------------------------------------------------------------------------
% 2 repasos:
%   1850B1 (falló 2026-11-21, rating 1000, limite 20) -> más reciente, va primero
%   1850A  (falló 2026-11-20, rating  800, limite 20) -> segundo
% Orden deseado (descendente por fecha): 1850B1 antes que 1850A.
repasos0([repaso('1850B1','2026-11-21',tiempo,1000,25,[implementation,math]),
          repaso('1850A','2026-11-20',no_resuelto,800,20,[implementation,math])]).

candidatos_nuevos([candidato('1850B2',1300,30,[implementation,math],con_tema),
                   candidato('1850C',1400,45,[dp,greedy],con_tema)]).

fechas_test(['2026-11-23','2026-11-24','2026-11-25','2026-11-26','2026-11-27']).
disponibles_test([0,40,120,200,60]).  % 5 días: 0, 40, 120, 200, 60

repaso_a_cand(Par, repaso(Id,_F,_M,Rating,_Min,Temas),
              candidato(Id,Rating,Coste,Temas,Grupo)) :-
    limite_por_rating(Par, Rating, Coste),
    (   Temas = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ).

% Construye el plan con Nivel=1200 (banda [1300,1400]), Pares=[], Estados=[].
% repasos0 ya viene ordenado: fallado más reciente primero (21-11 antes de 20-11).
plan_con(PlanDias) :-
    cargar_parametros('config/parametros.pl', Par),
    repasos0(R0),
    maplist(repaso_a_cand(Par), R0, Repasos),
    candidatos_nuevos(Cand),
    fechas_test(Fechas),
    disponibles_test(Disp),
    length(Fechas, N),
    asignar_por_preferencia_repasos(Par, N, Fechas, Disp, Cand, Repasos, R0,
                                    [], [], 1200, PlanDias).

% Ítems de un día que son repaso (por identificador).
repaso_items([], []).
repaso_items([candidato(Id,R,C,T,G)|Rest], [candidato(Id,R,C,T,G)|RRest]) :-
    memberchk(Id, ['1850A','1850B1']),
    !,
    repaso_items(Rest, RRest).
repaso_items([_|Rest], RRest) :-
    repaso_items(Rest, RRest).

sum_costes([], 0).
sum_costes([candidato(_,_,C,_,_)|Rest], Total) :-
    sum_costes(Rest, RestTotal),
    Total is C + RestTotal.

items_del_dia(PlanDias, D, Items) :-
    memberchk(dia(D, _F, _Disp, _C, Items), PlanDias).

% Día en que se asignó el candidato Id (patrón de test_desbloqueo.pl). Falla si
% no se asignó.
dia_de([dia(D, _F, _Disp, _C, Items)|_], Id, D) :-
    memberchk(candidato(Id, _R, _M, _T, _G), Items), !.
dia_de([_|PlanDias], Id, D) :-
    dia_de(PlanDias, Id, D).

% ---------------------------------------------------------------------------
% AC1: repasos_no_superan_pct_max
% ---------------------------------------------------------------------------
% El choicepoint remanente del planificador (src/preferencias.pl, fuera de
% alcance de F2-05) se corta aquí: la propiedad del cupo se verifica sobre el
% primer plan válido y la prueba no deja choicepoint.
test(repasos_no_superan_pct_max) :-
    once((plan_con(PlanDias),
          maplist(dia_repasos_ok, PlanDias))),
    !.

dia_repasos_ok(dia(_D,_F,Disponible,_Carga,Items)) :-
    repaso_items(Items, RepItems),
    sum_costes(RepItems, TotalRep),
    Cupo is 40 * Disponible // 100,
    TotalRep =< Cupo.

% Colocación real: día 1 (0 min) sin repasos; día 2 (40 min, cupo 16 < 20) sin
% repasos pese a 40 min libres; día 3 (120 min, cupo 48) con ambos repasos; y
% dentro del día los repasos van ANTES que los nuevos y ordenados (1850B1 antes
% que 1850A).
test(repasos_colocacion_real_ac1) :-
    once((plan_con(PlanDias),
          % Día 1: disponibilidad 0 -> sin repasos.
          items_del_dia(PlanDias, 1, Items1),
          repaso_items(Items1, []),
          % Día 2: disponibilidad 40, cupo 16, un repaso cuesta 20 -> no cabe.
          items_del_dia(PlanDias, 2, Items2),
          repaso_items(Items2, []),
          % Día 3: disponibilidad 120, cupo 48 -> caben los dos (40 <= 48).
          items_del_dia(PlanDias, 3, Items3),
          repaso_items(Items3, Rep3),
          maplist(item_id, Rep3, Ids3),
          Ids3 = ['1850B1','1850A'],
          % Los repasos van antes que los nuevos del día 3.
          Items3 = [candidato('1850B1',_,_,_,_),
                    candidato('1850A',_,_,_,_)|_Nuevos])).

item_id(candidato(Id,_R,_C,_T,_G), Id).

% ---------------------------------------------------------------------------
% AC2: dia_sin_disponibilidad_sin_repasos
% ---------------------------------------------------------------------------
test(dia_sin_disponibilidad_sin_repasos) :-
    plan_con(PlanDias),
    memberchk(dia(1,'2026-11-23',0,Carga,Items), PlanDias),
    Carga =:= 0,
    Items = [].

% ---------------------------------------------------------------------------
% AC3: carga_total_dentro_de_disponibilidad
% ---------------------------------------------------------------------------
test(carga_total_dentro_de_disponibilidad) :-
    once((plan_con(PlanDias),
          maplist(carga_ok, PlanDias),
          % No hay problemas repetidos entre días.
          sin_repetidos_entre_dias(PlanDias),
          % Conviven repasos y nuevos en la carga: día 3 tiene repasos y nuevos.
          items_del_dia(PlanDias, 3, Items3),
          repaso_items(Items3, Rep3),
          Rep3 \== [],
          % Carga coincide exactamente con la suma de costes de Items.
          maplist(carga_coincide_con_items, PlanDias))).

carga_ok(dia(_D,_F,Disponible,Carga,_Items)) :-
    Carga =< Disponible.

carga_coincide_con_items(dia(_D,_F,_Disponible,Carga,Items)) :-
    sum_costes(Items, TotalItems),
    Carga =:= TotalItems.

sin_repetidos_entre_dias(PlanDias) :-
    findall(Id, (member(dia(_, _, _, _, Items), PlanDias),
                 member(candidato(Id, _, _, _, _), Items)), Ids),
    sort(Ids, SinDups),
    length(Ids, N1),
    length(SinDups, N2),
    N1 =:= N2.

% Multiples pases de rellenar_repasos/9 (regresión del defecto de la cláusula
% base de pase_dias_repasos/11 en src/preferencias.pl, que devolvía el sobrante
% como [] y por tanto perdía los candidatos sin colocar: rellenar_repasos/9
% nunca veía SinAsignar1 \== [] y jamás ejecutaba un segundo pasada).
% Escenario real determinista (patrón de test_desbloqueo.pl): 'pa' (tema [a])
% se coloca el día 3 (único día con disponibilidad) y cubre 'a'; 'pb' (tema
% [b], requiere [b-a]) sería elegible desde el día 4, pero los días 4 y 5 tienen
% 0 min, así que 'pb' queda SIN colocar al terminar el pasada 1
% (SinAsignar1 \== []) y rellenar_repasos/9 ejecuta un segundo pasada.
% (El nº de pasadas >= 2 se comprueba con un contador externo en -g; este test
% verifica el resultado final tras el segundo pasada.)
test(multiples_pases_no_pierden_items_ac3) :-
    cargar_parametros('config/parametros.pl', Par),
    once((
    repasos0(R0),
    maplist(repaso_a_cand(Par), R0, Repasos),
    Candidatos = [candidato(pa,1300,30,[a],con_tema),
                  candidato(pb,1300,30,[b],con_tema)],
    Estados = [estado(a, sin_datos), estado(b, sin_datos)],
    Pares = [b-a],
    Fechas = ['2026-11-23','2026-11-24','2026-11-25','2026-11-26','2026-11-27'],
    Disp = [0,0,130,0,0],
    length(Fechas, N),
    asignar_por_preferencia_repasos(Par, N, Fechas, Disp, Candidatos, Repasos,
                                    R0, Estados, Pares, 1200, PlanDias),
    % Día 3 (el único con cupo): los dos repasos ANTES que el nuevo 'pa'.
    items_del_dia(PlanDias, 3, Items3),
    Items3 = [candidato('1850B1',_,_,_,_), candidato('1850A',_,_,_,_),
              candidato(pa,_,_,_,_)|_],
    % Cupo de repasos respetado (<= 40 % de la disponibilidad del día 3).
    repaso_items(Items3, Rep3),
    sum_costes(Rep3, TotalRep),
    TotalRep =< 40 * 130 // 100,
    % Nada del pasada 1 se pierde en el pasada 2: 'pa' sigue colocado el día 3.
    dia_de(PlanDias, pa, 3),
    % El dependiente 'pb' queda fuera sin perderse: nunca se coloca antes de cubrir 'a'.
    \+ dia_de(PlanDias, pb, _),
    % Carga coincide exactamente con la suma de costes de los ítems de cada día.
    maplist(carga_coincide_con_items, PlanDias),
    % Sin problemas repetidos entre días.
    sin_repetidos_entre_dias(PlanDias))).

% Verificación con prerrequisitos (Pares \= []) en el formato real Tema-Prerrequisito
% ([dp-math], igual que test_desbloqueo.pl): 'dp' exige 'math', cubierto por
% 1850B2 (topic math). El dependiente 1850C (topic dp) sólo debe asignarse
% DESPUÉS de que 'math' quede cubierto (nunca antes), y los repasos mantienen
% su cupo diario y su orden (fallado más reciente primero) por delante de los
% nuevos. El argumento Estados es el 7º y Pares el 8º de asignar_por_preferencia_repasos/10.
test(con_prerrequisitos_ac3) :-
    cargar_parametros('config/parametros.pl', Par),
    once((
    repasos0(R0),
    maplist(repaso_a_cand(Par), R0, Repasos),
    candidatos_nuevos(Cand),
    fechas_test(Fechas),
    disponibles_test(Disp),
    length(Fechas, N),
    Pares = [dp-math],
    Estados = [estado(dp, sin_datos), estado(math, sin_datos)],
    asignar_por_preferencia_repasos(Par, N, Fechas, Disp, Cand, Repasos,
                                    R0, Estados, Pares, 1200, PlanDias),
    % Cargas dentro de disponibilidad y consistentes con los ítems; sin duplicados.
    maplist(carga_ok, PlanDias),
    maplist(carga_coincide_con_items, PlanDias),
    sin_repetidos_entre_dias(PlanDias),
    % Contrato de prerrequisito: 1850B2 (cubre 'math') queda en el día Db2; el
    % dependiente 1850C (topic 'dp') o queda fuera (si 'math' no se cubriera) o
    % se asigna en un día estrictamente posterior (Dc > Db2): nunca antes.
    dia_de(PlanDias, '1850B2', Db2),
    (   dia_de(PlanDias, '1850C', Dc) -> Dc > Db2 ; true ),
    % Los repasos se colocan el día 3 (cupo 48) antes que el nuevo 1850C, en
    % orden de fallado más reciente (1850B1 antes que 1850A) y sin pasar el cupo.
    items_del_dia(PlanDias, 3, Items3),
    repaso_items(Items3, Rep3),
    maplist(item_id, Rep3, Ids3),
    Ids3 = ['1850B1','1850A'],
    append(Rep3, Nuevos3, Items3),
    memberchk(candidato('1850C',_,_,_,_), Nuevos3),
    sum_costes(Rep3, TotalRep),
    TotalRep =< 40 * 120 // 100,
    % El tema dependiente queda trabajable una vez asignado: como Dc > Db2 y
    % 1850B2 (topic math) quedó antes, 'math' ya está cubierto (en_progreso) y
    % por tanto 'dp' es trabajable (nunca se asignó antes de cubrir su prerrequisito).
    dia_de(PlanDias, '1850C', Dc),
    once((memberchk(dia(Dc,_,_,_,ItemsDc), PlanDias),
          memberchk(candidato('1850C',_,_,TemasC,_), ItemsDc),
          forall(member(TemaC, TemasC),
                 topic_trabajable_con_math_cubierto(TemaC, Pares)))),
    true)).
% Un tema del dependiente es trabajable cuando 'math' está cubierto: 'dp' exige
% 'math' ([dp-math]) y 'greedy' no exige nada.
topic_trabajable_con_math_cubierto(Tema, Pares) :-
    tema_trabajable(Tema, Pares, [estado(math, en_progreso)]).

% Catalogo sintetico de AC4 (un solo atomo: Prolog no concatena cadenas por
% yuxtaposicion): dos problemas rating 900/1000 (20 min cada uno:
% limite_tiempo hasta 1000 -> 20) que seran los repasos, mas dos de rating
% 1400/1500 (45 min, dentro de la banda [nivel+100, nivel+200] con --nivel
% 1300) para rellenar el dia si sobra hueco.
% ---------------------------------------------------------------------------
% AC4: cambiar_pct_max_cambia_plan (ejecución real de la CLI)
% ---------------------------------------------------------------------------
% Fixtures sintéticos propios (patrón de test_f1_e2e.pl): los compartidos de F0
% NO son discriminatorios aquí -su único historial con fallo es 2004B (30 min),
% que cabe en el primer día con hueco tanto con cupo del 40 % como del 80 %-,
% así que el plan salía idéntico y la prueba no podría detectar nada.
%
% Conjunto mínimo y determinista (sin get_time/1 ni aleatoriedad):
%   - catálogo: dos problemas baratos rating 900/1000 (20 min cada uno,
%     limite_tiempo hasta 1000 -> 20) que serán los repasos, más dos problemas
%     de rating 1400/1500 (45 min, banda [nivel+100, nivel+200] con --nivel
%     1300) para rellenar el día si sobra hueco;
%   - historial: dos intentos fallados (resuelto=no, ayuda=no) de esos dos
%     problemas baratos -> exactamente 2 repasos de 20 min;
%   - disponibilidad: UN día de 60 minutos (2026-11-23).
%   Con el 40 % por defecto el cupo de repasos es 24: cabe 1 repaso (20) y el
%   segundo ya no (40 > 24). Con --parametros al 80 % el cupo es 48: caben los
%   dos (40 <= 48). La cuenta de repasos en el plan (1 frente a 2) es lo que
%   cambia, y es lo que afirma la prueba sobre el JSON real de --salida.
test(cambiar_pct_max_cambia_plan) :-
    tmp_file(ac4_cat, CatPath),
    tmp_file(ac4_hist, HistPath),
    tmp_file(ac4_pre, PrePath),
    tmp_file(ac4_disp, DispPath),
    tmp_file(ac4_param, TmpParam),
    tmp_file(ac4_sal40, Sal40Path),
    tmp_file(ac4_sal80, Sal80Path),
    setup_call_cleanup(
        true,
        (   catalogo_json_ac4(CatalogoJson),
            abrir_escribir(CatPath, CatalogoJson),
            abrir_escribir_lineas(HistPath,
                ['problema,fecha,minutos,ayuda,resuelto',
                 '2001A,2026-11-21,25,no,no',
                 '2001B,2026-11-21,25,no,no']),
            abrir_escribir_lineas(PrePath, ['tema,prerrequisito']),
            abrir_escribir_lineas(DispPath,
                ['fecha,minutos', '2026-11-23,60']),
            % Parámetros al 80 %: copia de config/parametros.pl con la fila
            % repaso_pct_max cambiada, sin tocar src/ ni los fixtures ni usar shell.
            escribir_parametro_pct80('config/parametros.pl', TmpParam),
            % Plan por defecto (40 %).
            ejecutar_plan_salida(['--catalogo',CatPath,
                                  '--prerrequisitos',PrePath,
                                  '--historial',HistPath,
                                  '--disponibilidad',DispPath,
                                  '--nivel','1300',
                                  '--hoy','2026-11-23',
                                  '--dias','1',
                                  '--salida',Sal40Path],
                                 _Code40, _Out40, Err40),
            % Con 40 % un repaso no cabe (cupo 24 < 40 de dos repasos de 20):
            % M5 emite aviso de falta de hueco en stderr (no es un error).
            once(sub_string(Err40, _, _, _, 'falta de hueco')),
            % Plan con el 80 % vía --parametros.
            ejecutar_plan_salida(['--catalogo',CatPath,
                                  '--prerrequisitos',PrePath,
                                  '--historial',HistPath,
                                  '--disponibilidad',DispPath,
                                  '--nivel','1300',
                                  '--hoy','2026-11-23',
                                  '--dias','1',
                                  '--parametros',TmpParam,
                                  '--salida',Sal80Path],
                                 Code80, _Out80, Err80),
            Code80 =:= 0,
            texto_vacio(Err80),
            % Con 40 %: UN repaso colocado. Con 80 %: los dos.
            dias_json(Sal40Path, Dias40),
            dias_json(Sal80Path, Dias80),
            problemas_en_plan(Dias40, Ids40),
            problemas_en_plan(Dias80, Ids80),
            contar_repasos(Ids40, N40),
            contar_repasos(Ids80, N80),
            N40 =:= 1,
            N80 =:= 2
        ),
        borrar_temporales([CatPath, HistPath, PrePath, DispPath,
                           TmpParam, Sal40Path, Sal80Path])
    ).

% Abre un temporal, escribe el texto y lo cierra.
abrir_escribir(Path, Texto) :-
    open(Path, write, S),
    format(S, '~w', [Texto]),
    close(S).

% Abre un temporal, escribe cada línea con salto de línea final y lo cierra.
abrir_escribir_lineas(Path, Lineas) :-
    open(Path, write, S),
    forall(member(L, Lineas), format(S, '~w~n', [L])),
    close(S).

% Copia Origen a Destino sustituyendo la fila repaso_pct_max(40) por
% repaso_pct_max(80), sin depender de sed/shell (Prolog puro).
escribir_parametro_pct80(Origen, Destino) :-
    setup_call_cleanup(open(Origen, read, In),
                       read_string(In, _, Texto),
                       close(In)),
    split_string(Texto, "\n", "", Lineas),
    maplist(linea_pct80, Lineas, LineasOut),
    setup_call_cleanup(open(Destino, write, Out),
                       forall(member(L, LineasOut), format(Out, '~s~n', [L])),
                       close(Out)).

linea_pct80(L, "repaso_pct_max(80).") :- L == "repaso_pct_max(40).", !.
linea_pct80(L, L).

% Lee el JSON de --salida y devuelve la lista de días (diccionarios nativos).
dias_json(Path, Dias) :-
    open(Path, read, S),
    json_read_dict(S, Dict),
    close(S),
    Dias = Dict.dias.

% Identificadores de todos los problemas del plan, en orden.
problemas_en_plan(Dias, Ids) :-
    findall(Id, (member(Dia, Dias),
                 member(Item, Dia.items),
                 Id = Item.problema), Ids).

% Cuenta cuántos problemas del plan son repasos (los dos ids del historial
% fallado: 2001A y 2001B).
contar_repasos(Ids, N) :-
    include(es_repaso, Ids, Repasos),
    length(Repasos, N).

% Los valores del JSON son cadenas: se comparan como cadenas (patrón de
% dia_lleva_problema/2 en test_f1_e2e.pl).
es_repaso(IdStr) :- member(IdStr, ["2001A","2001B"]).

% Cierto si no hay nada en stderr. Comillas dobles: leer_texto/2 lee con
% read_string/3, que devuelve cadenas (como en test_f1_e2e.pl).
texto_vacio(Texto) :- Texto == "".

% ejecutar_plan_salida(+Args, -Code, -Stdout, -Stderr)
%   Ejecuta `swipl -q src/main.pl plan <Args...>` como proceso real y devuelve
%   el código de salida numérico real y el texto real de stdout y stderr.
%   Patrón de test_f1_e2e.pl: temporales con tmp_file/2, setup_call_cleanup/3
%   para borrarlos y `process(PID)` + `process_wait/2`, de modo que un proceso
%   que muere con código distinto de 0 se reporta con ese código. stdin(null)
%   para que el hijo nunca herede ni espere la entrada del proceso de pruebas.
ejecutar_plan_salida(Args, Code, Stdout, Stderr) :-
    tmp_file(ac4_out, OutPath),
    tmp_file(ac4_err, ErrPath),
    setup_call_cleanup(open(OutPath, write, OutStream),
        setup_call_cleanup(open(ErrPath, write, ErrStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl','plan'|Args],
                               [stdout(stream(OutStream)),
                                stderr(stream(ErrStream)),
                                stdin(null),
                                process(PID)]),
                process_wait(PID, Estado),
                codigo_de_estado(Estado, Code)
            ),
            cerrar(ErrStream)),
        cerrar(OutStream)),
    leer_texto(OutPath, Stdout),
    leer_texto(ErrPath, Stderr),
    borrar_si_existe(OutPath),
    borrar_si_existe(ErrPath).

codigo_de_estado(exit(Code), Code) :- !.
codigo_de_estado(E, 1) :- writeln(estado_inesperado(E)).

cerrar(Stream) :- catch(close(Stream), _, true).

borrar_si_existe(F) :- ( exists_file(F) -> delete_file(F) ; true ).

borrar_temporales(Ficheros) :-
    forall(member(F, Ficheros), borrar_si_existe(F)).

leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        open(Path, read, In),
        read_string(In, _, Texto),
        close(In)
    ;   Texto = ""
    ).
:- end_tests(reserva_repaso).
