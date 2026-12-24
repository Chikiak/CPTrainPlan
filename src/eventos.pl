:- encoding(utf8).
% Selección de problemas para eventos especiales (F3-01: simulacro).
% Sin :- module/2: se carga con consult/1 en el contexto de usuario.
% Los parámetros se leen del dict inmutable Par pasado por argumento.

:- use_module(library(lists)).

% Accesores de parámetros de eventos desde el dict inmutable Par.
simulacro_cada_dias(Par, N) :- param_valor(Par, simulacro_cada_dias, N).
simulacro_problemas(Par, K) :- param_valor(Par, simulacro_problemas, K).
simulacro_banda_min(Par, N) :- param_valor(Par, simulacro_banda_min, N).
simulacro_banda_max(Par, N) :- param_valor(Par, simulacro_banda_max, N).
verificacion_cada_dias(Par, N) :- param_valor(Par, verificacion_cada_dias, N).
verificacion_pct_x(Par, P) :- param_valor(Par, verificacion_pct_x, P).

% problemas_simulacro(+Par, +Catalogo, +Intentos, +Resueltos, +Estados, +Pares, +Nivel, -Problemas)
%   Devuelve hasta K términos candidato(Id, Rating, Minutos, Temas, con_tema)
%   en orden determinista (cercanía a Nivel, desempate por Id alfabético).
%   OJO: MinR es Nivel - Bmin (RESTA, a diferencia de candidatos.pl).
problemas_simulacro(Par, _Catalogo, _Intentos, _Resueltos, _Estados, _Pares, _Nivel, []) :-
    simulacro_problemas(Par, K),
    K =< 0,
    !.
problemas_simulacro(Par, Catalogo, Intentos, Resueltos, Estados, Pares, Nivel, Problemas) :-
    simulacro_problemas(Par, K),
    simulacro_banda_min(Par, Bmin),
    simulacro_banda_max(Par, Bmax),
    MinR is Nivel - Bmin,
    MaxR is Nivel + Bmax,
    intentos_ids(Intentos, IntentosIds),
    problemas_lista(Catalogo, Lista),
    include(tiene_rating, Lista, ConRating),
    findall(candidato(Id, Rating, Minutos, Temas, con_tema),
        (   member(P, ConRating),
            problema_id(P, Id),
            problema_rating(P, Rating),
            Rating >= MinR,
            Rating =< MaxR,
            \+ memberchk(Id, IntentosIds),
            \+ memberchk(Id, Resueltos),
            temas_seguidos(Par, P, Temas),
            Temas \== [],
            todos_trabajables(Temas, Pares, Estados),
            algun_tema_trabajado(Temas, Estados),
            limite_por_rating(Par, Rating, Minutos)
        ),
        Todos),
    sort(Todos, SinDups),
    ordenar_simulacro(SinDups, Nivel, Ordenados),
    tomar_primeros(Ordenados, K, Problemas),
    !.

% Cierto de forma determinista si al menos un tema seguido está en
% estado en_progreso o dominado dentro de Estados.
algun_tema_trabajado([T|_Ts], Estados) :-
    memberchk(estado(T, Estado), Estados),
    (   Estado == en_progreso ; Estado == dominado ),
    !.
algun_tema_trabajado([_T|Ts], Estados) :-
    algun_tema_trabajado(Ts, Estados).

% Ordena por abs(Rating - Nivel) ascendente y desempata por Id alfabético.
ordenar_simulacro(Candidatos, Nivel, Ordenados) :-
    maplist(clave_simulacro(Nivel), Candidatos, ParesClave),
    keysort(ParesClave, ParesOrd),
    maplist(valor_simulacro, ParesOrd, Ordenados).

clave_simulacro(Nivel,
                candidato(Id, Rating, Minutos, Temas, Grupo),
                clave(Dist, Id)-candidato(Id, Rating, Minutos, Temas, Grupo)) :-
    Dist is abs(Rating - Nivel).

valor_simulacro(_Clave-C, C).

% ---------------------------------------------------------------------------
% F3-02: selección de verificación de dominio
% ---------------------------------------------------------------------------

% temas_a_verificar(+Intentos, +Catalogo, +Verificaciones, -Temas)
%   Devuelve los temas en estado dominado (según estado_tema_con_verificaciones/5)
%   ordenados por antigüedad de su última verificación (ascendente: el que lleve
%   más tiempo sin verificarse primero). Si no hay verificación previa del tema,
%   usa la fecha de su último intento en Intentos. Empate -> orden alfabético.
temas_a_verificar(Par, Intentos, Catalogo, Idx, Verificaciones, Temas) :-
    temas_del_catalogo(Par, Catalogo, TodosTemas),
    include(tema_es_dominado_verif(Par, Intentos, Idx, Verificaciones),
            TodosTemas, Dominados),
    maplist(clave_antiguedad_verif(Par, Intentos, Idx, Verificaciones),
            Dominados, Pares),
    keysort(Pares, Ordenados),
    maplist(valor_simulacro, Ordenados, Temas),
    !.

