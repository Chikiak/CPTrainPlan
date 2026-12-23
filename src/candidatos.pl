:- encoding(utf8).
% Selección de candidatos acotada (F0-04).
% Un candidato tiene rating, no aparece en el historial ni en resueltos
% previos, todos sus temas seguidos son trabajables y su rating esta en la
% banda [nivel+banda_nivel_min, nivel+banda_nivel_max].
% Los temas son strings, igual que en el catalogo y los prerrequisitos.

:- use_module(library(lists)).

% Parametros de seleccion (leídos del dict inmutable Par).
banda_nivel_min_param(Par, N) :- param_valor(Par, banda_nivel_min, N).
banda_nivel_max_param(Par, N) :- param_valor(Par, banda_nivel_max, N).
tope_por_tema_param(Par, N) :- param_valor(Par, tope_por_tema, N).
tope_total_candidatos_param(Par, N) :- param_valor(Par, tope_total_candidatos, N).
objetivo_dificultad(Par, Nivel, Objetivo) :- param_valor(Par, objetivo_dificultad_delta, Delta), Objetivo is Nivel + Delta.

% Temas seguidos de un problema: sus tags menos los ignorados, sin duplicados.
temas_seguidos(Par, P, Temas) :-
    problema_tags(P, Tags),
    temas_ignorados_lista(Par, Ignorados),
    include(tema_no_ignorado(Ignorados), Tags, Filtrados),
    list_to_set(Filtrados, Temas).

% Resueltos previos (opcional; si no hay archivo, lista vacia).
leer_resueltos_opcional(Archivo, Resueltos) :-
    (   exists_file(Archivo) -> leer_resueltos(Archivo, Resueltos)
    ;   Resueltos = []
    ).

% Devuelve candidato(Id, Rating, Minutos, Temas, Grupo), ordenado por
% cercania a nivel+150 y con el tope por tema y el tope total aplicados.
problemas_candidatos(Par, Catalogo, Intentos, Resueltos, Pares, Estados, Nivel, Candidatos) :-
    problemas_lista(Catalogo, Lista),
    include(tiene_rating, Lista, ConRating),
    banda_nivel_min_param(Par, Bmin),
    banda_nivel_max_param(Par, Bmax),
    MinR is Nivel + Bmin,
    MaxR is Nivel + Bmax,
    intentos_ids(Intentos, IntentosIds),
    findall(candidato(Id, Rating, Minutos, Temas, Grupo),
        (   member(P, ConRating),
            problema_id(P, Id),
            problema_rating(P, Rating),
            Rating >= MinR,
            Rating =< MaxR,
            \+ member(Id, IntentosIds),
            \+ member(Id, Resueltos),
            temas_seguidos(Par, P, Temas),
            (   Temas = [] -> Grupo = sin_tema
            ;   Grupo = con_tema
            ),
            % M1: el pre-filtro todos_trabajables/3 se elimina de problemas_candidatos/8.
            % El gating real de F1-04 lo hace cabe_en_dia/4 + min_dia/4 en
            % src/preferencias.pl con los estados progresados por día; un
            % candidato que nunca llega a ser trabajable se descarta limpiamente
            % (min_dia falla, sin crash).
            limite_por_rating(Par, Rating, Minutos)
        ),
        Todos),
    sort(Todos, TodosSinDups),
    ordenar_por_cercania(Par, TodosSinDups, Nivel, Ordenados),
    seleccionar_por_tema_y_total(Par, Ordenados, Pares, Estados, Nivel, Candidatos).

% Identificadores de problemas que aparecen en el historial.
intentos_ids(Intentos, Ids) :-
    maplist(intento_problema, Intentos, Ids).

todos_trabajables([], _, _).
todos_trabajables([T|Ts], Pares, Estados) :-
    tema_trabajable(T, Pares, Estados),
    todos_trabajables(Ts, Pares, Estados).

