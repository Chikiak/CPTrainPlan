:- encoding(utf8).
% Lectura del archivo opcional de resultados de verificaciones (F3-02).
% Formato CSV con cabecera obligatoria: fecha,tema,problema,resultado
% Comentarios con '#' y líneas en blanco ignorados. Sin :- module/2.

:- use_module(library(lists)).
:- use_module('../src/lector_tabla').

cabecera_verificaciones(["fecha", "tema", "problema", "resultado"]).

% leer_verificaciones(+Archivo, -Verificaciones)
%   Devuelve lista de verificacion(Fecha, Tema, Problema, Resultado), ordenada
%   por Fecha ascendente (a igual fecha conserva el orden del archivo).
%   Cualquier error escribe 'error:' en user_error y termina con halt(1).
leer_verificaciones(Archivo, Verificaciones) :-
    (   exists_file(Archivo) ->
        leer_tabla(Archivo, [fecha,tema,problema,resultado], fila_a_verif, Verifs0),
        maplist(verif_fecha, Verifs0, Pares),
        reverse(Pares, EnOrden),
        keysort(EnOrden, Ordenadas),
        maplist(snd, Ordenadas, Verificaciones)
    ;
        throw(error(dato_invalido(Archivo, archivo_no_encontrado), _))
    ).

verif_fecha(Verif, Fecha-Verif) :-
    Verif = verificacion(Fecha,_T,_P,_R).





% Convierte una fila de verificaciones CSV en verificacion/4.
fila_a_verif([F,T,P,R], verificacion(Fecha,Tema,Problema,Resultado)) :-
    atom_string(Fecha, F),
    validar_fecha(Fecha, _, _),
    (   T \== '' -> atom_string(Tema, T)
    ;   throw(error(dato_invalido(campo, tema_vacio_en_verif), _))
    ),
    (   P \== '' -> atom_string(Problema, P)
    ;   throw(error(dato_invalido(campo, problema_vacio_en_verif), _))
    ),
    validar_resultado_verif(R, Resultado, _, _).

validar_resultado_verif(Str, Resultado, Archivo, _LineaNum) :-
    atom_string(Atom, Str),
    (   Atom == acierto -> Resultado = acierto
    ;   Atom == fallo -> Resultado = fallo
    ;   throw(error(dato_invalido(Archivo, resultado_no_valido_en_verif(Str)), _))
    ).
