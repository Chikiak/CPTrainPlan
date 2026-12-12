:- encoding(utf8).
% Estado de tema y tema trabajable.
% Estados: sin_datos, debil, en_progreso, dominado.
% Un tema es trabajable si todos sus ancestros (prerrequisitos directos e
% indirectos) están cubiertos (dominado o en_progreso); un tema sin ancestros
% siempre es trabajable.

:- use_module(library(lists)).

% Carga los parámetros de estado desde el archivo de parámetros (consultado).
ventana_estado_param(N) :- ventana_estado(N).
debil_min_param(N) :- debil_min_intentos(N).
debil_pct_param(P) :- debil_pct_fallos(P).
dominado_min_param(N) :- dominado_min_intentos(N).
dominado_max_param(N) :- dominado_max_fallos(N).

% Estado de un tema a partir de sus veredictos ordenados (más antiguo primero).
estado_tema(Veredictos, Estado) :-
    length(Veredictos, Total),
    (   Total = 0 -> Estado = sin_datos
    ;   es_debil(Veredictos) -> Estado = debil
    ;   es_dominado(Veredictos) -> Estado = dominado
    ;   Estado = en_progreso
    ).

% Últimos N intentos del tema (ventana), o todos si hay menos.
ventana_estado_lista(Veredictos, Ventana) :-
    ventana_estado_param(N),
    length(Veredictos, L),
    (   L =< N -> Ventana = Veredictos
    ;   length(Ventana, N),
        append(_, Ventana, Veredictos),
        !
    ).

es_debil(Veredictos) :-
    debil_min_param(Min),
    length(Veredictos, Total),
    Total >= Min,
    ventana_estado_lista(Veredictos, Ventana),
    fallos_en(Ventana, NF),
    length(Ventana, NV),
    debil_pct_param(P),
    NF * 100 >= P * NV.
es_debil(Veredictos) :-
    debil_min_param(Min),
    length(Veredictos, Total),
    Total >= Min,
    dos_ultimos_fallos(Veredictos).

fallos_en([], 0).
fallos_en([fallo|T], N) :- !, fallos_en(T, N1), N is N1 + 1.
fallos_en([_|T], N) :- fallos_en(T, N).

dos_ultimos_fallos(Veredictos) :-
    append(_, [fallo, fallo], Veredictos).

es_dominado(Veredictos) :-
    dominado_min_param(Min),
    length(Veredictos, Total),
    Total >= Min,
    ventana_estado_lista(Veredictos, Ventana),
    fallos_en(Ventana, NF),
    dominado_max_param(Max),
    NF =< Max,
    ultimo_veredicto(Veredictos, acierto).

ultimo_veredicto([V], V).
ultimo_veredicto([_|T], V) :- ultimo_veredicto(T, V).

% Tema cubierto: dominado o en_progreso.
tema_cubierto(dominado).
tema_cubierto(en_progreso).

% Ancestros de un tema (delegado a prerrequisitos.pl).
tema_ancestros(Tema, Pares, Ancestros) :- ancestros(Tema, Pares, Ancestros).

% Un tema es trabajable si todos sus ancestros están cubiertos.
tema_trabajable(Tema, Pares, Estados) :-
    tema_ancestros(Tema, Pares, Ancestros),
    (   Ancestros = [] -> true
    ;   maplist(ancestro_cubierto(Estados), Ancestros)
    ).

ancestro_cubierto(Estados, Ancestro) :-
    member(estado(Ancestro, E), Estados),
    tema_cubierto(E).

% Lista de temas del catálogo (tags menos ignorados), ordenados alfabéticamente,
% sin duplicados.
temas_del_catalogo(Catalogo, Temas) :-
    problemas_lista(Catalogo, Lista),
    maplist(problema_tags, Lista, TagListas),
    append(TagListas, Todos),
    temas_ignorados_lista(Ignorados),
    include(tema_no_ignorado(Ignorados), Todos, Filtrados),
    sort(Filtrados, Temas).

tema_no_ignorado(Ignorados, Tema) :-
    \+ member(Tema, Ignorados).

temas_ignorados_lista(Ignorados) :-
    findall(T, temas_ignorados(T), Ignorados).

% El problema (por identificador) tiene el tema entre sus tags seguidos.
problema_tiene_tema(Catalogo, ProblemaId, Tema) :-
    find_problema(Catalogo, ProblemaId, P),
    problema_tags(P, Tags),
    temas_ignorados_lista(Ignorados),
    \+ member(Tema, Ignorados),
    member(Tema, Tags).

