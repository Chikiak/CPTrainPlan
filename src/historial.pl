:- encoding(utf8).
% Lectura del historial de intentos (CSV con cabecera) y de problemas
% resueltos previos (texto, un identificador por línea, # comentario).

:- use_module(library(lists)).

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
        setup_call_cleanup(
            open(Archivo, read, In, [encoding(utf8)]),
            (   leer_lineas(In, Archivo, 0, [], false, Linas),
                reverse(Linas, EnOrden),            % orden de archivo
                keysort(EnOrden, Ordenados),        % estable: a igual fecha conserva el archivo
                maplist(snd, Ordenados, Intentos)
            ),
            close(In))
    ;
        throw(error(dato_invalido(Archivo, archivo_no_encontrado), _))
    ).

% Lee una línea, valida que sea la cabecera esperada y sigue con las siguientes.
% Cada línea se lee una sola vez (la comprobación de fin de fichero no consume).
% Cabecera aceptada en la primera línea significativa (tras comentarios y
% líneas en blanco iniciales). HeaderSeen marca si ya se vio la cabecera.
leer_lineas(In, Archivo, N, Acum, HeaderSeen, Salida) :-
    read_line_to_string(In, Linea),
    (   Linea = end_of_file ->
        (   HeaderSeen = false ->
            throw(error(dato_invalido(Archivo, cabecera_historial_faltante), _))
        ;   Salida = Acum
        )
    ;   N1 is N + 1,
        (   HeaderSeen = false ->
            (   linea_blanca(Linea) ->
                leer_lineas(In, Archivo, N1, Acum, false, Salida)
            ;   es_comentario(Linea) ->
                leer_lineas(In, Archivo, N1, Acum, false, Salida)
            ;   es_cabecera(Linea) ->
                leer_lineas(In, Archivo, N1, Acum, true, Salida)
            ;
                throw(error(dato_invalido(Archivo, cabecera_historial_invalida(Linea)), _))
            )
        ;   HeaderSeen = true ->
            (   linea_blanca(Linea) ->
                leer_lineas(In, Archivo, N1, Acum, true, Salida)
            ;   leer_intento_linea(Linea, Archivo, N1, Intento),
                intento_fecha(Intento, Fecha),
                leer_lineas(In, Archivo, N1, [Fecha-Intento|Acum], true, Salida)
            )
        )
    ).

% La primera linea no vacia debe ser la cabecera valida.
es_cabecera(Linea) :-
    split_string(Linea, ",", "", Partes),
    cabecera_historial(Partes).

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

% Parsea una línea de datos: problema,fecha,minutos,ayuda,resuelto.
leer_intento_linea(Linea, Archivo, LineaNum, intento(Problema, Fecha, Minutos, Ayuda, Resuelto, LineaNum)) :-
    split_string(Linea, ",", "", Partes),
    (   length(Partes, 5) ->
        [PParte, FParte, MParte, AParte, RParte] = Partes,
        atom_string(Problema, PParte),
        atom_string(Fecha, FParte),
        validar_fecha(Fecha, Archivo, LineaNum),
        validar_minutos(Minutos, MParte, Archivo, LineaNum),
        validar_si_no(Ayuda, AParte, Archivo, LineaNum),
        validar_si_no(Resuelto, RParte, Archivo, LineaNum)
    ;
        throw(error(dato_invalido(Archivo, linea_historial_mal_formada(LineaNum)), _))
    ).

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
validar_fecha(Fecha, _Archivo, _LineaNum) :-
    fecha_iso_valida(Fecha), !.
validar_fecha(Fecha, Archivo, _LineaNum) :-
    throw(error(dato_invalido(Archivo, fecha_no_iso(Fecha)), _)).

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

% Minutos: entero no negativo compuesto solo por dígitos (sin + ni - ni espacios).
validar_minutos(Minutos, MinStr, _Archivo, _LineaNum) :-
    es_digitos(MinStr),
    atom_string(MinAtom, MinStr),
    atom_number(MinAtom, Minutos),
    integer(Minutos),
    Minutos >= 0,
    !.
validar_minutos(_Minutos, MinStr, Archivo, _LineaNum) :-
    throw(error(dato_invalido(Archivo, minutos_no_numericos(MinStr)), _)).

validar_si_no(Valor, Str, Archivo, _LineaNum) :-
    atom_string(ValorAtom, Str),
    (   ValorAtom = si -> Valor = si
    ;   ValorAtom = no -> Valor = no
    ;
        throw(error(dato_invalido(Archivo, valor_no_si_no(Str)), _))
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
