:- encoding(utf8).
% Seleccion de candidatos por preferencia, dia a dia (F1-03).
% Los candidatos ya vienen acotados por F0-04 (src/candidatos.pl): banda de
% nivel, temas trabajables y topes. Aqui solo se decide QUE problema se coloca
% en cada dia y en que orden dentro del dia. Ninguna restriccion dura de F0-05
% se relaja ni se reimplementa: el empaquetado de cada dia se delega en
% construir_plan/5 (src/plan.pl) con un solo dia.
%
%% Seleccion por dia: cada candidato se coloca en el dia con el MAYOR
%% hueco disponible que admita su coste; en caso de empate gana el dia
%% menor. Esto evita reordenar la lista de candidatos.
%   pases. El dia que le toca a un candidato depende de la disponibilidad de
%   todos los dias del plan y del orden de la lista, de modo que reordenar la
%   lista no decide que problema cae en que dia: con disponibilidad heterogenea
%   los ratings mas bajos acaban en el dia mas ancho y la dificultad por dia
%   deja de crecer (AC2), y los temas se reparten sin control (AC3). Ademas, la
%   posicion del candidato en la lista no es el dia que la greedy elegira ni
%   siquiera esta acotada por N (con N=2 y cuatro candidatos, las posiciones
%   3 y 4 daban objetivos de 1500 y 1600, fuera de banda).
%   Seleccionando por dia, el objetivo creciente de cada dia (progresiva) y los
%   temas del dia anterior (variedad) son datos reales del dia que se esta
%   rellenando, no una estimacion por posicion.
%
% Punto de entrada:
%   asignar_por_preferencia(+N, +Fechas, +Disponibles, +Candidatos, +Estados,
%                           +Pares, +Nivel, -PlanDias)
%     Pares = lista tema-prerrequisito, usada para calcular min_dia por
%     candidato y excluir de la oferta del dia los candidatos cuyo prerrequisito
%     aun no esta cubierto (F1-04: desbloqueo durante el plan).
%     PlanDias = la misma lista dia(Dia, Fecha, Disponible, Carga, Items) que
%     construye construir_plan/5 (src/plan.pl), lista para imprimir_dia/3 y para
%     escribir_plan/8 (src/salida.pl).
%
% Criterio (determinista y total):
%   Para cada dia, de dia 1 a dia N, se ordenan los candidatos aun sin asignar
%   POR LA CLAVE DE OFERTA DE ESE DIA:
%     1. debil primero: los candidatos con algun tema 'debil' en Estados se
%        ofrecen antes (AC1: los debiles caen en dias anteriores).
%     2. mas cercano al objetivo creciente del dia
%        objetivo_dia(D,N,Nivel) = Nivel + Min + (Max-Min)*(D-1)//(N-1)
%        (AC2: la dificultad crece a lo largo del plan).
%     3. a igualdad, la puntuacion ponderada con los pesos de config:
%          Score = peso(debil)*debil + peso(banda)*banda
%                + peso(progresiva)*progresiva + peso(variedad)*variedad
%        donde debil = 1 si algun tema del candidato esta 'debil';
%        banda = cercania del rating al objetivo central de la banda;
%        progresiva = cercania del rating al objetivo creciente del dia;
%        variedad = 0 si comparte algun tema con los asignados el dia anterior.
%        Todos los componentes estan en [0,1] y los pesos se leen con peso/2
%        (F1-02) de config/parametros.pl: ningun numero de peso aparece
%        escrito en este archivo.
%     4. a igualdad de puntuacion, el primer tema alfabetico (agrupacion de
%        tema): los problemas de un mismo tema se ofrecen juntos para evitar
%        repartir un tema entre dos dias consecutivos (AC3).
%     5. Empate final: identificador de problema alfabetico (orden total).
%   F1-04: antes de ordenar la oferta de un dia, se excluyen los candidatos
%   cuyo min_dia (primer dia en que todos sus temas son trabajables) es mayor
%   que el dia actual. Un tema cuyo prerrequisito se cubre dentro del plan pasa
%   a trabajable desde el dia siguiente.
%   Sin get_time/1, sin fechas del sistema ni aleatoriedad (RNF-5).
%
%   Tras el primer pase se repite el recorrido por todos los dias con los
%   candidatos que quedan, hasta que ninguno quepa en ningun hueco:
%   aprovechamiento fino (AC5 de F0-05), igual que plan_mejorar/6.

