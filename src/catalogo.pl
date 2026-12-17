:- encoding(utf8).
% Lectura del catálogo de Codeforces: identificadores, enlaces y excluir
% problemas sin rating.
% Forma esperada del JSON: {"status":"OK","result":{"problems":[...]}}
% Los JSON se leen como dicts (json_read_dict/2).
% Por problema se usan: contestId, index, name, rating (opcional), tags.
% El límite de tiempo por rating vive en src/limites.pl (limite_por_rating/2).

:- use_module(library(json)).
:- use_module(library(lists)).

% Carga el catálogo desde Archivo y devuelve el diccionario raíz del JSON.
% Usa setup_call_cleanup para garantizar que el fichero se cierra aunque
% json_read_dict/2 falle. Si el archivo no existe, escribe un error y
% termina con código 1.
cargar_catalogo(Archivo, Catalogo) :-
    (   exists_file(Archivo) ->
        setup_call_cleanup(
            open(Archivo, read, In, [encoding(utf8)]),
            catch(json_read_dict(In, Catalogo), error(syntax_error(Formal), _),
                  throw(error(sintaxis_archivo(Archivo, Formal), _))),
            close(In))
    ;
        throw(error(dato_invalido(Archivo, archivo_no_encontrado), _))
    ).

% Un problema es un diccionario del array "result.problems".

problema_id(P, Id) :-
    get_dict(contestId, P, Cid),
    atom_number(CidAtom, Cid),
    get_dict(index, P, Index),
    atom_concat(CidAtom, Index, Id).

problema_enlace(P, Enlace) :-
    get_dict(contestId, P, Cid),
    atom_number(CidAtom, Cid),
    atom_concat('https://codeforces.com/problemset/problem/', CidAtom, Parte1),
    atom_concat(Parte1, '/', Parte2),
    get_dict(index, P, Index),
    atom_concat(Parte2, Index, Enlace).

problema_rating(P, Rating) :-
    get_dict(rating, P, Rating).

problema_tags(P, Tags) :-
    get_dict(tags, P, Tags0),
    maplist(atomizar_tag, Tags0, Tags).

atomizar_tag(Tag, Atom) :- atom_string(Atom, Tag).

problema_nombre(P, Nombre) :-
    get_dict(name, P, Nombre).

% Tiene rating (no se excluye)
tiene_rating(P) :-
    get_dict(rating, P, _).

problemas_lista(Catalogo, Lista) :-
    get_dict(result, Catalogo, Result),
    get_dict(problems, Result, Lista).

problemas_con_rating(Catalogo, Problemas) :-
    problemas_lista(Catalogo, Lista),
    include(tiene_rating, Lista, Problemas).

problemas_sin_rating(Catalogo, Problemas) :-
    problemas_lista(Catalogo, Lista),
    exclude(tiene_rating, Lista, Problemas).

resumen_catalogo(Catalogo, ConRating, SinRating, min_max(Min, Max)) :-
    problemas_con_rating(Catalogo, ConLista),
    problemas_sin_rating(Catalogo, SinLista),
    length(ConLista, ConRating),
    length(SinLista, SinRating),
    (   ConLista = [] ->
        Min = none,
        Max = none
    ;   maplist(problema_rating, ConLista, Ratings),
        list_min_max(Ratings, Min, Max)
    ).

list_min_max([H|T], Min, Max) :-
    list_min_max(T, H, H, Min, Max).

list_min_max([], MinAcc, MaxAcc, MinAcc, MaxAcc).
list_min_max([H|T], MinAcc, MaxAcc, Min, Max) :-
    (   H < MinAcc -> NewMin = H ; NewMin = MinAcc ),
    (   H > MaxAcc -> NewMax = H ; NewMax = MaxAcc ),
    list_min_max(T, NewMin, NewMax, Min, Max).

% Busca un problema por identificador (concurso+índice, sin separador).
% Determinista: once/1 no deja choicepoints tras encontrar la coincidencia.
find_problema(Catalogo, Id, P) :-
    problemas_lista(Catalogo, Lista),
    once((member(P, Lista), problema_id(P, Id))).

% problema_o_error(+Catalogo, +Id, -Problema): devuelve el problema o lanza
% dato_invalido(catalogo, problema_desconocido(Id)) cuando no se encuentra.
problema_o_error(Cat, Id, P) :-
    (   find_problema(Cat, Id, P)
    ->  true
    ;
        throw(error(dato_invalido(catalogo, problema_desconocido(Id)), _))
    ).

% Indice del catalogo: mapeo de identificador a problema, construido una vez.
indice_catalogo(Lista, Idx) :-
    foldl(agregar_al_indice, Lista, #{}, Idx).

agregar_al_indice(P, Acc, Nuevo) :-
    problema_id(P, Id),
    put_dict(Id, Acc, P, Nuevo).

find_problema_idx(Idx, Id, P) :- get_dict(Id, Idx, P).
