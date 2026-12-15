:- module(lector_tabla, [leer_tabla/4, linea_ignorada/1, validar_cabecera/3]).
:- encoding(utf8).
% Lector común de tablas CSV construido sobre library(csv).
% Sustituye los cuatro bucles de lectura de historial.pl, disponibilidad.pl,
% prerrequisitos.pl y verificaciones.pl.
%
% Cada fila se asocia a su número de línea físico en el archivo (la cabecera
% es la línea 1), de modo que un error de datos puede nombrar archivo y
% línea. Las líneas en blanco y comentario se ignoran en cualquier posición
% y no desplazan la cuenta: los números se cuentan sobre todas las líneas
% del archivo, ignoradas incluidas.

:- use_module(library(csv)).
:- use_module(library(lists)).

%% leer_tabla(+Ruta, +Cabecera, +Constructor, -Filas)
%
% Lee el archivo CSV de Ruta, ignora las líneas en blanco y comentario,
% valida que la primera fila significativa coincida con Cabecera y convierte
% cada fila restante con Constructor, que es ternario:
% Constructor(Campos, Linea, Termino), donde Linea es el número de línea
% físico de esa fila en el archivo (cabecera = 1).
%
% Los errores nombran el archivo y la línea concreta:
%   - linea_mal_formada(N): la fila de la línea N no tiene las columnas de
%     Cabecera, o su texto no es CSV válido. Antes esta situación fallaba en
%     silencio (exit 1 sin mensaje) o salía como error crudo de
%     library(csv), sin archivo ni línea.
%   - cabecera_incorrecta: la cabecera no coincide, o no hay filas.
%   - fila_rechazada(N, Campos): el constructor falló con la fila de la
%     línea N.
leer_tabla(Ruta, Cabecera, Constructor, Filas) :-
    setup_call_cleanup(
        open(Ruta, read, In, [encoding(utf8)]),
        leer_tabla_en(Ruta, Cabecera, Constructor, In, Filas),
        close(In)).

leer_tabla_en(Ruta, Cabecera, Constructor, In, Filas) :-
    read_string(In, _, Txt),
    split_string(Txt, "\n", "\r", Lineas0),
    findall(N-L, (nth1(N, Lineas0, L), \+ linea_ignorada(L)), Pares),
    agrupar_filas(Pares, Grupos),                 % [linea(N, TextoDeFila)]
    length(Cabecera, NCols),
    comprobar_columnas(Ruta, NCols, Grupos),
    maplist(grupo_a_campos, Grupos, FilasListas),  % [linea(N, Campos)]
    (   validar_cabecera(FilasListas, Cabecera, Cuerpo)
    ->  true
    ;   throw(error(dato_invalido(Ruta, cabecera_incorrecta), _)),
        Cuerpo = []
    ),
    maplist(construir_termino(Ruta, Constructor), Cuerpo, Filas).

% --- líneas y filas -------------------------------------------------------

% Una línea es ignorable si, tras normalizar espacios, está vacía o empieza
% por '#'. Se ignora en cualquier posición del archivo.
linea_ignorada(L) :-
    normalize_space(atom(A), L),
    (   A == ''
    ;   sub_atom(A, 0, _, _, '#')
    ).

% Agrupa las líneas significativas en filas. Una fila ocupa las líneas
% consecutivas que haga falta hasta que las comillas dobles quedan
% balanceadas, porque un campo entre comillas puede contener comas y saltos
% de línea. Cada grupo guarda el número de línea físico donde empieza.
agrupar_filas([], []).
agrupar_filas([N-L|Ps], [linea(N, Txt)|Fs]) :-
    comillas(L, C),
    (   C mod 2 =:= 0 ->
        Txt = L,
        agrupar_filas(Ps, Fs)
    ;   agrupar_multilinea(Ps, C, [L], Resto, Txt),
        agrupar_filas(Resto, Fs)
    ).