:- use_module(library(lists)).

% ---------------------------------------------------------------------------
% Punto de entrada
% ---------------------------------------------------------------------------

% asignar_por_preferencia(+Par, +N, +Fechas, +Disponibles, +Candidatos,
%                         +Estados, +Pares, +Nivel, -PlanDias)
asignar_por_preferencia(Par, N, Fechas, Disponibles, Candidatos, Estados,
                        Pares, Nivel, PlanDias) :-
    asignar_por_preferencia_repasos(Par, N, Fechas, Disponibles, Candidatos, [],
                                    [], Estados, Pares, Nivel, PlanDias).

% asignar_por_preferencia_repasos(+N, +Fechas, +Disponibles, +Candidatos,
%                                 +Repasos, +Estados, +Pares, +Nivel, -PlanDias)
%   Igual que asignar_por_preferencia/8 pero coloca los repasos (tipo
%   candidato(Id, Rating, Coste, Temas, Grupo), Coste=límite por rating)
%   antes que los nuevos cada día, respetando el cupo diario de repaso_pct_max.
asignar_por_preferencia_repasos(Par, N, Fechas, Disponibles, Candidatos, Repasos,
                                RepasosCompletos, Estados, Pares, Nivel,
                                PlanDias) :-
    peso(Par, debil, Wd),
    peso(Par, banda, Wb),
    peso(Par, progresiva, Wp),
    peso(Par, variedad, Wv),
    banda_nivel_min_param(Par, Min),
    banda_nivel_max_param(Par, Max),
    contexto(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, Pares, Ctx),
    dias_vacios(N, Fechas, Disponibles, 1, Plan0),
    EstadosDia0 = [dia_estados(1, Estados)],
    rellenar_repasos(politica(con_repasos), Par, Plan0, Candidatos, Repasos, RepasosCompletos, Ctx, [],
                     EstadosDia0, PlanDias, _SinAsignar, _EstadosDiaFinal),
    !.

contexto(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, Pares,
         pref(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, Pares)).

% Un dia vacio por posicion: dia(Dia, Fecha, Disponible, 0, []).
dias_vacios(N, _Fechas, _Disponibles, D, []) :- D > N, !.
dias_vacios(N, [Fecha|Fechas], [Disponible|Disponibles], D,
            [dia(D, Fecha, Disponible, 0, [])|Rest]) :-
    D1 is D + 1,
    dias_vacios(N, Fechas, Disponibles, D1, Rest).

% ---------------------------------------------------------------------------
% Recorrido de dias hasta que ningun candidato quepa en ningun hueco
% ---------------------------------------------------------------------------

% pase_dias(+Politica, +DiasRestantes, +SinAsignar, +Ctx, +TemasDiaAnterior,
%           +EstadosDiaIn, -Plan, -SinAsignar, -EstadosDiaOut, -Cambio)
%   Un pase por todos los dias (del 1 al N). politica(sin_repasos) solo coloca
%   candidatos nuevos; un dia se rellena con su hueco RESTANTE
%   (Disponible - Carga): el empaquetado de construir_plan/5 empieza siempre
%   con el dia vacio, asi que ofrecerle la disponibilidad completa volveria a
%   colocar problemas que ya estan en el dia y pasaria de la carga permitida.
pase_dias(politica(sin_repasos), [], SinAsignar, _Ctx, _Previos, EstadosDia,
          [], SinAsignar, EstadosDia, false).
