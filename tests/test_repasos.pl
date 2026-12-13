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
    cargar_parametros('config/parametros.pl', Par),
    Intentos = [
        intento('1850A', '2026-11-20', 20, no, no, 1)  % fallo: no_resuelto
    ],
    lista_repasos(Par, Intentos, Cat, Lista),
    assertion(Lista = [repaso('1850A', '2026-11-20', no_resuelto, 800, 20,
                              ["implementation","math"])]).

% ---- AC1: fallo_con_motivo_ayuda ----
% Un fallo por ayuda (resuelto dentro del limite y con ayuda) entra en la
% lista con ese motivo.
test(fallo_con_motivo_ayuda) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    Intentos = [
        intento('1850A', '2026-11-20', 15, si, si, 1)  % fallo: ayuda
    ],
    lista_repasos(Par, Intentos, Cat, Lista),
    assertion(Lista = [repaso('1850A', '2026-11-20', ayuda, 800, 15,
                              ["implementation","math"])]).

% ---- AC2: superado_sale_de_lista ----
% Un fallo seguido de un acierto posterior (resuelto a tiempo y sin ayuda) saca
% el problema de la lista.
test(superado_sale_de_lista) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    Intentos = [
        intento('1850A', '2026-11-20', 20, no, no, 1),  % fallo: no_resuelto
        intento('1850A', '2026-11-21', 15, no, si, 2)    % acierto (1850A, 800, <=20)
    ],
    lista_repasos(Par, Intentos, Cat, Lista),
    assertion(Lista = []).

% ---- AC2: recaida_acierto_despues_fallo_entra ----
% Un fallo, un acierto y un nuevo fallo posterior (recaida) vuelve a meter el
% problema en la lista, con los datos del ultimo fallo.
test(recaida_acierto_despues_fallo_entra) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    Intentos = [
        intento('1850A', '2026-11-20', 20, no, no, 1),  % fallo: no_resuelto
        intento('1850A', '2026-11-21', 15, no, si, 2),  % acierto: sale de la lista
        intento('1850A', '2026-11-22', 25, si, no, 3)   % fallo: no_resuelto+ayuda+tiempo
    ],
    lista_repasos(Par, Intentos, Cat, Lista),
    assertion(Lista = [repaso('1850A', '2026-11-22', no_resuelto, 800, 25,
                              ["implementation","math"])]).

% ---- AC3: lista_sin_duplicados_determinista ----
% Sin duplicados (un repaso por problema, con los datos del ULTIMO fallo),
% en el orden de aparicion del ultimo fallo, y mismo historial -> misma lista
% en el mismo orden, sin get_time/1 ni ordenaciones inestables.
test(lista_sin_duplicados_determinista) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    Intentos = [
        intento('1850A',  '2026-11-20', 20, no, no, 1),  % fallo: no_resuelto
        intento('1850B1', '2026-11-21', 25, no, si, 2),  % fallo: tiempo (25 > 20)
        intento('1850A',  '2026-11-23', 30, no, si, 3)   % fallo posterior: tiempo (30 > 20)
    ],
    % 1850A aparece UNA vez, DESPUES de 1850B1 (su ultimo fallo es mas
    % reciente), con la FechaFallado, Motivo y Minutos del ultimo fallo.
    lista_repasos(Par, Intentos, Cat, Lista1),
    assertion(Lista1 = [
        repaso('1850B1', '2026-11-21', tiempo, 1000, 25, ["implementation","math"]),
        repaso('1850A',  '2026-11-23', tiempo, 800,  30, ["implementation","math"])
    ]),
    findall(repaso('1850A',_,_,_,_,_), member(repaso('1850A',_,_,_,_,_), Lista1),
            SoloA),
    assertion(SoloA = [repaso('1850A', '2026-11-23', tiempo, 800, 30, _)]),
    % determinismo: dos ejecuciones con el mismo historial dan la misma lista
    lista_repasos(Par, Intentos, Cat, Lista2),
    assertion(Lista1 = Lista2).

% ---- Regresion: dos fallos del MISMO problema en la MISMA fecha ----
% El repaso toma los datos del ultimo intento de esa fecha (motivo tiempo y
% 25 minutos del segundo intento), no del primero (no_resuelto, 10 minutos).
test(misma_fecha_minutos_del_ultimo_intento) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    Intentos = [
        intento('1850A', '2026-11-20', 10, no, no, 1),  % fallo: no_resuelto
        intento('1850A', '2026-11-20', 25, no, si, 2)   % fallo: tiempo, mismo dia
    ],
    lista_repasos(Par, Intentos, Cat, Lista),
    assertion(Lista = [repaso('1850A', '2026-11-20', tiempo, 800, 25,
                              ["implementation","math"])]).

% ---- AC4: resuelto_previamente_no_entra ----
% Los problemas del archivo --resueltos no entran por fallos antiguos. La
% exclusion la hace excluir_resueltos/3, predicado de produccion de
% src/repasos.pl (no una copia local de la prueba).
test(resuelto_previamente_no_entra) :-
    cargar_cat(Cat),
    cargar_parametros('config/parametros.pl', Par),
    leer_resueltos('tests/fixtures/resueltos_mini.txt', Resueltos),
    assertion(member('1850A', Resueltos)),
    assertion(member('1850B2', Resueltos)),
    \+ member('1850C', Resueltos),
    Intentos = [
        intento('1850A',  '2026-11-20', 20, no, no, 1),  % fallo antiguo, pero 1850A esta resuelto
        intento('1850B2', '2026-11-21', 20, no, no, 2),  % fallo antiguo, pero 1850B2 esta resuelto
        intento('1850C',  '2026-11-22', 30, si, no, 3)   % fallo, 1850C NO esta resuelto
    ],
    % filtrado con el predicado real de produccion
    excluir_resueltos(Intentos, Resueltos, Filtrados),
    lista_repasos(Par, Filtrados, Cat, Lista),
    % solo 1850C entra
    assertion(Lista = [repaso('1850C', '2026-11-22', no_resuelto, 1400, 30,
                              ["dp","greedy"])]),
    % los resueltos no aparecen
    \+ member(repaso('1850A',_,_,_,_,_), Lista),
    \+ member(repaso('1850B2',_,_,_,_,_), Lista),
    % la variante lista_repasos/4 produce el mismo resultado
    lista_repasos(Par, Intentos, Cat, Resueltos, Lista4),
    assertion(Lista4 = Lista).

:- end_tests(repasos).