tema_es_dominado_verif(Par, Intentos, Idx, Verificaciones, Tema) :-
    estado_tema_con_verificaciones(Par, Tema, Intentos, Idx, Verificaciones, dominado).

clave_antiguedad_verif(Par, Intentos, Idx, Verificaciones, Tema,
                       clave(FechaRef, Tema)-Tema) :-
    (   ultima_verificacion_de_tema(Tema, Verificaciones,
                                    verificacion(FechaRef, Tema, _P, _R)) ->
        true
    ;   include(intento_de_tema(Par, Tema, Idx), Intentos, DeTema),
        DeTema \== [] ->
        last(DeTema, UltimoIntento),
        intento_fecha(UltimoIntento, FechaRef)
    ;   FechaRef = '0000-00-00'
    ).

% problema_verificacion(+Catalogo, +Intentos, +Resueltos, +Estados, +Pares, +Tema, +Nivel, -Problema)
%   Semidet: selecciona un problema candidato(Id, Rating, Minutos, Temas, con_tema)
%   para verificar Tema:
%   - Tema debe estar dominado en Estados (RF-7.1).
%   - No figura en Intentos ni en Resueltos (RF-7.2).
%   - Tiene Tema entre sus temas seguidos y todos sus temas seguidos son trabajables (RF-3.1).
%   - Minutos = floor(verificacion_pct_x * X / 100) (RF-7.3).
%   - Elige el más cercano a Nivel (desempate por Id alfabético).
%   - Falla limpiamente si Tema no es dominado o no hay problema elegible.
problema_verificacion(Par, Catalogo, Intentos, Resueltos, Estados, Pares, Tema, Nivel, Problema) :-
    memberchk(estado(Tema, dominado), Estados),
    verificacion_pct_x(Par, PctX),
    intentos_ids(Intentos, IntentosIds),
    problemas_lista(Catalogo, Lista),
    include(tiene_rating, Lista, ConRating),
    findall(candidato(Id, Rating, MinVerif, Temas, con_tema),
        (   member(P, ConRating),
            problema_id(P, Id),
            \+ memberchk(Id, IntentosIds),
            \+ memberchk(Id, Resueltos),
            temas_seguidos(Par, P, Temas),
            memberchk(Tema, Temas),
            todos_trabajables(Temas, Pares, Estados),
            problema_rating(P, Rating),
            limite_por_rating(Par, Rating, LimiteNormal),
            MinVerif is LimiteNormal * PctX // 100
        ),
        Todos),
    Todos \== [],
    sort(Todos, SinDups),
    ordenar_simulacro(SinDups, Nivel, [Problema|_]),
    !.

% ---------------------------------------------------------------------------
% F3-03: anclaje de eventos al calendario
% ---------------------------------------------------------------------------

% eventos_de_plan_avisos(+N, +Fechas, +Disponibles, +CtxEventos,
%                        -Eventos, -Avisos, -EventosMeta)
%   1. Ancla simulacros (k * cada_sim <= N, periodo disjunto [(k-1)*cada+1 .. min(k*cada, N)]).
%      Cada simulacro requiere exactamente simulacro_problemas(K) problemas
%      distintos; si no hay K problemas elegibles, no se forma bloque parcial (D11).
%      Si no cabe en ningún día libre del período, se emite aviso sin asignar.
%   2. Ancla verificaciones (k * cada_ver - cada_ver // 2 <= N, mismo período
%      disjunto) en días libres distintos de cualquier simulacro y de otras
%      verificaciones, rotando por temas_a_verificar/4 y excluyendo problemas ya
%      usados en eventos previos. Si ningún día libre del período tiene hueco,
%      se emite aviso sin asignar.
%   3. Devuelve Eventos, Avisos y EventosMeta con los motivos:
%      - "simulacro (día D, K problemas)"
%      - "verificación de <tema> (<PctX> % de X)"
eventos_de_plan_avisos(Par, N, Fechas, Disponibles, CtxEventos, Idx, Eventos, Avisos, EventosMeta) :-
    CtxEventos = ctx_eventos(Catalogo, Intentos, Resueltos, Estados, Pares, Nivel, Verificaciones),
    anclas_simulacro(Par, N, AnclasSim),
    anclar_simulacros(Par, AnclasSim, Fechas, Disponibles, Catalogo, Intentos, Resueltos,
                      Estados, Pares, Nivel, [], EventosSim, Ocupados1,
                      Excluidos1, AvisosSim, MetaSim),
    anclas_verificacion(Par, N, AnclasVer),
    temas_a_verificar(Par, Intentos, Catalogo, Idx, Verificaciones, TemasDom),
    anclar_verificaciones(Par, AnclasVer, TemasDom, Disponibles, Catalogo, Intentos,
                          Excluidos1, Estados, Pares, Nivel, Ocupados1,
                          EventosVer, AvisosVer, MetaVer),
    append(EventosSim, EventosVer, Eventos),
    append(AvisosSim, AvisosVer, Avisos),
    append(MetaSim, MetaVer, EventosMeta),
    !.

