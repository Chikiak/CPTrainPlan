:- module(lector_tabla, [leer_tabla/4, linea_ignorada/1, validar_cabecera/3]).
:- encoding(utf8).
% Lector común de tablas CSV construido sobre library(csv).
% Sustituye los cuatro bucles de lectura de historial.pl, disponibilidad.pl,
% prerrequisitos.pl y verificaciones.pl.

:- use_module(library(csv)).
:- use_module(library(lists)).

%% leer_tabla(+Ruta, +Cabecera, +Constructor, -Filas)
%
% Lee el archivo CSV de Ruta, ignora en cualquier posición las líneas en
% blanco y las líneas comentario (que empiezan por '#'), valida que la
% primera fila significativa coincida con Cabecera y convierte cada fila
% restante con Constructor (binario: Constructor(Fila, Termino)).
%
% Lanza error(dato_invalido(Ruta, cabecera_incorrecta), _) cuando la
% cabecera no coincide o el archivo no tiene filas significativas.
leer_tabla(Ruta, Cabecera, Constructor, Filas) :-
    setup_call_cleanup(
        open(Ruta, read, In, [encoding(utf8)]),
        (   read_string(In, _, Txt),
            split_string(Txt, "\n", "\r", Lineas0),
            exclude(linea_ignorada, Lineas0, Lineas1),
            atomic_list_concat(Lineas1, "\n", Limpio),
            open_string(Limpio, In2),
            csv_read_stream(In2, Filas0, [strip(true), convert(false)]),
            maplist(row_a_lista, Filas0, FilasListas),
            (   validar_cabecera(FilasListas, Cabecera, Cuerpo)
            ->  true
            ;   throw(error(dato_invalido(Ruta, cabecera_incorrecta), _)),
                Cuerpo = []
            ),
            maplist(Constructor, Cuerpo, Filas),
            close(In2) ),
        close(In)).

% Una línea es ignorable si, tras normalizar espacios, está vacía o empieza
% por '#'. Se ignora en cualquier posición del archivo.
linea_ignorada(L) :-
    normalize_space(atom(A), L),
    (   A == ''
    ;   sub_atom(A, 0, _, _, '#')
    ).

% Compara la primera fila leída con Cabecera y devuelve el resto (Cuerpo).
% Falla cuando no coinciden (o no hay primera fila); el error con la ruta
% se lanza desde leer_tabla/4, que sí conoce Ruta.
validar_cabecera([Cabecera|Cuerpo], Cabecera, Cuerpo).

% csv_read_stream/3 devuelve cada fila como un término row(...); esta
% ayuda la convierte en la lista de campos que recibe el Constructor.
row_a_lista(Row, Lista) :-
    compound_name_arguments(Row, _, Lista).