pase_dias(politica(sin_repasos), [dia(Dia, Fecha, Disponible, Carga, Items)|Dias], SinAsignar, Ctx,
          Previos, EstadosDiaIn,
          [dia(Dia, Fecha, Disponible, Carga1, Items1)|Plan1],
          SinAsignar1, EstadosDiaOut, Cambio) :-
    Ctx = pref(_N, _Wd, _Wb, _Wp, _Wv, _Min, _Max, _Nivel, _Estados, Pares),
    (   SinAsignar = [] ->
        Items1 = Items,
        Carga1 = Carga,
        Resto = SinAsignar,
        CambioDia = false,
        EstadosDiaDia = EstadosDiaIn
    ;   Hueco is Disponible - Carga,
        % F1-04: solo se ofrece al dia los candidatos cuyo min_dia <= Dia,
        % es decir, cuyos temas son trabajables desde este dia (o antes).
        include(cabe_en_dia(Dia, Pares, EstadosDiaIn), SinAsignar, Elegibles),
        ofrecer_para_dia(Elegibles, Dia, Previos, Ctx, Ofrecidos),
        construir_plan(1, [Fecha], [Hueco], Ofrecidos,
                       [dia(_, _, _, CargaAnadida, ItemsAnadidos)]),
        (   ItemsAnadidos = [] ->
            Items1 = Items,
            Carga1 = Carga,
            Resto = SinAsignar,
            CambioDia = false,
            EstadosDiaDia = EstadosDiaIn
        ;   append(Items, ItemsAnadidos, Items2),
            Carga1 is Carga + CargaAnadida,
            quitar_asignados(SinAsignar, ItemsAnadidos, Resto),
            % Progreso monótono (F1-04): los estados del dia siguiente
            % incluyen el efecto de los problemas asignados este dia.
            anadir_dia_siguiente(EstadosDiaIn, Dia, ItemsAnadidos,
                                 EstadosDiaDia),
            % La lista del dia se presenta por orden de preferencia (AC5), no
            % por el orden en que se han ido rellenando sus huecos.
            ordenar_lista_dia(Items2, Dia, Previos, Ctx, Items1),
            CambioDia = true
        )
    ),
    temas_de_items(Items1, TemasDia),
    pase_dias(politica(sin_repasos), Dias, Resto, Ctx, TemasDia, EstadosDiaDia,
              Plan1, SinAsignar1, EstadosDiaOut, CambioResto),
    (   CambioDia -> Cambio = true
    ;   Cambio = CambioResto
    ).

% cabe_en_dia(+Dia, +Pares, +EstadosDia, +Candidato)
%   Cierto si el candidato puede ofrecerse el dia D: su min_dia (primer dia en
%   que todos sus temas son trabajables) es <= D. Falla si nunca lo es.
cabe_en_dia(Dia, Pares, EstadosDia, Candidato) :-
    min_dia(Candidato, Pares, EstadosDia, Dc),
    Dc =< Dia.

% ---------------------------------------------------------------------------
% Orden de oferta para un dia concreto
% ---------------------------------------------------------------------------

% ofrecer_para_dia(+SinAsignar, +Dia, +TemasDiaAnterior, +Ctx, -Ofrecidos)
%   Ordena por la clave de oferta del dia: debil primero, luego el mas cercano
%   al objetivo creciente del dia, luego la puntuacion ponderada descendente,
%   a igualdad el primer tema alfabetico (agrupacion) y por ultimo el
%   identificador alfabetico. keysort (ascendente) sobre
%   clave(-Debil, Distancia, -Score, Tema, Id).
ofrecer_para_dia(SinAsignar, Dia, Previos, Ctx, Ofrecidos) :-
    maplist(puntuacion(Dia, Previos, Ctx), SinAsignar, ParesClave),
    keysort(ParesClave, Ordenados),
    maplist(valor_puntuacion, Ordenados, Ofrecidos).

% puntuacion(+Dia, +TemasDiaAnterior, +Ctx, +Candidato, -Clave-Candidato)
%   Clave = clave(-Debil, Distancia, -Score, Tema, Id): con keysort
%   (ascendente) queda primero el candidato que debe ofrecerse antes a ese
%   dia. El tema solo decide entre candidatos que ya empatan en todo lo
%   demas, y los agrupa para que un dia que necesita dos problemas del mismo
%   rating se lleve los del mismo tema: asi el tema no se reparte entre dos
%   dias consecutivos (AC3). El identificador sigue siendo el ultimo desempate.
puntuacion(Dia, Previos, Ctx, Candidato,
           clave(NegDebil, Distancia, NegScore, Tema, Id)-Candidato) :-
    Ctx = pref(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, _Pares),
    Candidato = candidato(Id, Rating, _Minutos, Temas, _Grupo),
    objetivo_dia(Dia, N, Nivel, Min, Max, Objetivo),
    debil_componente(Estados, Temas, Debil),
    NegDebil is -Debil,
    Distancia is abs(Rating - Objetivo),
    tema_orden(Temas, Tema),
    banda_componente(Rating, Nivel, Min, Max, Banda),
    progresiva_componente(Rating, Min, Max, Objetivo, Progresiva),
    variedad_componente(Previos, Temas, Variedad),
    Score is Wd * Debil + Wb * Banda + Wp * Progresiva + Wv * Variedad,
    NegScore is -Score.

