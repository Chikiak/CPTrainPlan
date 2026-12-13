:- encoding(utf8).
% Carga inmutable de los parametros de config/parametros.pl.
%
% Cada fila del archivo es un hecho Nombre(Arg1, Arg2, ...) y se agrupa por
% nombre en un dict cuya clave es el nombre y cuyo valor es la lista de listas
% de argumentos (una fila por cada cláusula con ese nombre). El dict es
% inmutable: se crea una vez por ejecucion y se pasa como argumento a todos los
% predicados que leen parametros, en lugar de leer cláusulas dinámicas del
% contexto de usuario.

cargar_parametros(Ruta, Par) :-
    setup_call_cleanup(
        open(Ruta, read, In, [encoding(utf8)]),
        leer_hechos(In, Hechos),
        close(In)),
    dict_create(Par, parametros, Hechos).

leer_hechos(In, Hechos) :-
    read_term(In, T, []),
    (   T == end_of_file
    ->  Hechos = []
    ;   (   T =.. [Nombre|Args], atom(Nombre), Nombre \== ':-'
        ->  leer_hechos(In, Resto),
            agregar_hecho(Nombre, Args, Resto, Hechos)
        ;   leer_hechos(In, Hechos)
        )
    ).

agregar_hecho(Nombre, Args, [Nombre-Previos|Resto], [Nombre-[Args|Previos]|Resto]) :- !.
agregar_hecho(Nombre, Args, [Par|Resto], [Par|Nuevos]) :-
    agregar_hecho(Nombre, Args, Resto, Nuevos).
agregar_hecho(Nombre, Args, [], [Nombre-[Args]]).

% param(+Par, +Nombre, -Valores): Valores es la lista de listas de argumentos
% de todas las filas llamadas Nombre (p. ej. Tramos = [[0,1000,20],...]).
param(Par, Nombre, Valores) :- get_dict(Nombre, Par, Valores).

% param_valor(+Par, +Nombre, -Valor): Valor es el unico argumento de la fila
% Nombre (p. ej. repaso_pct_max(40) -> Valor = 40).
param_valor(Par, Nombre, Valor) :- get_dict(Nombre, Par, [[Valor]|_]).