% --- Anclas de simulacro: ancla(Ancla, Ini, Fin) ---
anclas_simulacro(Par, N, Anclas) :-
    simulacro_cada_dias(Par, Cada),
    (   Cada > 0, N > 0 ->
        anclas_simulacro_k(1, Cada, N, Anclas)
    ;   Anclas = []
    ).

anclas_simulacro_k(K, Cada, N, [ancla(Dia, Ini, Fin)|Rest]) :-
    Dia is K * Cada,
    Dia =< N,
    !,
    Ini is (K - 1) * Cada + 1,
    Fin is min(K * Cada, N),
    K1 is K + 1,
    anclas_simulacro_k(K1, Cada, N, Rest).
anclas_simulacro_k(_K, _Cada, _N, []).

% --- Anclas de verificación: ancla(Ancla, Ini, Fin) ---
anclas_verificacion(Par, N, Anclas) :-
    verificacion_cada_dias(Par, Cada),
    (   Cada > 0, N > 0 ->
        anclas_verif_k(1, Cada, N, Anclas)
    ;   Anclas = []
    ).

anclas_verif_k(K, Cada, N, [ancla(Dia, Ini, Fin)|Rest]) :-
    Dia0 is K * Cada - (Cada // 2),
    Dia is max(1, Dia0),
    Ini is (K - 1) * Cada + 1,
    Ini =< N,
    Dia =< N,
    !,
    Fin is min(K * Cada, N),
    K1 is K + 1,
    anclas_verif_k(K1, Cada, N, Rest).
anclas_verif_k(_K, _Cada, _N, []).

% --- Colocación de simulacros ---
anclar_simulacros(_Par, [], _Fechas, _Disp, _Cat, _Int, Res, _Est, _Pares, _Niv,
                  _Ocup, [], [], Res, [], []).
anclar_simulacros(Par, [ancla(Ancla, Ini, Fin)|Rest], Fechas, Disponibles, Cat, Int, Res0,
                  Est, Pares, Nivel, Ocup0,
                  Eventos, OcupOut, ResOut, Avisos, Meta) :-
    simulacro_problemas(Par, KProb),
    problemas_simulacro(Par, Cat, Int, Res0, Est, Pares, Nivel, Probs),
    length(Probs, LenProbs),
    (   KProb > 0, LenProbs =:= KProb ->
        sumar_costes_cands(Probs, Carga),
        (   elegir_dia_libre(Ini, Fin, Ancla, Carga, Disponibles, Ocup0, DiaElegido) ->
            nth1(DiaElegido, Fechas, Fecha),  % día de calendario (fecha real), no relativo a la ventana (B1)
            format(string(Motivo), 'simulacro (~w, ~w problemas)', [Fecha, KProb]),
            evento_items_meta(Probs, simulacro, Motivo, MetaEsta),
            ids_cands(Probs, NuevosIds),
            append(Res0, NuevosIds, Res1),
            anclar_simulacros(Par, Rest, Fechas, Disponibles, Cat, Int, Res1, Est, Pares, Nivel,
                              [DiaElegido|Ocup0], EventosRest, OcupOut, ResOut,
                              Avisos, MetaRest),
            Eventos = [evento(simulacro, DiaElegido, Carga, Probs)|EventosRest],
            append(MetaEsta, MetaRest, Meta)
        ;   format(string(Aviso),
                   'simulacro del período que empieza el día ~w sin asignar: ningún día con tiempo suficiente',
                   [Ini]),
            anclar_simulacros(Par, Rest, Fechas, Disponibles, Cat, Int, Res0, Est, Pares, Nivel,
                              Ocup0, Eventos, OcupOut, ResOut, AvisosRest, Meta),
            Avisos = [Aviso|AvisosRest]
        )
    ;   anclar_simulacros(Par, Rest, Fechas, Disponibles, Cat, Int, Res0, Est, Pares, Nivel,
                          Ocup0, Eventos, OcupOut, ResOut, Avisos, Meta)
    ).

% --- Colocación de verificaciones (rotando entre temas dominados) ---
anclar_verificaciones(_Par, [], _Temas, _Disp, _Cat, _Int, _Res, _Est, _Pares, _Niv,
                      _Ocup, [], [], []).
anclar_verificaciones(_Par, _Anclas, [], _Disp, _Cat, _Int, _Res, _Est, _Pares, _Niv,
                      _Ocup, [], [], []) :- !.
anclar_verificaciones(Par, [ancla(Ancla, Ini, Fin)|Rest], Temas, Disponibles, Cat, Int,
                      Res0, Est, Pares, Nivel, Ocup0,
                      Eventos, Avisos, Meta) :-
    (   elegir_tema_y_prob_verif(Par, Temas, Cat, Int, Res0, Est, Pares, Nivel,
                                 TemaElegido, Prob, TemasRotados) ->
        Prob = candidato(Id, _R, Carga, _Ts, _G),
        (   elegir_dia_libre(Ini, Fin, Ancla, Carga, Disponibles, Ocup0, DiaElegido) ->
            verificacion_pct_x(Par, PctX),
            format(string(Motivo), 'verificación de ~s (~w % de X)', [TemaElegido, PctX]),
            MetaEsta = [evento_item(Id, verificacion, Motivo)],
            anclar_verificaciones(Par, Rest, TemasRotados, Disponibles, Cat, Int,
                                  [Id|Res0], Est, Pares, Nivel, [DiaElegido|Ocup0],
                                  EventosRest, Avisos, MetaRest),
            Eventos = [evento(verificacion, DiaElegido, Carga, [Prob])|EventosRest],
            append(MetaEsta, MetaRest, Meta)
        ;   format(string(Aviso),
                   'verificacion del período que empieza el día ~w sin asignar: ningún día con tiempo suficiente',
                   [Ini]),
            anclar_verificaciones(Par, Rest, Temas, Disponibles, Cat, Int,
                                  Res0, Est, Pares, Nivel, Ocup0,
                                  Eventos, AvisosRest, Meta),
            Avisos = [Aviso|AvisosRest]
        )
    ;   anclar_verificaciones(Par, Rest, Temas, Disponibles, Cat, Int,
                              Res0, Est, Pares, Nivel, Ocup0,
                              Eventos, Avisos, Meta)
    ).

% Prueba los temas en orden; cuando uno tiene problema válido, lo elige y
% rota ese tema al final de la lista para que el siguiente evento verifique otro.
elegir_tema_y_prob_verif(Par, [T|Ts], Cat, Int, Res, Est, Pares, Nivel,
                         TemaElegido, Prob, TemasRotados) :-
    (   problema_verificacion(Par, Cat, Int, Res, Est, Pares, T, Nivel, Prob0) ->
        TemaElegido = T,
        Prob = Prob0,
        append(Ts, [T], TemasRotados)
    ;   elegir_tema_y_prob_verif(Par, Ts, Cat, Int, Res, Est, Pares, Nivel,
                                 TemaElegido, Prob, RestRot),
        TemasRotados = [T|RestRot]
    ).

% Día libre en [Ini..Fin] donde Carga =< Disponible(D), más cercano a Ancla
% (desempate por día menor). Falla limpiamente si ninguno cabe.
elegir_dia_libre(Ini, Fin, Ancla, Carga, Disponibles, Ocupados, DiaElegido) :-
    findall(clave(Dist, D)-D,
        (   between(Ini, Fin, D),
            \+ memberchk(D, Ocupados),
            nth1(D, Disponibles, Disp),
            Carga =< Disp,
            Dist is abs(D - Ancla)
        ),
        Candidatos),
    Candidatos \== [],
    keysort(Candidatos, [_-DiaElegido|_]),
    !.

sumar_costes_cands([], 0).
sumar_costes_cands([candidato(_, _, C, _, _)|Rest], Total) :-
    sumar_costes_cands(Rest, R),
    Total is C + R.

ids_cands([], []).
ids_cands([candidato(Id, _, _, _, _)|Rest], [Id|Ids]) :-
    ids_cands(Rest, Ids).

evento_items_meta([], _Tipo, _Motivo, []).
evento_items_meta([candidato(Id, _, _, _, _)|Rest], Tipo, Motivo,
                  [evento_item(Id, Tipo, Motivo)|MetaRest]) :-
    evento_items_meta(Rest, Tipo, Motivo, MetaRest).