% Primer tema alfabetico del candidato (para agrupar por tema a igualdad de
% puntuacion). Sin temas: el valor vacio, que ordena antes que cualquier tema.
tema_orden([], '').
tema_orden(Temas, Tema) :- sort(Temas, [Tema|_]).

valor_puntuacion(_Clave-Candidato, Candidato).

% ---------------------------------------------------------------------------
% Orden de la lista de un dia (preferencia)
% ---------------------------------------------------------------------------

% ordenar_lista_dia(+Items, +Dia, +TemasDiaAnterior, +Ctx, -Ordenados)
%   Ordena los problemas ya asignados al dia por la puntuacion ponderada
%   descendente (debil > banda > progresiva > variedad), con desempate por
%   identificador: es el orden en que el plan presenta el dia (AC1, AC5).
ordenar_lista_dia(Items, Dia, Previos, Ctx, Ordenados) :-
    maplist(preferencia_pura(Dia, Previos, Ctx), Items, ParesClave),
    keysort(ParesClave, OrdenadosPares),
    maplist(valor_puntuacion, OrdenadosPares, Ordenados).

% La lista de un dia se ordena por la puntuacion ponderada pura
% (debil > banda > progresiva > variedad), no por la clave de oferta: la
% distancia al objetivo del dia es un criterio de OFERTA (en que orden se
% ofrecen los candidatos al hueco), no del orden de presentacion del dia.
preferencia_pura(Dia, Previos, Ctx, Candidato, clave(NegScore, Id)-Candidato) :-
    Ctx = pref(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, _Pares),
    Candidato = candidato(Id, Rating, _Minutos, Temas, _Grupo),
    objetivo_dia(Dia, N, Nivel, Min, Max, Objetivo),
    debil_componente(Estados, Temas, Debil),
    banda_componente(Rating, Nivel, Min, Max, Banda),
    progresiva_componente(Rating, Min, Max, Objetivo, Progresiva),
    variedad_componente(Previos, Temas, Variedad),
    Score is Wd * Debil + Wb * Banda + Wp * Progresiva + Wv * Variedad,
    NegScore is -Score.

% ---------------------------------------------------------------------------
% Componentes normalizados a [0,1]
% ---------------------------------------------------------------------------

% debil: 1 si algun tema del candidato esta debil en Estados, si no 0.
debil_componente(_Estados, [], 0).
debil_componente(Estados, [Tema|Temas], Debil) :-
    (   member(estado(Tema, debil), Estados) -> Debil = 1
    ;   debil_componente(Estados, Temas, Debil)
    ).

% banda: cercania del rating al objetivo central de la banda, normalizada
% dentro de [nivel+min, nivel+max]. 1 en el objetivo, decae linealmente hacia
% 0 al alejarse (anchura de banda como escala).
banda_componente(Rating, Nivel, Min, Max, Banda) :-
    Centro is Nivel + Min + (Max - Min) // 2,
    Escala is Max - Min + 1,
    Dist is abs(Rating - Centro),
    Raw is 1 - Dist / Escala,
    clamp01(Raw, Banda).

% progresiva: cercania del rating al objetivo creciente del dia.
progresiva_componente(Rating, Min, Max, Objetivo, Progresiva) :-
    Escala is Max - Min + 1,
    Dist is abs(Rating - Objetivo),
    Raw is 1 - Dist / Escala,
    clamp01(Raw, Progresiva).

% variedad: 0 si el candidato comparte algun tema con los asignados el dia
% anterior (tendencia a repetir tema en dias consecutivos), 1 si varia.
variedad_componente([], _Temas, 1) :- !.
variedad_componente(TemasPrevio, Temas, Variedad) :-
    (   compartir_tema(Temas, TemasPrevio) -> Variedad = 0
    ;   Variedad = 1
    ).

