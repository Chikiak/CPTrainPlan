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
    ;   format(user_error, 'error: no se encuentra el archivo de verificaciones: ~s~n', [Archivo]),
        halt(1)
    ).

leer_lineas_verif(In, Archivo, N, Acum, HeaderSeen, Salida) :-
    read_line_to_string(In, Linea),
    (   Linea == end_of_file ->
        (   HeaderSeen == false ->
            format(user_error, 'error: cabecera de verificaciones faltante en ~s~n', [Archivo]),
            halt(1)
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
            ;   format(user_error, 'error: cabecera de verificaciones invalida en ~s: ~s~n', [Archivo, Linea]),
                halt(1)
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
        (   TParte \== "" -> Tema = TParte
        ;   format(user_error, 'error: tema vacio en ~s: línea ~w~n', [Archivo, LineaNum]),
            halt(1)
        ),
        (   PParte \== "" -> atom_string(Problema, PParte)
        ;   format(user_error, 'error: problema vacio en ~s: línea ~w~n', [Archivo, LineaNum]),
            halt(1)
        ),
        validar_resultado_verif(RParte, Resultado, Archivo, LineaNum)
    ;   format(user_error, 'error: linea mal formada en ~s: línea ~w~n', [Archivo, LineaNum]),
        halt(1)
    ).

validar_resultado_verif(Str, Resultado, Archivo, LineaNum) :-
    atom_string(Atom, Str),
    (   Atom == acierto -> Resultado = acierto
    ;   Atom == fallo -> Resultado = fallo
    ;   format(user_error, 'error: resultado no acierto/fallo en ~s: línea ~w: ~s~n', [Archivo, LineaNum, Str]),
        halt(1)
    ).