% Veredictos (ordenados por fecha y línea) de los intentos de un tema.
veredictos_por_tema(Tema, Intentos, Catalogo, Veredictos) :-
    include(intento_de_tema(Tema, Catalogo), Intentos, Filtrados),
    maplist(veredicto_de_intento(Catalogo), Filtrados, Veredictos).

intento_de_tema(Tema, Catalogo, Intento) :-
    intento_problema(Intento, ProblemaId),
    problema_tiene_tema(Catalogo, ProblemaId, Tema).

% Veredictos de un intento (delega en fallo.pl).
% Argumentos (Catalogo, Intento, Veredicto) para usarse directamente con maplist/3.
veredicto_de_intento(Catalogo, Intento, Veredicto) :-
    veredicto_intento(Intento, Catalogo, Veredicto, _Motivos).

% ---------------------------------------------------------------------------
% Estados de tema por día, con los problemas asignados del plan (F1-04).
% Progreso monótono: un problema asignado cuenta como acierto de sus temas
% desde el día siguiente. Los estados solo avanzan, nunca retroceden.
% ---------------------------------------------------------------------------

% estados_con_asignados(+EstadosIniciales, +Asignados, -EstadosDia)
%   EstadosDia = lista de dia_estados(D, EstadosD) para D = 1..MaxD,
%   donde MaxD es el último día que tiene asignados (o 1 si no los hay).
%   EstadosD = EstadosIniciales más el efecto de un acierto sobre los temas
%   de cada problema asignado en días 1..D-1. Día 1 = EstadosIniciales.
estados_con_asignados(EstadosIniciales, Asignados, EstadosDia) :-
    (   Asignados = [] ->
        EstadosDia = [dia_estados(1, EstadosIniciales)]
    ;
        max_dia_asignado(Asignados, MaxD),
        % Un día extra tras el último asignado: el desbloqueo ocurre el día
        % siguiente a la asignación que cubre el prerrequisito, y tras eso los
        % estados ya no cambian (progreso monótono).
        Limite is MaxD + 2,
        estados_para_dias(1, Limite, Asignados, EstadosIniciales, EstadosDia)
    ).

estados_para_dias(D, Limite, _Asignados, _Estados, []) :- D >= Limite, !.
estados_para_dias(D, Limite, Asignados, EstadosPrevios,
                  [dia_estados(D, EstadosDia)|Resto]) :-
    estados_dia(EstadosPrevios, Asignados, D, EstadosDia),
    D1 is D + 1,
    estados_para_dias(D1, Limite, Asignados, EstadosDia, Resto).

% Estados del día D: Estados base más aciertos de asignados en días estrictamente menores.
estados_dia(EstadosBase, Asignados, D, EstadosDia) :-
    findall(estado(Tema, EstadoNuevo),
            (   member(estado(Tema, EstadoBase), EstadosBase),
                efecto_acierto_para_dia(Tema, Asignados, D, EstadoBase, EstadoNuevo)
            ),
            EstadosDia).

% Si el tema recibe al menos un acierto en días < D, aplica la transición;
% si no, se mantiene su estado base (progreso monótono).
efecto_acierto_para_dia(Tema, Asignados, D, EstadoBase, EstadoNuevo) :-
    (   existe_acierto_en(Tema, Asignados, D) ->
        efecto_acierto(EstadoBase, EstadoNuevo)
    ;   EstadoNuevo = EstadoBase
    ).

existe_acierto_en(Tema, Asignados, D) :-
    member(dia(Dia, _F, _Disp, _Carga, Items), Asignados),
    Dia < D,
    member(candidato(_Id, _R, _M, Temas, _G), Items),
    member(Tema, Temas).

% Transición de estado ante un acierto del tema.
% Un acierto lleva sin_datos y debil a en_progreso (cubierto);
% en_progreso y dominado se mantienen cubiertos.
efecto_acierto(dominado, dominado).
efecto_acierto(en_progreso, en_progreso).
efecto_acierto(sin_datos, en_progreso).
efecto_acierto(debil, en_progreso).

max_dia_asignado([], 1).
max_dia_asignado(Asignados, Max) :-
    max_dia_idx(Asignados, 1, Max).

max_dia_idx([], Max, Max).
max_dia_idx([dia(D, _F, _Disp, _Carga, _Items)|Rest], Max0, Max) :-
    (   D > Max0 -> Max1 = D
    ;   Max1 = Max0
    ),
    max_dia_idx(Rest, Max1, Max).