% compartir_tema(+Temas, +TemasPrevio): algun tema en las dos listas.
% Caso base: lista vacia NO comparte nada (sin esta clausula, vacio se
% interpretaria como "comparte" y todo candidato sin temas comunes con el dia
% anterior se penalizaria igual que uno que repite tema).
compartir_tema([H|_], Previo) :- member(H, Previo), !.
compartir_tema([_|T], Previo) :- compartir_tema(T, Previo).

clamp01(R, C) :-
    (   R < 0 -> C = 0
    ;   R > 1 -> C = 1
    ;   C = R
    ).

% ---------------------------------------------------------------------------
% Objetivo creciente del dia
% ---------------------------------------------------------------------------

% objetivo_dia(+Dia, +N, +Nivel, +Min, +Max, -Objetivo)
%   Dia = 1 -> Nivel + Min.
%   Dia > 1 -> Nivel + Min + (Max-Min)*(Dia-1)//(N-1)  (requiere N > 1).
objetivo_dia(1, _N, Nivel, Min, _Max, Objetivo) :-
    Objetivo is Nivel + Min.
objetivo_dia(D, N, Nivel, Min, Max, Objetivo) :-
    D > 1,
    N1 is N - 1,
    N1 > 0,
    Paso is (Max - Min) * (D - 1) // N1,
    Objetivo is Nivel + Min + Paso.

% ---------------------------------------------------------------------------
% Auxiliares sobre dia(Dia, Fecha, Disponible, Carga, Items)
% ---------------------------------------------------------------------------

temas_de_items([], []).
temas_de_items([candidato(_Id, _Rating, _Minutos, Temas, _Grupo)|Rest], Todos) :-
    temas_de_items(Rest, RestoTemas),
    append(Temas, RestoTemas, Todos).

quitar_asignados(SinAsignar, ItemsAnadidos, Resto) :-
    findall(Id, member(candidato(Id, _R, _M, _T, _G), ItemsAnadidos), Ids),
    exclude(asignado_ya(Ids), SinAsignar, Resto).

asignado_ya(Ids, candidato(Id, _R, _M, _T, _G)) :- member(Id, Ids).

% ---------------------------------------------------------------------------
% Cupo diario de repasos (F2-02): repaso_pct_max % de la disponibilidad del día.
% ---------------------------------------------------------------------------

% cupo_repasos(+Par, +Disponible, -Cupo): minutos máximos de repaso en un día,
% enteros con redondeo a la baja. El porcentaje se lee del dict inmutable Par
% (sin valor del cupo hardcodeado en src/).
cupo_repasos(Par, Disponible, Cupo) :-
    param_valor(Par, repaso_pct_max, Pct),
    Cupo is Pct * Disponible // 100.

% colocar_repasos_para_dia(+RepasosIn, +RepasosCompletos, +Fecha, +Hueco,
%                           -Items, -Carga, -Rest, -Cambio)
%   Coloca los repasos (ya ordenados: fallado más reciente primero, desempate
%   alfabético) en el día mientras quepan en Hueco (límite = cupo diario
%   repaso_pct_max % de la disponibilidad) y se cumpla la regla de fecha
%   FechaFallado @< Fecha (el día es estrictamente posterior al fallo).
%   RepasosCompletos = [repaso(Id, FechaFallado, Motivo, Rating, Minutos, Temas)|...]
%   Los que no caben o aún no son asignables pasan a Rest para el día
%   siguiente. Cambio=true si se colocó al menos uno.
colocar_repasos_para_dia([], _, _, _, [], 0, [], false).
colocar_repasos_para_dia([R|Rs], RepasosCompletos, Fecha, Hueco,
                         [R|Items], CargaTotal, Rest, true) :-
    candidato(Id, _, Coste, _, _) = R,
    member(repaso(Id, FechaFallado, _, _, _, _), RepasosCompletos),
    FechaFallado @< Fecha,
    Coste =< Hueco,
    Hueco1 is Hueco - Coste,
    colocar_repasos_para_dia(Rs, RepasosCompletos, Fecha, Hueco1,
                             Items, CargaRest, Rest, _),
    CargaTotal is Coste + CargaRest.
