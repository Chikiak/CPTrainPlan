:- encoding(utf8).
% Lectura del historial de intentos (CSV con cabecera) y de problemas
% resueltos previos (texto, un identificador por línea, # comentario).

:- use_module(library(lists)).
:- use_module('../src/lector_tabla').

% Cabecera esperada del historial CSV.
cabecera_historial(["problema", "fecha", "minutos", "ayuda", "resuelto"]).

% Intento leído del historial: intento(Problema, Fecha, Minutos, Ayuda, Resuelto, Linea).
% Linea es el número de línea en el archivo (cabecera = línea 1).
% Ayuda y Resuelto son los átomos si/no.
% Fecha es un átomo ISO YYYY-MM-DD.

% Lee el archivo de historial CSV y devuelve una lista de intento/6,
% ordenada por fecha y, a igual fecha, por orden en el archivo.
% Cualquier error de datos escribe 'error:' en stderr con archivo y línea
% y termina con código 1.
leer_historial(Archivo, Intentos) :-
    (   exists_file(Archivo) ->
        leer_tabla(Archivo, [problema,fecha,minutos,ayuda,resuelto], fila_a_intento, Intentos0),
        maplist(par_fecha_intento, Intentos0, Pares),
        keysort(Pares, Ordenados),        % estable: a igual fecha conserva el archivo
        maplist(snd, Ordenados, Intentos)
    ;
        throw(error(dato_invalido(Archivo, archivo_no_encontrado), _))
    ).

par_fecha_intento(Intento, Fecha-Intento) :-
    intento_fecha(Intento, Fecha).



% Convierte una fila del historial CSV en intento/6. Linea es el numero de
% linea fisica de la fila en el archivo (cabecera = 1) y queda registrado en
% el intento; los validadores lo reciben para nombrarlo en sus errores.
fila_a_intento([P,F,M,A,R], Linea, intento(P,F,Minutos,Ayuda,Resuelto,Linea)) :-
    atom_string(Fecha, F),
    validar_fecha(Fecha, _, Linea),
    validar_minutos(Minutos, M, _, Linea),
    validar_si_no(Ayuda, A, _, Linea),
    validar_si_no(Resuelto, R, _, Linea).

linea_blanca(Linea) :-
    (   Linea = "" -> true
    ;   atom_string(AL, Linea),
        linea_blanca_atom(AL)
    ).

linea_blanca_atom(AL) :- atom_length(AL, 0), !.
linea_blanca_atom(AL) :-
    sub_atom(AL, 0, 1, _, C),
    char_type(C, space),
    sub_atom(AL, 1, _, _, Resto),
    linea_blanca_atom(Resto).



% Comprobación pura de fecha ISO YYYY-MM-DD: forma (4+2+2 dígitos, sin
% signos) y calendario completo (mes 1..12, día válido para el mes y el año).
% Determinista: falla sin imprimir nada ni llamar a halt/1 si no es válida.
fecha_iso_valida(Fecha) :-
    split_string(Fecha, "-", "", [A, M, D]),
    string_length(A, 4),
    string_length(M, 2),
    string_length(D, 2),
    maplist(es_digitos, [A, M, D]),
    atom_string(AAtom, A), atom_number(AAtom, Ano),
    atom_string(MAtom, M), atom_number(MAtom, Mes),
    atom_string(DAtom, D), atom_number(DAtom, Dia),
    integer(Ano), integer(Mes), integer(Dia),
    Mes >= 1, Mes =< 12,
    Dia >= 1, Dia =< 31,
    dia_valido_mes(Ano, Mes, Dia),
    !.

% Fecha ISO: YYYY-MM-DD, exactamente 4+2+2 dígitos, sin signos ni espacios.
% Dos errores distintos: formato_no_iso cuando el texto no cumple AAAA-MM-DD
% y fecha_inexistente cuando cumple el formato pero fecha_calendario_valida/3
% falla (día inexistente en el calendario). Lanza la excepción en lugar de
% detenerse con halt(1).
validar_fecha(Fecha, _Archivo, _LineaNum) :-
    fecha_formato_iso(Fecha),
    split_string(Fecha, "-", "", [A, M, D]),
    atom_string(AAtom, A), atom_number(AAtom, Ano),
    atom_string(MAtom, M), atom_number(MAtom, Mes),
    atom_string(DAtom, D), atom_number(DAtom, Dia),
    integer(Ano), integer(Mes), integer(Dia),
    fecha_calendario_valida(Ano, Mes, Dia),
    !.
validar_fecha(Fecha, Archivo, LineaNum) :-
    (   fecha_formato_iso(Fecha) ->
        throw(error(dato_invalido(Archivo, LineaNum, fecha_inexistente(Fecha)), _))
    ;
        throw(error(dato_invalido(Archivo, LineaNum, formato_no_iso(Fecha)), _))
    ).

% Solo la forma AAAA-MM-DD: 4+2+2 dígitos separados por '-', sin el calendario.
fecha_formato_iso(Fecha) :-
    split_string(Fecha, "-", "", [A, M, D]),
    string_length(A, 4),
    string_length(M, 2),
    string_length(D, 2),
    maplist(es_digitos, [A, M, D]).

es_digitos(S) :-
    S \= "",
    atom_string(AS, S),
    es_digitos_atom(AS).

es_digitos_atom(AS) :- atom_length(AS, 0), !.
es_digitos_atom(AS) :-
    sub_atom(AS, 0, 1, _, C),
    char_type(C, digit),
    sub_atom(AS, 1, _, _, Resto),
    es_digitos_atom(Resto).

% Año bisiesto según el calendario gregoriano.
bisiesto(A) :-
    A mod 4 =:= 0,
    (   A mod 100 =:= 0 -> A mod 400 =:= 0 ; true ).

% Días del mes M del año A (febrero 28/29 según bisiesto).
dias_mes(A, 2, 29) :- bisiesto(A), !.
dias_mes(_A, 2, 28).
dias_mes(_A, 1, 31). dias_mes(_A, 3, 31). dias_mes(_A, 4, 30).
dias_mes(_A, 5, 31). dias_mes(_A, 6, 30). dias_mes(_A, 7, 31).
dias_mes(_A, 8, 31). dias_mes(_A, 9, 30). dias_mes(_A, 10, 31).
dias_mes(_A, 11, 30). dias_mes(_A, 12, 31).

% Día D válido para el mes M del año A.
dia_valido_mes(A, M, D) :-
    dias_mes(A, M, Max),
    D =< Max.

% Número de días de cada mes (1..12); febrero según bisiesto/1.
dias_del_mes(1, _, 31).
dias_del_mes(2, Anyo, D) :- ( bisiesto(Anyo) -> D = 29 ; D = 28 ).
dias_del_mes(3, _, 31).
dias_del_mes(4, _, 30).
dias_del_mes(5, _, 31).
dias_del_mes(6, _, 30).
dias_del_mes(7, _, 31).
dias_del_mes(8, _, 31).
dias_del_mes(9, _, 30).
dias_del_mes(10, _, 31).
dias_del_mes(11, _, 30).
dias_del_mes(12, _, 31).

% Fecha completa válida: mes entre 1 y 12 y día entre 1 y los días del mes.
fecha_calendario_valida(Anyo, Mes, Dia) :-
    between(1, 12, Mes),
    dias_del_mes(Mes, Anyo, Max),
    between(1, Max, Dia).

% Minutos: entero no negativo compuesto solo por dígitos (sin + ni - ni espacios).
validar_minutos(Minutos, MinStr, _Archivo, _LineaNum) :-
    es_digitos(MinStr),
    atom_string(MinAtom, MinStr),
    atom_number(MinAtom, Minutos),
    integer(Minutos),
    Minutos >= 0,
    !.
validar_minutos(_Minutos, MinStr, Archivo, LineaNum) :-
    throw(error(dato_invalido(Archivo, LineaNum, minutos_no_numericos(MinStr)), _)).

validar_si_no(Valor, Str, Archivo, LineaNum) :-
    atom_string(ValorAtom, Str),
    (   ValorAtom = si -> Valor = si
    ;   ValorAtom = no -> Valor = no
    ;
        throw(error(dato_invalido(Archivo, LineaNum, valor_no_si_no(Str)), _))
    ).

intento_fecha(intento(_P, F, _M, _A, _R, _L), F).
intento_problema(intento(P, _F, _M, _A, _R, _L), P).
intento_minutos(intento(_P, _F, M, _A, _R, _L), M).
intento_ayuda(intento(_P, _F, _M, A, _R, _L), A).
intento_resuelto(intento(_P, _F, _M, _A, R, _L), R).
intento_linea(intento(_P, _F, _M, _A, _R, L), L).
snd(_-V, V).

% keysort es estable para claves iguales y leemos en orden de archivo, con lo que
% a igual fecha se conserva el orden de aparicion en el fichero.

% Lee problemas resueltos previos: un identificador por línea; # abre comentario;
% líneas vacías ignoradas. Devuelve lista de identificadores (átomos), sin duplicados.
leer_resueltos(Archivo, Resueltos) :-
    (   exists_file(Archivo) ->
        setup_call_cleanup(
            open(Archivo, read, In, [encoding(utf8)]),
            leer_resueltos_stream(In, [], Acum),
            close(In)),
        reverse(Acum, Rev),
        list_to_set(Rev, Resueltos)
    ;
        Resueltos = []
    ).

leer_resueltos_stream(In, Acum, Salida) :-
    read_line_to_string(In, Linea),
    (   Linea = end_of_file -> Salida = Acum
    ;   linea_blanca(Linea) ->
        leer_resueltos_stream(In, Acum, Salida)
    ;   es_comentario(Linea) ->
        leer_resueltos_stream(In, Acum, Salida)
    ;   atom_string(Id, Linea),
        leer_resueltos_stream(In, [Id|Acum], Salida)
    ).

% Línea comentario: '#' opcionalmente precedido por espacios en blanco.
es_comentario(Linea) :-
    atom_string(AL, Linea),
    es_comentario_atom(AL).

es_comentario_atom(AL) :-
    sub_atom(AL, 0, 1, _, C),
    (   C = # -> true
    ;   char_type(C, space),
        sub_atom(AL, 1, _, _, Resto),
        es_comentario_atom(Resto)
    ).
