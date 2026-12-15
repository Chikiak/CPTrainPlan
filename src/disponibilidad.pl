:- encoding(utf8).
% Lectura de la disponibilidad y fechas de los días para el plan.
% Una fila por día: fecha (ISO, YYYY-MM-DD) y minutos disponibles.
% La cabecera es "fecha,minutos". Las líneas en blanco y los comentarios
% (empiezan por #) se ignoran. Una fecha de más en el archivo se ignora.

:- use_module(library(lists)).
:- use_module('../src/lector_tabla').

% Cabecera esperada del archivo de disponibilidad.
cabecera_disponibilidad(["fecha", "minutos"]).

% Lee el archivo de disponibilidad y devuelve lista de pares Fecha-Minutos.
% Cualquier error de datos escribe 'error:' en stderr con archivo y línea
% y termina con código 1.
leer_disponibilidad(Archivo, Disponibilidad) :-
    (   exists_file(Archivo) ->
        leer_tabla(Archivo, [fecha,minutos], fila_a_par_disp, Disponibilidad)
    ;
        throw(error(dato_invalido(Archivo, archivo_no_encontrado), _))
    ).





% Convierte una fila de disponibilidad CSV en Fecha-Minutos. Linea es el
% numero de linea fisica de la fila (cabecera = 1); los validadores lo
% reciben para nombrarlo en sus errores.
fila_a_par_disp([F,M], Linea, Fecha-Minutos) :-
    atom_string(FechaStr, F),
    validar_fecha_disp(FechaStr, _, Linea),
    Fecha = FechaStr,
    validar_minutos_disp(Minutos, M, _, Linea).

validar_fecha_disp(FechaStr, Archivo, LineaNum) :-
    % Reutiliza la validación completa de fecha de src/historial.pl
    % (forma ISO + día válido según mes, incluido bisiesto).
    % La excepción (formato_no_iso o fecha_inexistente) se propaga al
    % llamador; no queda cláusula muerta tras el corte.
    validar_fecha(FechaStr, Archivo, LineaNum).

% Minutos: entero no negativo compuesto solo por digitos (sin + ni - ni
% espacios). Contrato igual que validar_minutos de src/historial.pl.
validar_minutos_disp(Minutos, MinStr, _Archivo, _LineaNum) :-
    minutos_solo_digitos(MinStr),
    atom_string(MinAtom, MinStr),
    atom_number(MinAtom, Minutos),
    integer(Minutos),
    Minutos >= 0,
    !.
validar_minutos_disp(_Minutos, MinStr, Archivo, LineaNum) :-
    throw(error(dato_invalido(Archivo, LineaNum, minutos_no_numericos(MinStr)), _)).

minutos_solo_digitos(MinStr) :-
    string_chars(MinStr, Chars),
    maplist(es_digito_de_disp, Chars).

es_digito_de_disp(C) :- char_type(C, digit).

% La fecha del día d es Hoy más d-1 días. Devuelve lista de fechas ISO.
% Implementación manual y determinista (sin zona horaria, para reproducibilidad).
fechas_de_plan(Hoy, N, Fechas) :-
    parse_fecha(Hoy, A, M, D),
    fechas_desde(A, M, D, 1, N, [], Acum),
    reverse(Acum, Fechas).

fechas_desde(_A, _M, _Dia, D, N, Acum, Acum) :- D > N, !.
fechas_desde(A, M, Dia, D, N, Acum, Salida) :-
    formato_fecha(A, M, Dia, Fecha),
    D1 is D + 1,
    sumar_un_dia(A, M, Dia, A1, M1, Dia1),
    fechas_desde(A1, M1, Dia1, D1, N, [Fecha|Acum], Salida).

% parse_fecha("YYYY-MM-DD", Ano, Mes, Dia).
parse_fecha(Fecha, A, M, D) :-
    split_string(Fecha, "-", "", [A0, M0, D0]),
    number_string(A, A0),
    number_string(M, M0),
    number_string(D, D0).

% sumar_un_dia(A,M,D, A1,M1,D1): avanza un día calendario.
sumar_un_dia(A, M, D, A1, M1, D1) :-
    dias_mes(A, M, DiasMes),
    (   D < DiasMes ->
        A1 = A, M1 = M, D1 is D + 1
    ;   M < 12 ->
        A1 = A, M1 is M + 1, D1 = 1
    ;   A1 is A + 1, M1 = 1, D1 = 1
    ).

formato_fecha(A, M, D, Fecha) :-
    numero_a_atomo_dos_digitos(M, Ms),
    numero_a_atomo_dos_digitos(D, Ds),
    number_chars(A, Ac),
    atomic_list_concat(Ac, "", As),
    atom_concat(As, "-", P1),
    atom_concat(P1, Ms, P2),
    atom_concat(P2, "-", P3),
    atom_concat(P3, Ds, Fecha).

numero_a_atomo_dos_digitos(N, S) :-
    (   N < 10 ->
        number_chars(N, [C]),
        atom_concat("0", C, S)
    ;
        number_chars(N, Chars),
        atomic_list_concat(Chars, "", S)
    ).

% Busca los minutos disponibles de una fecha. Devuelve Minutos o falla si la
% fecha no está en el archivo (una fecha de más se ignora).
minutos_de_fecha(Fecha, Disponibilidad, Minutos) :-
    member(Fecha-Minutos, Disponibilidad).