colocar_repasos_para_dia([R|Rs], RepasosCompletos, Fecha, Hueco,
                         Items, CargaTotal, [R|Rest], Cambio) :-
    candidato(Id, _, Coste, _, _) = R,
    (   member(repaso(Id, FechaFallado, _, _, _, _), RepasosCompletos) ->
        (   FechaFallado @>= Fecha -> true
        ;   Coste > Hueco
        )
    ;   true
    ),
    colocar_repasos_para_dia(Rs, RepasosCompletos, Fecha, Hueco,
                             Items, CargaTotal, Rest, Cambio).

% ---------------------------------------------------------------------------
% Versión con repasos de rellenar/8 y pase_dias/9 (F2-02).
% ---------------------------------------------------------------------------

% rellenar_repasos(+Politica, +Par, +Plan, +SinAsignar, +Repasos, +RepasosCompletos, +Ctx,
%                  +Previos, +EstadosDia, -Plan, -SinAsignar, -EstadosDiaFinal)
%   Motor unificado de relleno dia a dia. politica(con_repasos) coloca los repasos
%   primero (hasta el cupo diario) y luego los nuevos; en pases repetidos no hay repasos.
%   Par se usa para leer repaso_pct_max (cupo diario de repasos).
%
% politica(sin_repasos): solo candidatos nuevos, sin repasos ni eventos.
% Repite el pase hasta que ningun candidato quepa en ningun hueco (misma
% semantica que el antiguo rellenar/8, usado por rellenar_huecos de replan).
rellenar_repasos(politica(sin_repasos), Par, Plan, SinAsignar, _Repasos,
                 _RepasosCompletos, Ctx, Previos, EstadosDia,
                 PlanFinal, Restantes, EstadosDiaFinal) :-
    pase_dias(politica(sin_repasos), Plan, SinAsignar, Ctx, Previos,
              EstadosDia, Plan1, SinAsignar1, EstadosDia1, Cambio),
    (   Cambio == true, SinAsignar1 \== [] ->
        rellenar_repasos(politica(sin_repasos), Par, Plan1, SinAsignar1, [], [],
                         Ctx, Previos, EstadosDia1, PlanFinal, Restantes,
                         EstadosDiaFinal)
    ;   PlanFinal = Plan1,
        Restantes = SinAsignar1,
        EstadosDiaFinal = EstadosDia1
    ).

rellenar_repasos(politica(con_repasos), Par, Plan, SinAsignar, Repasos, RepasosCompletos, Ctx, Previos,
                 EstadosDia, PlanFinal, Restantes, EstadosDiaFinal) :-
    pase_dias_repasos(politica(con_repasos), Par, Plan, SinAsignar, Repasos, RepasosCompletos, Ctx,
                      Previos, EstadosDia, Plan1, SinAsignar1, EstadosDia1,
                      Cambio, _),
    (   Cambio == true, SinAsignar1 \== [] ->
        rellenar_repasos(politica(con_repasos), Par, Plan1, SinAsignar1, [], RepasosCompletos, Ctx,
                         Previos, EstadosDia1, PlanFinal, Restantes,
                         EstadosDiaFinal)
    ;   PlanFinal = Plan1,
        Restantes = SinAsignar1,
        EstadosDiaFinal = EstadosDia1
    ).