% min_dia(+Candidato, +Pares, +EstadosDia, -Dia)
%   Dia = 1 si todos los temas del candidato son trabajables con los estados
%   iniciales; si no, el primer día D >= 2 tal que todos sus temas sean
%   trabajables con los estados de ese día (o falla si nunca lo son).
min_dia(Candidato, Pares, EstadosDia, Dia) :-
    Candidato = candidato(_Id, _R, _M, Temas, _G),
    estados_de_dia(EstadosDia, 1, Estados1),
    (   todos_trabajables_en(Temas, Pares, Estados1, 1) -> Dia = 1
    ;   ultimo_dia_estados(EstadosDia, MaxD),
        min_dia_desde(2, MaxD, Temas, Pares, EstadosDia, Dia)
    ).

min_dia_desde(D, MaxD, Temas, Pares, EstadosDia, D) :-
    D =< MaxD,
    estados_de_dia(EstadosDia, D, EstadosD),
    todos_trabajables_en(Temas, Pares, EstadosD, D),
    !.
min_dia_desde(D0, MaxD, Temas, Pares, EstadosDia, Dia) :-
    D0 < MaxD,
    D1 is D0 + 1,
    min_dia_desde(D1, MaxD, Temas, Pares, EstadosDia, Dia).

% Todos los temas trabajables en el día D (usando estados acumulados hasta ese día).
todos_trabajables_en([], _Pares, _EstadosD, _D).
todos_trabajables_en([Tema|Temas], Pares, EstadosD, D) :-
    tema_trabajable(Tema, Pares, EstadosD),
    todos_trabajables_en(Temas, Pares, EstadosD, D).

% Estados del día D: la entrada exacta si existe, si no los de la última
% etiqueta anterior a D (progreso monótono: entre esa etiqueta y D no hay
% ningún día con problemas asignados, así que sus estados son los del día D).
% Determinista: una única solución (sin backtracking que arrastre días futuros).
estados_de_dia(EstadosDia, D, EstadosD) :-
    (   member(dia_estados(D, EstadosD), EstadosDia) -> true
    ;   estados_dia_anterior(EstadosDia, D, EstadosD)
    ).

% Entrada con la mayor etiqueta < D. La lista se construye en orden ascendente
% de días (anadir_dia_siguiente/4 añade al final y las etiquetas no se repiten),
% así que basta con quedarse con la última del prefijo de etiquetas menores.
% Falla si no hay ninguna entrada anterior (no ocurre: el día 1 siempre está).
estados_dia_anterior([dia_estados(D0, E0)|Resto], D, Estados) :-
    D0 < D,
    (   estados_dia_anterior(Resto, D, E1) -> Estados = E1
    ;   Estados = E0
    ).

% Último día con estados de la lista: el de la ÚLTIMA entrada (la lista va en
% orden ascendente de días). Determinista: una única solución. Antes casaba con
% la cabeza, así que su primera solución era siempre el día 1.
ultimo_dia_estados([dia_estados(D, _)], D) :- !.
ultimo_dia_estados([_|Resto], D) :- ultimo_dia_estados(Resto, D).

% ---------------------------------------------------------------------------
% Progreso incremental de estados por día (F1-04).
% Un problema asignado por el plan es, a efectos de progreso, un acierto
% nuevo de su problema: sus temas pasan al siguiente estado cubierto.
% ---------------------------------------------------------------------------

% reemplazar_o_anadir_dia_estados(+EstadosDia, +D1, +EstadosD1, -EstadosDiaNuevo)
%   Si dia_estados(D1, _) ya está en EstadosDia lo reemplaza en su misma
%   posición (orden ascendente conservado, sin duplicar etiquetas); si no
%   existe, lo añade al final con append/3.
reemplazar_o_anadir_dia_estados([], D1, EstadosD1, [dia_estados(D1, EstadosD1)]).
reemplazar_o_anadir_dia_estados([dia_estados(D1, _)|Resto], D1, EstadosD1,
                                [dia_estados(D1, EstadosD1)|Resto]) :- !.
reemplazar_o_anadir_dia_estados([dia_estados(D, EstadosD)|Resto], D1, EstadosD1,
                                [dia_estados(D, EstadosD)|NuevoResto]) :-
    D \= D1,
    reemplazar_o_anadir_dia_estados(Resto, D1, EstadosD1, NuevoResto).

% anadir_dia_siguiente(+EstadosDia, +D, +Items, -EstadosDiaNuevo)
%   Añade (o reemplaza, si ya existía) dia_estados(D+1, EstadosD1) donde
%   EstadosD1 = estados del día D más el efecto de un acierto sobre los
%   temas de Items. Nunca duplica etiquetas de día.
anadir_dia_siguiente(EstadosDia, D, Items, EstadosDiaNuevo) :-
    D1 is D + 1,
    estados_de_dia(EstadosDia, D, EstadosD),
    aplicar_aciertos_items(Items, EstadosD, EstadosD1),
    reemplazar_o_anadir_dia_estados(EstadosDia, D1, EstadosD1, EstadosDiaNuevo).

