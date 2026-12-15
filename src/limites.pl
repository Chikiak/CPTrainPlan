:- encoding(utf8).
% Consulta del límite de tiempo por rating, según la tabla editable
% limite_tiempo de config/parametros.pl (leída del dict inmutable Par).
:- use_module(library(error)).

% límite_por_rating(+Par, +Rating, -Minutos): busca la fila cuyo rango contenga
% el rating; la última fila no tiene tope superior (inf). Lanza dato_invalido
% si ningún tramo cubre el rating. Determinista: once/1 no deja choicepoints.
limite_por_rating(Par, Rating, Minutos) :-
    param(Par, limite_tiempo, Tramos),
    (   once(
            (   member([Min, Max, T], Tramos),
                (   Max = inf -> Min =< Rating
                ;   Min =< Rating, Rating =< Max
                ),
                Minutos = T
            ))
    ->  true
    ;   throw(error(dato_invalido(parametros, rating_sin_tramo(Rating)), _))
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