% pase_dias_repasos(+Politica, +Par, +Dias, +SinAsignar, +RepasosIn, +Ctx, +Previos,
%                   +EstadosDiaIn, -Plan, -SinAsignar, -EstadosDiaOut, -Cambio, -RepasosOut)
%   Como pase_dias/10, pero coloca los repasos primero (hasta el cupo diario)
%   y luego los nuevos en el hueco restante. RepasosOut son los repasos que
%   no caben en ningún día restante (quedan sin asignar).
%   En la base se propaga SinAsignar para que rellenar_repasos/11 pueda reintentarlos
%   en un segundo pasada.
pase_dias_repasos(politica(con_repasos), _Par, [], SinAsignar, _, _, _, _, EstadosDiaIn, [], SinAsignar, EstadosDiaIn, false, []).
pase_dias_repasos(politica(con_repasos), Par, [dia(Dia, Fecha, Disponible, Carga, Items)|Dias], SinAsignar,
                  RepasosIn, RepasosCompletos, Ctx, Previos, EstadosDiaIn,
                  [dia(Dia, Fecha, Disponible, Carga1, Items1)|Plan1],
                  SinAsignar1, EstadosDiaOut, Cambio, RepasosOut) :-
    Ctx = pref(_N, _Wd, _Wb, _Wp, _Wv, _Min, _Max, _Nivel, _Estados, Pares),
    (   SinAsignar = [], RepasosIn = [] ->
        Items1 = Items,
        Carga1 = Carga,
        Resto = [],
        CambioDia = false,
        EstadosDiaDia = EstadosDiaIn,
        RepasosParaSiguiente = []
    ;   Hueco is Disponible - Carga,
        cupo_repasos(Par, Disponible, Cupo),
        HuecoR is min(Cupo, Hueco),
        colocar_repasos_para_dia(RepasosIn, RepasosCompletos, Fecha, HuecoR,
                                 ItemsR, CargaR, RepasosDespues, CambioR),
        HuecoN is Hueco - CargaR,
        (   SinAsignar = [] ->
            ItemsN = [],
            CargaN = 0,
            Resto = [],
            CambioN = false
        ;   include(cabe_en_dia(Dia, Pares, EstadosDiaIn), SinAsignar, Elegibles),
            ofrecer_para_dia(Elegibles, Dia, Previos, Ctx, Ofrecidos),
            construir_plan(1, [Fecha], [HuecoN], Ofrecidos,
                           [dia(_, _, _, CargaN, ItemsN)]),
            (   ItemsN = [] ->
                Resto = SinAsignar,
                CambioN = false
            ;   quitar_asignados(SinAsignar, ItemsN, Resto),
                CambioN = true
            )
        ),
        Carga1 is Carga + CargaR + CargaN,
        % Conserva los ítems ya asignados al día (pases previos) y antepone
        % los repasos de este pase en su orden original (fallado más reciente
        % primero). Solo los nuevos de este pase se ordenan con
        % ordenar_lista_dia/5 y van detrás de los repasos; nunca se mezclan
        % ni se ordenan juntos, así se respeta «repasos antes que nuevos».
        append(Items, ItemsR, ItemsBase),
        ordenar_lista_dia(ItemsN, Dia, Previos, Ctx, ItemsNOrd),
        append(ItemsBase, ItemsNOrd, Items1),
        % Estados: solo los ítems nuevos de este pase actualizan el progreso;
        % los de pases previos ya quedaron reflejados en EstadosDiaIn.
        anadir_dia_siguiente(EstadosDiaIn, Dia, ItemsN, EstadosDiaDia),
        % Cálculo booleano explícito de CambioDia (sin choicepoint de ';').
        (   CambioR = true -> CambioDia = true
        ;   CambioN = true -> CambioDia = true
        ;   CambioDia = false
        ),
        RepasosParaSiguiente = RepasosDespues
    ),
    temas_de_items(Items1, TemasDia),
    pase_dias_repasos(politica(con_repasos), Par, Dias, Resto, RepasosParaSiguiente, RepasosCompletos, Ctx,
                      TemasDia, EstadosDiaDia, Plan1, SinAsignar1, EstadosDiaOut,
                      CambioResto, RepasosFinal),
    (   CambioDia -> Cambio = true
    ;   Cambio = CambioResto
    ),
    RepasosOut = RepasosFinal.

% ---------------------------------------------------------------------------
% Repasos como candidatos (F2-03): orden y conversion a candidato.
% ---------------------------------------------------------------------------

% orden_repaso_fecha(+Op, +Repaso1, +Repaso2): predsort descendente por
% FechaFallado (mas reciente primero), desempate por identificador alfabetico.
% predsort llama al comparador como Goal(Op, Elem1, Elem2).
orden_repaso_fecha(Op, repaso(Id1, F1, _, _, _, _), repaso(Id2, F2, _, _, _, _)) :-
    (   F1 == F2 ->
        compare(Op, Id1, Id2)
    ;   compare(Op, F2, F1)
    ).