% Continúa una fila cuyas comillas quedaron abiertas (Desbalance es impar:
% comillas sin cerrar). Devuelve las líneas que sobran para la siguiente
% fila. Si el archivo acaba sin cerrarlas, la fila se lleva todo el resto y
% la comprobación de columnas la rechaza con su primera línea.
agrupar_multilinea([], _Desbalance, Acum, [], Txt) :-
    reverse(Acum, Ord),
    atomic_list_concat(Ord, "\n", Txt).
agrupar_multilinea([_N-L2|Ps], Desbalance, Acum, Resto, Txt) :-
    comillas(L2, C2),
    D2 is Desbalance + C2,
    (   D2 mod 2 =:= 0 ->
        reverse([L2|Acum], Ord),
        atomic_list_concat(Ord, "\n", Txt),
        Resto = Ps
    ;   agrupar_multilinea(Ps, D2, [L2|Acum], Resto, Txt)
    ).

% Número de comillas dobles de una línea.
comillas(L, N) :-
    string_codes(L, Cs),
    comillas_(Cs, 0, N).

comillas_([], N, N).
comillas_([0'"|Cs], A, N) :- !, A1 is A + 1, comillas_(Cs, A1, N).
comillas_([_|Cs], A, N) :- comillas_(Cs, A, N).

% --- columnas y campos ----------------------------------------------------

% Comprueba que cada fila tenga exactamente NCols columnas y rechaza con la
% primera que no cumpla, nombrando su línea del archivo. El texto se parsea
% con csv//1 (el propio parser de library(csv)), de modo que las comas y los
% saltos dentro de comillas no cuentan como separadores.
comprobar_columnas(_Ruta, _NCols, []).
comprobar_columnas(Ruta, NCols, [linea(_N, Txt)|Gs]) :-
    campos_de_linea(Txt, NCols),
    !,
    comprobar_columnas(Ruta, NCols, Gs).
comprobar_columnas(Ruta, _NCols, [linea(N, _Txt)|_]) :-
    throw(error(dato_invalido(Ruta, linea_mal_formada(N)), _)).

% Columnas de una fila: parsea con csv//1 exigiendo una única fila y cuenta
% sus campos. Falla si el texto no es CSV válido o no tiene NCols campos.
% Opciones del parser: se mantienen las de csv_read_stream/3 que usaba este
% lector, en particular convert(false), para que los campos lleguen como
% atomos y un campo numerico no se convierta en numero sin pasar por la
% validacion de su columna.
opciones_csv([strip(true), convert(false)]).

campos_de_linea(Txt, NCols) :-
    opciones_csv(Opts),
    string_codes(Txt, Cs),
    catch(phrase(csv([Fila], Opts), Cs), _, fail),
    row_a_lista(Fila, Campos),
    length(Campos, NCols).

grupo_a_campos(linea(N, Txt), linea(N, Campos)) :-
    opciones_csv(Opts),
    string_codes(Txt, Cs),
    phrase(csv([Fila], Opts), Cs),
    row_a_lista(Fila, Campos).

% Compara la primera fila leída con Cabecera y devuelve el resto (Cuerpo).
validar_cabecera([linea(_N, Cabecera)|Cuerpo], Cabecera, Cuerpo).

% --- construcción de términos ---------------------------------------------

% Convierte una fila en su término con el Constructor. El constructor lanza
% error(dato_invalido(Origen, Linea, Detalle), _) con el origen sin concretar
% (no conoce la ruta); aquí se sustituye por la ruta real. Un fallo del
% constructor (no una excepción) también es un error de fila y se nombra con
% su número de línea.
construir_termino(Ruta, Constructor, linea(N, Campos), Term) :-
    (   catch(call(Constructor, Campos, N, Term),
              error(dato_invalido(_, Linea, Detalle), Ctx),
              throw(error(dato_invalido(Ruta, Linea, Detalle), Ctx)))
    ->  true
    ;   throw(error(dato_invalido(Ruta, N, fila_rechazada(Campos)), _))
    ).

% csv_read_stream/3 devuelve cada fila como un término row(...); esta
% ayuda la convierte en la lista de campos que recibe el Constructor.
row_a_lista(Row, Lista) :-
    compound_name_arguments(Row, _, Lista).