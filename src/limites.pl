:- encoding(utf8).
% Consulta del límite de tiempo por rating, según la tabla editable
% limite_tiempo en config/parametros.pl (consultada en el contexto de usuario).
:- use_module(library(error)).

% límite_por_rating(+Rating, -Minutos): busca la fila cuyo rango contenga
% el rating; la última fila no tiene tope superior (inf). Si el rating cae
% en un hueco entre filas, usa el tramo inferior más cercano (mayor
% rating_min que no exceda el rating), de modo que el predicado nunca
% falle para un rating razonable.
% Determinista: once/1 no deja choicepoints cuando acierta una fila.
limite_por_rating(Rating, Minutos) :-
    once(
        (   limite_tiempo(Min, Max, Minutos),
            (   Max = inf -> Min =< Rating
            ;   Min =< Rating, Rating =< Max
            )
        ;   findall(Min0-Minutos0,
                    (   limite_tiempo(Min0, _Max0, Minutos0),
                        Min0 =< Rating
                    ),
                    Tramos),
            Tramos \== [],
            keysort(Tramos, Ordenados),
            last(Ordenados, _-Minutos)
        )
    ).

% rating_o_error(+Params, +Rating, -Limite): devuelve el límite del rating o
% lanza dato_invalido(parametros, rating_sin_tramo(Rating)) cuando no hay
% tramo que lo cubra. Params documenta el origen de los parámetros; el tramo
% se consulta de las cláusulas límite_tiempo/3 del contexto de usuario.
rating_o_error(_Params, Rating, Limite) :-
    (   limite_por_rating(Rating, Limite) ->
        true
    ;
        throw(error(dato_invalido(parametros, rating_sin_tramo(Rating)), _))
    ).
