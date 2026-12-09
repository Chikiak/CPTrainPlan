% Selección de problemas para eventos especiales (F3-01: simulacro).
% Sin :- module/2: se carga con consult/1 en el contexto de usuario.

:- use_module(library(lists)).

% Dinámicos para permitir recarga desde --parametros en la misma sesión.
:- dynamic simulacro_cada_dias/1.
:- dynamic simulacro_problemas/1.
:- dynamic simulacro_banda_min/1.
:- dynamic simulacro_banda_max/1.

% problemas_simulacro(+Catalogo, +Intentos, +Resueltos, +Estados, +Pares, +Nivel, -Problemas)
%   Devuelve hasta K términos candidato(Id, Rating, Minutos, Temas, con_tema)
%   en orden determinista (cercanía a Nivel, desempate por Id alfabético).
%   OJO: MinR es Nivel - Bmin (RESTA, a diferencia de candidatos.pl).
problemas_simulacro(_Catalogo, _Intentos, _Resueltos, _Estados, _Pares, _Nivel, []) :-
    simulacro_problemas(K),
    K =< 0,
    !.
problemas_simulacro(Catalogo, Intentos, Resueltos, Estados, Pares, Nivel, Problemas) :-
    simulacro_problemas(K),
    simulacro_banda_min(Bmin),
    simulacro_banda_max(Bmax),
    MinR is Nivel - Bmin,
    MaxR is Nivel + Bmax,
    intentos_ids(Intentos, IntentosIds),
    problemas_lista(Catalogo, Lista),
    include(tiene_rating, Lista, ConRating),
    findall(candidato(Id, Rating, Minutos, Temas, con_tema),
        (   member(P, ConRating),
            problema_id(P, Id),
            problema_rating(P, Rating),
            Rating >= MinR,
            Rating =< MaxR,
            \+ memberchk(Id, IntentosIds),
            \+ memberchk(Id, Resueltos),
            temas_seguidos(P, Temas),
            Temas \== [],
            todos_trabajables(Temas, Pares, Estados),
            algun_tema_trabajado(Temas, Estados),
            limite_por_rating(Rating, Minutos)
        ),
        Todos),
    sort(Todos, SinDups),
    ordenar_simulacro(SinDups, Nivel, Ordenados),
    tomar_primeros(Ordenados, K, Problemas),
    !.

% Cierto de forma determinista si al menos un tema seguido está en
% estado en_progreso o dominado dentro de Estados.
algun_tema_trabajado([T|_Ts], Estados) :-
    memberchk(estado(T, Estado), Estados),
    (   Estado == en_progreso ; Estado == dominado ),
    !.
algun_tema_trabajado([_T|Ts], Estados) :-
    algun_tema_trabajado(Ts, Estados).

% Ordena por abs(Rating - Nivel) ascendente y desempata por Id alfabético.
ordenar_simulacro(Candidatos, Nivel, Ordenados) :-
    maplist(clave_simulacro(Nivel), Candidatos, ParesClave),
    keysort(ParesClave, ParesOrd),
    maplist(valor_simulacro, ParesOrd, Ordenados).

clave_simulacro(Nivel,
                candidato(Id, Rating, Minutos, Temas, Grupo),
                clave(Dist, Id)-candidato(Id, Rating, Minutos, Temas, Grupo)) :-
    Dist is abs(Rating - Nivel).

valor_simulacro(_Clave-C, C).

% Dinámicos para permitir recarga desde --parametros en la misma sesión.
:- dynamic verificacion_cada_dias/1.
:- dynamic verificacion_pct_x/1.

% ---------------------------------------------------------------------------
% F3-02: selección de verificación de dominio
% ---------------------------------------------------------------------------

% temas_a_verificar(+Intentos, +Catalogo, +Verificaciones, -Temas)
%   Devuelve los temas en estado dominado (según estado_tema_con_verificaciones/5)
%   ordenados por antigüedad de su última verificación (ascendente: el que lleve
%   más tiempo sin verificarse primero). Si no hay verificación previa del tema,
%   usa la fecha de su último intento en Intentos. Empate -> orden alfabético.
temas_a_verificar(Intentos, Catalogo, Verificaciones, Temas) :-
    temas_del_catalogo(Catalogo, TodosTemas),
    include(tema_es_dominado_verif(Intentos, Catalogo, Verificaciones),
            TodosTemas, Dominados),
    maplist(clave_antiguedad_verif(Intentos, Catalogo, Verificaciones),
            Dominados, Pares),
    keysort(Pares, Ordenados),
    maplist(valor_simulacro, Ordenados, Temas),
    !.

tema_es_dominado_verif(Intentos, Catalogo, Verificaciones, Tema) :-
    estado_tema_con_verificaciones(Tema, Intentos, Catalogo, Verificaciones, dominado).

clave_antiguedad_verif(Intentos, Catalogo, Verificaciones, Tema,
                       clave(FechaRef, Tema)-Tema) :-
    (   ultima_verificacion_de_tema(Tema, Verificaciones,
                                    verificacion(FechaRef, Tema, _P, _R)) ->
        true
    ;   include(intento_de_tema(Tema, Catalogo), Intentos, DeTema),
        DeTema \== [] ->
        last(DeTema, UltimoIntento),
        intento_fecha(UltimoIntento, FechaRef)
    ;   FechaRef = '0000-00-00'
    ).

% problema_verificacion(+Catalogo, +Intentos, +Resueltos, +Estados, +Pares, +Tema, +Nivel, -Problema)
%   Semidet: selecciona un problema candidato(Id, Rating, Minutos, Temas, con_tema)
%   para verificar Tema:
%   - Tema debe estar dominado en Estados (RF-7.1).
%   - No figura en Intentos ni en Resueltos (RF-7.2).
%   - Tiene Tema entre sus temas seguidos y todos sus temas seguidos son trabajables (RF-3.1).
%   - Minutos = floor(verificacion_pct_x * X / 100) (RF-7.3).
%   - Elige el más cercano a Nivel (desempate por Id alfabético).
%   - Falla limpiamente si Tema no es dominado o no hay problema elegible.
problema_verificacion(Catalogo, Intentos, Resueltos, Estados, Pares, Tema, Nivel, Problema) :-
    memberchk(estado(Tema, dominado), Estados),
    verificacion_pct_x(PctX),
    intentos_ids(Intentos, IntentosIds),
    problemas_lista(Catalogo, Lista),
    include(tiene_rating, Lista, ConRating),
    findall(candidato(Id, Rating, MinVerif, Temas, con_tema),
        (   member(P, ConRating),
            problema_id(P, Id),
            \+ memberchk(Id, IntentosIds),
            \+ memberchk(Id, Resueltos),
            temas_seguidos(P, Temas),
            memberchk(Tema, Temas),
            todos_trabajables(Temas, Pares, Estados),
            problema_rating(P, Rating),
            limite_por_rating(Rating, LimiteNormal),
            MinVerif is LimiteNormal * PctX // 100
        ),
        Todos),
    Todos \== [],
    sort(Todos, SinDups),
    ordenar_simulacro(SinDups, Nivel, [Problema|_]),
    !.
