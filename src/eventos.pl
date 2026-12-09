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