% Ordena por cercania a nivel+150 y desempata por identificador alfabetico.
ordenar_por_cercania(Par, Candidatos, Nivel, Ordenados) :-
    objetivo_dificultad(Par, Nivel, Objetivo),
    maplist(cercania_pair(Objetivo), Candidatos, ParesClave),
    keysort(ParesClave, OrdenadosPares),
    maplist(valor_cercania, OrdenadosPares, Ordenados).

cercania_pair(Objetivo,
              candidato(Id, Rating, Minutos, Temas, Grupo),
              clave(Cercania, Id)-candidato(Id, Rating, Minutos, Temas, Grupo)) :-
    Cercania is abs(Rating - Objetivo).

valor_cercania(_-Candidato, Candidato).

% Recorre todos los candidatos por cercania y mantiene un contador por tema.
% Si un multi-tag no cabe por uno de sus temas, se descarta y el recorrido
% continua: otro candidato puede rellenar el cupo de sus demas temas. Asi el
% resultado final nunca supera el tope por etiqueta ni deja huecos evitables.
% Los argumentos de contexto ya se aplicaron al construir Ordenados.
seleccionar_por_tema_y_total(Par, Ordenados, _Pares, _Estados, _Nivel, Seleccionados) :-
    tope_por_tema_param(Par, TopeTema),
    tope_total_candidatos_param(Par, TopeTotal),
    once((
        filtrar_por_tope_tema(Ordenados, TopeTema, Filtrados),
        tomar_primeros(Filtrados, TopeTotal, Seleccionados)
    )).

filtrar_por_tope_tema(Lista, TopeTema, Salida) :-
    maplist(candidato_temas, Lista, TodasListas),
    append(TodasListas, Todos),
    sort(Todos, TodosTemas),
    maplist(contador_cero, TodosTemas, Contadores0),
    filtrar_por_tope_tema(Lista, TopeTema, Contadores0, [], Temp),
    reverse(Temp, Salida).

filtrar_por_tope_tema([], _, _, Acumulados, Acumulados).
filtrar_por_tope_tema([C|Rest], TopeTema, Contadores, Acumulados, Salida) :-
    candidato_temas(C, TemasC),
    (   algun_tema_en_tope_cont(TemasC, Contadores, TopeTema) ->
        filtrar_por_tope_tema(Rest, TopeTema, Contadores, Acumulados, Salida)
    ;   incrementar_contadores(TemasC, Contadores, ContadoresNuevos),
        filtrar_por_tope_tema(Rest, TopeTema, ContadoresNuevos, [C|Acumulados], Salida)
    ).

algun_tema_en_tope_cont([T|_Ts], Contadores, TopeTema) :-
    contador_para(T, Contadores, N),
    N >= TopeTema.
algun_tema_en_tope_cont([_|Ts], Contadores, TopeTema) :-
    algun_tema_en_tope_cont(Ts, Contadores, TopeTema).

contador_cero(Tema, Tema-0).
contador_para(Tema, [Tema-N|_], N).
contador_para(Tema, [_|Rest], N) :- contador_para(Tema, Rest, N).
contador_para(_, [], 0).

incrementar_contadores([], Contadores, Contadores).
incrementar_contadores([T|Ts], Contadores, ContadoresNuevos) :-
    (   member(T-N, Contadores) ->
        N1 is N + 1,
        select(T-N, Contadores, Resto),
        append(Resto, [T-N1], Contadores1)
    ;   append(Contadores, [T-1], Contadores1)
    ),
    incrementar_contadores(Ts, Contadores1, ContadoresNuevos).

% (sin_tema) participa en el mismo tope que cualquier otro grupo.
candidato_temas(candidato(_Id, _Rating, _Minutos, [], sin_tema), [sin_tema]).
candidato_temas(candidato(_Id, _Rating, _Minutos, Temas, con_tema), Temas).

% Toma los primeros N elementos de Lista, manteniendo el orden.
tomar_primeros([], _, []).
tomar_primeros([_|_], 0, []).
tomar_primeros([C|Cs], N, [C|Resto]) :-
    N > 0,
    N1 is N - 1,
    tomar_primeros(Cs, N1, Resto).
