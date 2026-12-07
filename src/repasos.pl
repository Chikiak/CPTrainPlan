% Lista de repasos a partir del historial de intentos.
%
% lista_repasos(+Intentos, +Catalogo, -Lista)
%   Lista = [repaso(Problema, FechaFallado, Motivo, Rating, Minutos, Temas)]
%   Un repaso por problema cuyo ÚLTIMO veredicto es un fallo, es decir, que no
%   tiene acierto posterior (está "sin superar").
%   FechaFallado, Motivo y Minutos son los del último fallo; Rating y Temas
%   vienen del catálogo. Los veredictos se deducen con veredictos_de_intentos/3
%   de src/fallo.pl, sin modificarlo.
%   Sin duplicados: un repaso por problema. Orden: aparición del último fallo
%   en el historial (determinista).
%   Dato puro deducido: no toca el plan ni la salida (eso es F2-02/F2-03).
%   RNF-5: sin get_time/1 ni aleatoriedad.

:- use_module(library(lists)).

lista_repasos(Intentos, Catalogo, Lista) :-
    veredictos_de_intentos(Intentos, Catalogo, Veredictos),
    repasos_de_veredictos(Veredictos, Intentos, Catalogo, Lista).

% Itera los veredictos en orden cronológico. Emite un repaso cuando llega a la
% ÚLTIMA aparición de un problema y esa última veredicto es un fallo. Así un
% problema solo aparece una vez, en el orden de su último fallo.
repasos_de_veredictos([], _, _, []).
repasos_de_veredictos([veredicto(Fecha, Problema, Veredicto, Motivos)|Rest],
                      Intentos, Catalogo, Lista) :-
    (   member(veredicto(_, Problema, _, _), Rest) ->
        % este problema vuelve a aparecer más adelante: no emitir todavía
        repasos_de_veredictos(Rest, Intentos, Catalogo, Lista)
    ;
        % última aparición de este problema
        (   Veredicto = fallo ->
            repaso_de_veredicto(Fecha, Problema, Motivos,
                                Intentos, Catalogo, Repaso),
            Lista = [Repaso|RLista]
        ;
            Lista = RLista
        ),
        repasos_de_veredictos(Rest, Intentos, Catalogo, RLista)
    ).

% Construye un repaso a partir del último veredicto (fallo) de un problema.
%   Motivo      = primer motivo del fallo (orden no_resuelto, ayuda, tiempo).
%   Rating      = rating del problema en el catálogo.
%   Minutos     = minutos del intento que produjo ese fallo.
%   Temas       = tags del problema en el catálogo.
repaso_de_veredicto(Fecha, Problema, Motivos, Intentos, Catalogo,
                    repaso(Problema, Fecha, Motivo, Rating, Minutos, Temas)) :-
    Motivos = [Motivo|_],
    find_problema(Catalogo, Problema, P),
    problema_rating(P, Rating),
    problema_tags(P, Temas),
    intento_del_fallo(Intentos, Problema, Fecha, Minutos).

% Primer intento del problema en la fecha dada (el que generó el fallo).
intento_del_fallo(Intentos, Problema, Fecha, Minutos) :-
    (   member(intento(Problema, Fecha, Minutos, _, _, _), Intentos) -> true
    ;   format(user_error,
               'error: no se encuentra el intento del fallo (~s, ~s)~n',
               [Problema, Fecha]),
        halt(1)
    ).