% repaso_a_candidato(+Par, +Repaso, -Candidato): convierte un repaso en un
% candidato cuyo coste es limite_por_rating(Rating) (F2-02: coste del repaso).
% FechaFallado y Motivo se conservan en el termino repaso para la regla de
% fecha y el motivo de salida; el candidato solo lleva los campos de
% candidato/5 (sin romper los usos existentes).
repaso_a_candidato(Par, repaso(Id, _Fecha, _Motivo, Rating, _Minutos, Temas),
                   candidato(Id, Rating, Coste, Temas, Grupo)) :-
    limite_por_rating(Par, Rating, Coste),
    (   Temas = [] -> Grupo = sin_tema
    ;   Grupo = con_tema
    ).

% ---------------------------------------------------------------------------
% Enganche de eventos especiales (F3-03): evento -> repasos -> nuevos (D12)
% ---------------------------------------------------------------------------

% asignar_por_preferencia_eventos(+N, +Fechas, +Disponibles, +Candidatos,
%                                 +Repasos, +RepasosCompletos, +Eventos,
%                                 +Estados, +Pares, +Nivel, -PlanDias)
%   Si Eventos = [], equivale exactamente a asignar_por_preferencia_repasos/10.
%   Si Eventos \== [], reserva primero los ítems de cada evento en su día,
%   excluye sus IDs de Candidatos (sin duplicar en el plan) y delega el
%   relleno restante (repasos hasta repaso_pct_max, luego nuevos por preferencia)
%   en rellenar_repasos/10.
asignar_por_preferencia_eventos(Par, N, Fechas, Disponibles, Candidatos, Repasos,
                                RepasosCompletos, [], Estados, Pares, Nivel,
                                PlanDias) :-
    !,
    asignar_por_preferencia_repasos(Par, N, Fechas, Disponibles, Candidatos, Repasos,
                                    RepasosCompletos, Estados, Pares, Nivel,
                                    PlanDias).
asignar_por_preferencia_eventos(Par, N, Fechas, Disponibles, Candidatos, Repasos,
                                RepasosCompletos, Eventos, Estados, Pares,
                                Nivel, PlanDias) :-
    peso(Par, debil, Wd),
    peso(Par, banda, Wb),
    peso(Par, progresiva, Wp),
    peso(Par, variedad, Wv),
    banda_nivel_min_param(Par, Min),
    banda_nivel_max_param(Par, Max),
    contexto(N, Wd, Wb, Wp, Wv, Min, Max, Nivel, Estados, Pares, Ctx),
    dias_vacios(N, Fechas, Disponibles, 1, Plan0),
    colocar_eventos_en_plan(Eventos, Plan0, PlanConEventos),
    items_de_eventos(Eventos, ProbsEventos),
    quitar_asignados(Candidatos, ProbsEventos, CandidatosSinEv),
    EstadosDia0 = [dia_estados(1, Estados)],
    rellenar_repasos(politica(con_repasos), Par, PlanConEventos, CandidatosSinEv, Repasos, RepasosCompletos,
                     Ctx, [], EstadosDia0, PlanDias, _SinAsignar, _EstadosDiaFinal),
    !.

colocar_eventos_en_plan([], Plan, Plan).
colocar_eventos_en_plan([evento(_Tipo, DiaEv, CargaEv, Probs)|Rest], Plan0, PlanOut) :-
    insertar_evento_en_dia(Plan0, DiaEv, CargaEv, Probs, Plan1),
    colocar_eventos_en_plan(Rest, Plan1, PlanOut).

insertar_evento_en_dia([dia(DiaEv, Fecha, Disp, Carga0, Items0)|Rest],
                       DiaEv, CargaEv, Probs,
                       [dia(DiaEv, Fecha, Disp, Carga1, Items1)|Rest]) :-
    !,
    Carga1 is Carga0 + CargaEv,
    append(Items0, Probs, Items1).
insertar_evento_en_dia([Dia|Rest], DiaEv, CargaEv, Probs, [Dia|RestOut]) :-
    insertar_evento_en_dia(Rest, DiaEv, CargaEv, Probs, RestOut).

items_de_eventos([], []).
items_de_eventos([evento(_, _, _, Probs)|Rest], Todos) :-
    items_de_eventos(Rest, Resto),
    append(Probs, Resto, Todos).
