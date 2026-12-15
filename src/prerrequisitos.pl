:- encoding(utf8).
% Lectura del archivo de prerrequisitos (CSV con cabecera: tema, prerrequisito),
% cierre transitivo (ancestros) y detección de ciclos.
% Una línea que empieza por # es comentario; las líneas vacías se ignoran.
% Una línea con menos de dos columnas produce error: con archivo y línea,
% y termina con código 1.

:- use_module(library(lists)).
:- use_module('../src/lector_tabla').

% Lee el archivo de prerrequisitos y devuelve lista de pares tema-prerrequisito.
% Cualquier error de datos escribe 'error:' en stderr con archivo y línea
% y termina con código 1.
leer_prerrequisitos(Archivo, Pares) :-
    (   exists_file(Archivo) ->
        leer_tabla(Archivo, [tema,prerrequisito], fila_a_par_prer, Pares)
    ;
        throw(error(dato_invalido(Archivo, archivo_no_encontrado), _))
    ).





% Convierte una fila de prerrequisitos CSV en Tema-Prerrequisito. Linea es
% el numero de linea fisica de la fila (cabecera = 1) y se nombra en los
% errores; el lector sustituye el origen por la ruta del archivo.
fila_a_par_prer(Fila, Linea, Tema-Prerrequisito) :-
    (   Fila = [T,P] ->
        atom_string(Tema, T),
        (   atom_length(Tema, 0) ->
            throw(error(dato_invalido(_, Linea, linea_prer_mal_formada), _))
        ;   atom_string(Prerrequisito, P)
        )
    ;   throw(error(dato_invalido(_, Linea, linea_prer_mal_formada), _))
    ).



% Ancestros directos e indirectos de un tema (cierre transitivo).
% Devuelve lista de temas ancestros, sin duplicados, sin el tema mismo.
ancestros(Tema, Pares, Ancestros) :-
    ancestros_visitado(Tema, Pares, [], Visitados),
    list_to_set(Visitados, Set),
    (   member(Tema, Set) -> delete(Set, Tema, Ancestros) ; Ancestros = Set ).

ancestros_visitado(Tema, _Pares, Visitados, Visitados) :-
    member(Tema, Visitados).
ancestros_visitado(Tema, Pares, Visitados, Salida) :-
    \+ member(Tema, Visitados),
    findall(Pre, (member(Tema-Pre, Pares), Pre \= ""), Pres),
    anc_lista(Pres, Pares, [Tema|Visitados], Salida).

anc_lista([], _Pares, Visitados, Visitados).
anc_lista([Pre|Rest], Pares, Visitados, Salida) :-
    ancestros_visitado(Pre, Pares, Visitados, V1),
    anc_lista(Rest, Pares, V1, Salida).

% Detecta un ciclo en los pares de prerrequisitos.
% Devuelve la lista de temas que forman el ciclo, o [] si no hay ninguno.
ciclo_prerrequisitos(Pares, Ciclo) :-
    findall(T, member(T-_, Pares), Temas),
    list_to_set(Temas, TSet),
    buscar_ciclo_desde(TSet, Pares, Ciclo).

buscar_ciclo_desde([], _Pares, []).
buscar_ciclo_desde([T|Rest], Pares, Ciclo) :-
    (   dfs_ciclo(T, Pares, [T], Ciclo) -> true
    ;   buscar_ciclo_desde(Rest, Pares, Ciclo)
    ).

dfs_ciclo(Tema, Pares, Camino, Ciclo) :-
    findall(Pre, (member(Tema-Pre, Pares), Pre \= ""), Pres),
    (   member(Pre, Pres),
        (   member(Pre, Camino) ->
            extraer_ciclo(Camino, Pre, Ciclo)
        ;   dfs_ciclo(Pre, Pares, [Pre|Camino], Ciclo)
        )
    ;   false
    ).

extraer_ciclo(Camino, Nodo, Ciclo) :-
    append(Prefix, [Nodo|_Resto], Camino),
    reverse(Prefix, Ruta),
    append([Nodo], Ruta, Ciclo).
