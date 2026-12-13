:- encoding(utf8).
% Consulta del límite de tiempo por rating, según la tabla editable
% limite_tiempo de config/parametros.pl (leída del dict inmutable Par).
:- use_module(library(error)).

% límite_por_rating(+Par, +Rating, -Minutos): busca la fila cuyo rango contenga
% el rating; la última fila no tiene tope superior (inf). Si el rating cae
% en un hueco entre filas, usa el tramo inferior más cercano (mayor
% rating_min que no excede el rating), de modo que el predicado nunca
% falle para un rating razonable.
% Determinista: once/1 no deja choicepoints cuando acierta una fila.
limite_por_rating(Par, Rating, Minutos) :-
    param(Par, limite_tiempo, Tramos),
    once(
        (   member([Min, Max, T], Tramos),
            (   Max = inf -> Min =< Rating
            ;   Min =< Rating, Rating =< Max
            ),
            Minutos = T
        ;   findall(Min0-T0,
                    (   member([Min0, _Max0, T0], Tramos),
                        Min0 =< Rating
                    ),
                    Tramos0),
            Tramos0 \== [],
            keysort(Tramos0, Ordenados),
            last(Ordenados, _-Minutos)
        )
    ).

% rating_o_error(+Par, +Rating, -Limite): devuelve el límite del rating o
% lanza dato_invalido(parametros, rating_sin_tramo(Rating)) cuando no hay
% tramo que lo cubra. Par es el dict inmutable de parámetros de la ejecución.
rating_o_error(Par, Rating, Limite) :-
    (   limite_por_rating(Par, Rating, Limite) ->
        true
    ;
        throw(error(dato_invalido(parametros, rating_sin_tramo(Rating)), _))
    ).
