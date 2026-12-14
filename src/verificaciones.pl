:- encoding(utf8).
% Lectura del archivo opcional de resultados de verificaciones (F3-02).
% Formato CSV con cabecera obligatoria: fecha,tema,problema,resultado
% Comentarios con '#' y líneas en blanco ignorados. Sin :- module/2.

:- use_module(library(lists)).

cabecera_verificaciones(["fecha", "tema", "problema", "resultado"]).

% leer_verificaciones(+Archivo, -Verificaciones)
%   Devuelve lista de verificacion(Fecha, Tema, Problema, Resultado), ordenada
%   por Fecha ascendente (a igual fecha conserva el orden del archivo).
%   Cualquier error escribe 'error:' en user_error y termina con halt(1).
leer_verificaciones(Archivo, Verificaciones) :-
    (   exists_file(Archivo) ->
        setup_call_cleanup(
            open(Archivo, read, In, [encoding(utf8)]),
            (   leer_lineas_verif(In, Archivo, 0, [], false, Lineas),
                reverse(Lineas, EnOrden),
                keysort(EnOrden, Ordenadas),
                maplist(snd, Ordenadas, Verificaciones)
            ),
            close(In))
    ;   throw(error(dato_invalido(Archivo, archivo_no_encontrado), _))
    ).

leer_lineas_verif(In, Archivo, N, Acum, HeaderSeen, Salida) :-
    read_line_to_string(In, Linea),
    (   Linea == end_of_file ->
        (   HeaderSeen == false ->
            throw(error(dato_invalido(Archivo, cabecera_verificaciones_faltante), _))
        ;   Salida = Acum
        )
    ;   N1 is N + 1,
        (   linea_blanca(Linea) ->
            leer_lineas_verif(In, Archivo, N1, Acum, HeaderSeen, Salida)
        ;   es_comentario(Linea) ->
            leer_lineas_verif(In, Archivo, N1, Acum, HeaderSeen, Salida)
        ;   HeaderSeen == false ->
            (   es_cabecera_verif(Linea) ->
                leer_lineas_verif(In, Archivo, N1, Acum, true, Salida)
            ;
                throw(error(dato_invalido(Archivo, cabecera_verificaciones_invalida(Linea)), _))
            )
        ;   leer_verif_linea(Linea, Archivo, N1, Verif),
            Verif = verificacion(Fecha, _T, _P, _R),
            leer_lineas_verif(In, Archivo, N1, [Fecha-Verif|Acum], true, Salida)
        )
    ).

es_cabecera_verif(Linea) :-
    split_string(Linea, ",", "", Partes),
    cabecera_verificaciones(Partes).

leer_verif_linea(Linea, Archivo, LineaNum, verificacion(Fecha, Tema, Problema, Resultado)) :-
    split_string(Linea, ",", "", Partes),
    (   length(Partes, 4) ->
        [FParte, TParte, PParte, RParte] = Partes,
        atom_string(Fecha, FParte),
        validar_fecha(Fecha, Archivo, LineaNum),
        (   TParte \== "" -> atom_string(Tema, TParte)
        ;   throw(error(dato_invalido(Archivo, tema_vacio_en_verif(LineaNum)), _))
        ),
        (   PParte \== "" -> atom_string(Problema, PParte)
        ;   throw(error(dato_invalido(Archivo, problema_vacio_en_verif(LineaNum)), _))
        ),
        validar_resultado_verif(RParte, Resultado, Archivo, LineaNum)
    ;   throw(error(dato_invalido(Archivo, linea_verif_mal_formada(LineaNum)), _))
    ).

validar_resultado_verif(Str, Resultado, Archivo, _LineaNum) :-
    atom_string(Atom, Str),
    (   Atom == acierto -> Resultado = acierto
    ;   Atom == fallo -> Resultado = fallo
    ;   throw(error(dato_invalido(Archivo, resultado_no_valido_en_verif(Str)), _))
    ).