% Aplica el efecto de un acierto sobre los temas de cada candidato de Items.
aplicar_aciertos_items([], Estados, Estados).
aplicar_aciertos_items([candidato(_I, _R, _M, Temas, _G)|Rest], Estados0, Estados2) :-
    aplicar_aciertos_temas(Temas, Estados0, Estados1),
    aplicar_aciertos_items(Rest, Estados1, Estados2).

aplicar_aciertos_temas([], Estados, Estados).
aplicar_aciertos_temas([T|Ts], Estados0, Estados2) :-
    (   member(estado(T, E0), Estados0),
        efecto_acierto(E0, E1),
        E1 \= E0 ->
        select(estado(T, E0), Estados0, EstadosTmp),
        append(EstadosTmp, [estado(T, E1)], Estados1)
    ;   \+ memberchk(estado(T, _), Estados0) ->
        % Tema con estado ausente en Estados0 (caso sintetico parcial): un
        % acierto lo hace progresar limpiamente a en_progreso, equivalente a
        % sin_datos + acierto. Si el tema ya figura se conserva su estado
        % (progreso monotono).
        append(Estados0, [estado(T, en_progreso)], Estados1)
    ;   Estados1 = Estados0
    ),
    aplicar_aciertos_temas(Ts, Estados1, Estados2).

% ---------------------------------------------------------------------------
% F3-02: estado de tema teniendo en cuenta verificaciones de dominio (RF-7.4/7.5)
% ---------------------------------------------------------------------------

:- dynamic verificacion_racha/1.

% estado_tema_con_verificaciones(+Tema, +Intentos, +Catalogo, +Verificaciones, -Estado)
%   Si Verificaciones está vacía o no tiene fallos para Tema cuya última
%   verificación sea fallo, coincide exactamente con estado_tema/2.
%   Si la última verificación de Tema tiene Resultado = fallo en fecha Fv,
%   el estado queda forzado a debil hasta acumular verificacion_racha(R)
%   aciertos seguidos en Intentos de Tema con fecha estrictamente > Fv.
estado_tema_con_verificaciones(Tema, Intentos, Catalogo, Verificaciones, Estado) :-
    (   ultima_verificacion_de_tema(Tema, Verificaciones, verificacion(Fv, Tema, _Prob, fallo)) ->
        veredictos_tema_posteriores(Tema, Intentos, Catalogo, Fv, PostVeredictos),
        verificacion_racha(Req),
        (   tiene_racha_seguida(PostVeredictos, Req) ->
            veredictos_por_tema(Tema, Intentos, Catalogo, Veredictos),
            estado_tema(Veredictos, Estado)
        ;   Estado = debil
        )
    ;   veredictos_por_tema(Tema, Intentos, Catalogo, Veredictos),
        estado_tema(Veredictos, Estado)
    ),
    !.

% Última verificación registrada para Tema (Verificaciones va ordenada ascendente).
ultima_verificacion_de_tema(Tema, Verificaciones, Ultima) :-
    include(es_verif_de_tema(Tema), Verificaciones, DeTema),
    DeTema \== [],
    last(DeTema, Ultima).

es_verif_de_tema(Tema, verificacion(_F, Tema, _P, _R)).

% Veredictos (en orden de Intentos) del Tema con fecha estrictamente posterior a Fv.
veredictos_tema_posteriores(Tema, Intentos, Catalogo, Fv, Veredictos) :-
    include(intento_tema_posterior(Tema, Catalogo, Fv), Intentos, Filtrados),
    maplist(veredicto_de_intento(Catalogo), Filtrados, Veredictos).

intento_tema_posterior(Tema, Catalogo, Fv, Intento) :-
    intento_fecha(Intento, Fecha),
    Fecha @> Fv,
    intento_de_tema(Tema, Catalogo, Intento).

% Cierto de forma determinista si Veredictos contiene al menos Req aciertos seguidos.
tiene_racha_seguida(_Veredictos, Req) :- Req =< 0, !.
tiene_racha_seguida(Veredictos, Req) :-
    tiene_racha_seguida_acc(Veredictos, 0, Req).

tiene_racha_seguida_acc([], Acc, Req) :- !, Acc >= Req.
tiene_racha_seguida_acc([acierto|Rest], Acc, Req) :- !,
    Acc1 is Acc + 1,
    (   Acc1 >= Req -> true
    ;   tiene_racha_seguida_acc(Rest, Acc1, Req)
    ).
tiene_racha_seguida_acc([_|Rest], _Acc, Req) :-
    tiene_racha_seguida_acc(Rest, 0, Req).
