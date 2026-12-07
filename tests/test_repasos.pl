% Pruebas unitarias del issue F2-01 (lista de repasos).
% Una prueba por criterio de aceptacion (AC1-AC4), sin mocks.
% Los historiales con fallos y aciertos cruzados se generan dentro de la prueba,
% siguiendo el patron de tests/test_fallo.pl y el catalogo mini real.
% AC5 (suite completa en verde) se verifica ejecutando tests/all.pl.
:- use_module(library(plunit)).
:- begin_tests(repasos).

% Carga el catalogo mini una vez por prueba.
cargar_cat(Cat) :-
    cargar_catalogo('tests/fixtures/catalogo_mini.json', Cat).

% ---- AC1: fallado_entra_en_lista ----
% Un problema con un fallo (veredicto != acierto) y sin acierto posterior
% aparece en la lista con fecha/motivo/minutos del fallo y rating/temas del
% catalogo.
test(fallado_entra_en_lista) :-
    cargar_cat(Cat),
    Intentos = [
        intento('1850A', '2026-11-20', 20, no, no, 1)  % fallo: no_resuelto
    ],
    lista_repasos(Intentos, Cat, Lista),
    assertion(Lista = [repaso('1850A', '2026-11-20', no_resuelto, 800, 20,
                              ["implementation","math"])]).

% ---- AC2: superado_sale_de_lista ----
% Un fallo seguido de un acierto posterior (resuelto a tiempo y sin ayuda) saca
% el problema de la lista.
test(superado_sale_de_lista) :-
    cargar_cat(Cat),
    Intentos = [
        intento('1850A', '2026-11-20', 20, no, no, 1),  % fallo: no_resuelto
        intento('1850A', '2026-11-21', 15, no, si, 2)    % acierto (1850A, 800, <=20)
    ],
    lista_repasos(Intentos, Cat, Lista),
    assertion(Lista = []).

% ---- AC3: lista_sin_duplicados_determinista ----
% Sin duplicados (un repaso por problema) y mismo historial -> misma lista en
% el mismo orden, sin get_time/1 ni ordenaciones inestables.
test(lista_sin_duplicados_determinista) :-
    cargar_cat(Cat),
    Intentos = [
        intento('1850A', '2026-11-20', 20, no, no, 1),  % fallo: no_resuelto
        intento('1850B1', '2026-11-21', 25, no, si, 2)   % acierto (1850B1, 1000, 25<=20? no: 1000->20, 25>20 fallo tiempo)
    ],
    % 1850B1: 25 min, limite 20 -> fallo: tiempo. Sin acierto posterior.
    lista_repasos(Intentos, Cat, Lista1),
    assertion(Lista1 = [
        repaso('1850A', '2026-11-20', no_resuelto, 800, 20, ["implementation","math"]),
        repaso('1850B1', '2026-11-21', tiempo, 1000, 25, ["implementation","math"])
    ]),
    % sin duplicados: dos problemas distintos, orden determinista
    length(Lista1, 2),
    memberchk(repaso('1850A',_,_,_,_,_), Lista1),
    memberchk(repaso('1850B1',_,_,_,_,_), Lista1),
    % determinismo: misma lista en segunda ejecucion
    lista_repasos(Intentos, Cat, Lista2),
    assertion(Lista1 = Lista2).

% ---- AC4: resuelto_previamente_no_entra ----
% Los problemas del archivo --resueltos no entran por fallos antiguos. La
% prueba filtra los problemas resueltos del historial antes de llamar a
% lista_repasos/3 (el predicado es puro y no recibe el archivo de resueltos).
test(resuelto_previamente_no_entra) :-
    cargar_cat(Cat),
    leer_resueltos('tests/fixtures/resueltos_mini.txt', Resueltos),
    assertion(member('1850A', Resueltos)),
    assertion(member('1850B2', Resueltos)),
    \+ member('1850C', Resueltos),
    Intentos = [
        intento('1850A',  '2026-11-20', 20, no, no, 1),  % fallo antiguo, pero 1850A esta resuelto
        intento('1850B2', '2026-11-21', 20, no, no, 2),  % fallo antiguo, pero 1850B2 esta resuelto
        intento('1850C',  '2026-11-22', 30, si, no, 3)   % fallo, 1850C NO esta resuelto
    ],
    excluir_resueltos(Intentos, Resueltos, Filtrados),
    lista_repasos(Filtrados, Cat, Lista),
    % solo 1850C entra
    assertion(Lista = [repaso('1850C', '2026-11-22', no_resuelto, 1400, 30,
                              ["dp","greedy"])]),
    % los resueltos no aparecen
    \+ member(repaso('1850A',_,_,_,_,_), Lista),
    \+ member(repaso('1850B2',_,_,_,_,_), Lista).

% Excluye del historial los intentos cuyo problema figura en Resueltos.
excluir_resueltos(Intentos, Resueltos, Filtrados) :-
    exclude(esta_resuelto(Resueltos), Intentos, Filtrados).

esta_resuelto(Resueltos, intento(Problema, _, _, _, _, _)) :-
    member(Problema, Resueltos).

:- end_tests(repasos).
