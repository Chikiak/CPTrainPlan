:- encoding(utf8).
% Deduccion del nivel de usuario a partir del historial de intentos (F1-01).
% Regla (MASTER.md seccion 7):
%   - Con >= 5 aciertos nuevos en el historial: nivel = mediana del rating de
%     los ultimos 10 aciertos nuevos (los repasos no cuentan).
%   - Con < 5 aciertos nuevos: se usa nivel_inicial de config/parametros.pl.
% Un acierto es un intento con veredicto acierto (resuelto=si, sin ayuda, a
% tiempo). Un acierto es "nuevo" si su problema no aparecio previamente en el
% historial (un problema repetido es un repaso y no cuenta).

:- use_module(library(lists)).

% nivel_del_historial(+Par, +Intentos, +Catalogo, -Nivel)
% Intentos ya ordenados por fecha (antiguo primero), como devuelve
% leer_historial/2. Catalogo para obtener el rating de cada problema.
nivel_del_historial(Par, Intentos, Idx, Nivel) :-
    aciertos_nuevos(Par, Intentos, Idx, [], Aciertos),
    (   length(Aciertos, N),
        param_valor(Par, nivel_min_aciertos, Min),
        N >= Min ->
        param_valor(Par, nivel_ventana, Ventana),
        ultimos_n(Aciertos, Ventana, Ultimos),
        maplist(rating_de_acierto(Idx), Ultimos, Ratings),
        mediana(Ratings, Nivel)
    ;
        nivel_inicial(Par, Nivel)
    ).

% nivel_inicial(+Par, -Nivel): nivel por defecto cuando hay pocos aciertos nuevos.
nivel_inicial(Par, Nivel) :- param_valor(Par, nivel_inicial, Nivel).

% dias_por_defecto(+Par, -Dias): numero de dias por defecto del plan.
dias_por_defecto(Par, Dias) :- param_valor(Par, dias_por_defecto, Dias).

% aciertos_nuevos(+Par, +Intentos, +Catalogo, +Vistos, -Aciertos)
% Filtra intentos con veredicto acierto cuyo problema no haya aparecido
% antes en el historial (Vistos acumula los problemas ya vistos).
aciertos_nuevos(_, [], _, _, []).
aciertos_nuevos(Par, [I|Rest], Idx, Vistos, Aciertos) :-
    (   veredicto_intento(Par, I, Idx, acierto, _Motivos),
        intento_problema(I, Id),
        \+ member(Id, Vistos) ->
        Aciertos = [I|Resto],
        aciertos_nuevos(Par, Rest, Idx, [Id|Vistos], Resto)
    ;
        aciertos_nuevos(Par, Rest, Idx, Vistos, Aciertos)
    ).

% ultimos_n(+Lista, +N, -Ultimos): los N ultimos elementos (o toda la lista
% si tiene menos de N). Orden conservado (antiguo primero).
ultimos_n(Lista, N, Ultimos) :-
    length(Lista, L),
    (   L =< N -> Ultimos = Lista
    ;   Drop is L - N,
        drop_n(Drop, Lista, Ultimos)
    ).

drop_n(0, Lista, Lista).
drop_n(N, [_|Rest], Resultado) :-
    N > 0,
    N1 is N - 1,
    drop_n(N1, Rest, Resultado).

% rating_de_acierto(+Catalogo, +Intento, -Rating): rating del problema del
% intento, leido del catalogo.
rating_de_acierto(Idx, Intento, Rating) :-
    intento_problema(Intento, Id),
    (   find_problema_idx(Idx, Id, P) ->
        problema_rating(P, Rating)
    ;   throw(error(dato_invalido(catalogo, problema_desconocido(Id)), _))
    ).

% mediana(+Ratings, -Mediana)
% Ordena y toma el elemento del medio (N impar) o el promedio entero de los
% dos del medio (N par). Resultados enteros, determinista.
mediana(Ratings, Mediana) :-
    length(Ratings, N),
    % msort/2 conserva duplicados (sort/2 los elimina y corrompería la mediana
    % cuando varios aciertos nuevos comparten el mismo rating).
    msort(Ratings, Ordenados),
    (   N mod 2 =:= 1 ->
        Medio is (N + 1) // 2,
        nth1(Medio, Ordenados, Mediana)
    ;
        Medio1 is N // 2,
        Medio2 is Medio1 + 1,
        nth1(Medio1, Ordenados, A),
        nth1(Medio2, Ordenados, B),
        Mediana is (A + B) // 2
    ).
