:- encoding(utf8).
% Lista de repasos a partir del historial de intentos.
%
% lista_repasos(+Par, +Intentos, +Catalogo, -Lista)
%   Lista = [repaso(Problema, FechaFallado, Motivo, Rating, Minutos, Temas)]
%
%   Un repaso por problema cuyo ÚLTIMO veredicto es un fallo, es decir, que no
%   tiene acierto posterior (está "sin superar").
%   FechaFallado, Motivo y Minutos son los del último fallo; Rating y Temas
%   vienen del catálogo. Los veredictos se deducen con veredictos_de_intentos/4
%   de src/fallo.pl, pasándole el dict Par inmutable.
%   Sin duplicados: un repaso por problema. Orden: aparición del último fallo
%   en el historial (determinista).
%   Dato puro deducido: no toca el plan ni la salida (eso es F2-02/F2-03).
%   RNF-5: sin get_time/1 ni aleatoriedad.
%
% lista_repasos(+Par, +Intentos, +Catalogo, +Resueltos, -Lista)
%   Variante para AC4 (F2-01): antes de deducir, descarta del historial los
%   intentos de los problemas que figuran en Resueltos (archivo --resueltos
%   de F0-02), que ya están superados, y delega en lista_repasos/4.
%   excluir_resueltos/3 es el predicado de producción que hace ese filtrado
%   (lo usan las pruebas de F2-01 y queda disponible para la CLI y para
%   F2-02/F2-03, que mantienen lista_repasos/4 como está).
%
% Errores: estos predicados son puros, así que nunca halt(1). Si un fallo
% llega sin motivos (imposible según src/fallo.pl) o el intento del fallo no
% se encuentra, se lanza throw(error(...)). halt(1) queda reservado en el
% proyecto para errores de entrada de ficheros (src/historial.pl,
% src/catalogo.pl, src/fallo.pl, src/main.pl).

:- use_module(library(lists)).

lista_repasos(Par, Intentos, Catalogo, Lista) :-
    problemas_lista(Catalogo, ListaProbs),
    indice_catalogo(ListaProbs, Idx),
    veredictos_de_intentos(Par, Intentos, Idx, Veredictos),
    repasos_de_veredictos(Veredictos, Intentos, Catalogo, Lista).

% AC4: variante que además excluye los problemas ya resueltos (--resueltos).
lista_repasos(Par, Intentos, Catalogo, Resueltos, Lista) :-
    excluir_resueltos(Intentos, Resueltos, SinResueltos),
    lista_repasos(Par, SinResueltos, Catalogo, Lista).

% Itera los veredictos en orden cronológico. Emite un repaso cuando llega a la
% ÚLTIMA aparición de un problema y ese veredicto es distinto de acierto
% (no_resuelto, ayuda o tiempo). Así un problema solo aparece una vez, en el
% orden de su último fallo.
repasos_de_veredictos([], _, _, []).
repasos_de_veredictos([veredicto(Fecha, Problema, Veredicto, Motivos)|Rest],
                       Intentos, Catalogo, Lista) :-
    (   member(veredicto(_, Problema, _, _), Rest) ->
        % este problema vuelve a aparecer más adelante: no emitir todavía
        repasos_de_veredictos(Rest, Intentos, Catalogo, Lista)
    ;
        % última aparición de este problema
        (   Veredicto \= acierto ->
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
%   Minutos     = minutos del ÚLTIMO intento del problema en FechaFallado.
%   Temas       = tags del problema en el catálogo.
repaso_de_veredicto(Fecha, Problema, Motivos, Intentos, Catalogo,
                     repaso(Problema, Fecha, Motivo, Rating, Minutos, Temas)) :-
    (   Motivos = [Motivo|_] -> true
    ;   throw(error(motivos_vacios_en_fallo(Problema, Fecha),
                   'src/repasos.pl:repaso_de_veredicto/6'))
    ),
    problema_o_error(Catalogo, Problema, P),
    problema_rating(P, Rating),
    problema_tags(P, Temas),
    intento_del_fallo(Intentos, Problema, Fecha, Minutos).

% Minutos del ÚLTIMO intento del problema en la fecha dada: el intento que
% generó el veredicto con el que se emite el repaso. veredictos_de_intentos/3
% deducen en el mismo orden que Intentos (correspondencia 1 a 1) y a igual
% fecha se conserva el orden del fichero, así que basta tomar la última
% aparición de (Problema, Fecha) en Intentos.
intento_del_fallo(Intentos, Problema, Fecha, Minutos) :-
    (   reverse(Intentos, RevIntentos),
        member(intento(Problema, Fecha, Minutos, _, _, _), RevIntentos) -> true
    ;   throw(error(intento_no_encontrado(Problema, Fecha),
                   'src/repasos.pl:intento_del_fallo/4'))
    ).

% ---------------------------------------------------------------------------
% Filtro de problemas ya resueltos (F2-03, Puente A)
% ---------------------------------------------------------------------------

% excluir_resueltos(+Intentos, +Resueltos, -Filtrados)
%   Descarta del historial los intentos cuyo problema figura en Resueltos,
%   para que un problema ya resuelto no vuelva como repaso por fallos
%   anteriores (F2-03 AC1.4 / Puente A).
% esta_resuelto(+Resueltos, +Intento): cierto si el problema del intento
%   figura en la lista de problemas ya resueltos.
excluir_resueltos(Intentos, Resueltos, Filtrados) :-
    exclude(intento_de_resuelto(Resueltos), Intentos, Filtrados).

% El filtro de resueltos delega en esta_resuelto/2, predicado consultable.
intento_de_resuelto(Resueltos, intento(Problema, _, _, _, _, _)) :-
    esta_resuelto(Problema, Resueltos).

% Cierto si Problema figura en la lista Resueltos.
esta_resuelto(Problema, Resueltos) :-
    memberchk(Problema, Resueltos).
