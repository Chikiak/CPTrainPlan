% Pruebas unitarias del issue F0-04 (seleccionar candidatos acotados).
% Los estados se derivan del historial y los prerrequisitos, sin mocks.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- use_module(library(time)).
:- begin_tests(candidatos).

% ---- Auxiliares de carga y seleccion ----
setup_candidatos(Par, Nivel, Candidatos) :-
    setup_candidatos_desde(Par, 'tests/fixtures/historial_candidatos.csv', none, Nivel, Candidatos).

setup_candidatos_con_resueltos(Par, Nivel, ResueltosFile, Candidatos) :-
    setup_candidatos_desde(Par, 'tests/fixtures/historial_candidatos.csv', ResueltosFile, Nivel, Candidatos).

setup_candidatos_desde(Par, HistorialFile, ResueltosFile, Nivel, Candidatos) :-
    cargar_parametros('config/parametros.pl', Par),
    leer_historial(HistorialFile, Intentos),
    cargar_catalogo('tests/fixtures/catalogo_candidatos.json', Cat),
    problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
    leer_prerrequisitos('tests/fixtures/prerrequisitos_mini.csv', Pares),
    (   ResueltosFile = none -> Resueltos = []
    ;   leer_resueltos(ResueltosFile, Resueltos)
    ),
    temas_del_catalogo(Par, Cat, TodosTemas),
    maplist(estado_de_tema(Par, Intentos, Idx), TodosTemas, Estados),
    problemas_candidatos(Par, Cat, Intentos, Resueltos, Pares, Estados, Nivel, Candidatos).

estado_de_tema(Par, Intentos, Idx, Tema, estado(Tema, Estado)) :-
    veredictos_por_tema(Par, Tema, Intentos, Idx, Veredictos),
    estado_tema(Par, Veredictos, Estado).

id_de(candidato(Id, _R, _M, _T, _G), Id).
rating_de(candidato(_I, R, _M, _T, _G), R).

ids_de_tema(Candidatos, Tema, Ids) :-
    findall(Id,
            (member(candidato(Id, _R, _M, Temas, _G), Candidatos), member(Tema, Temas)),
            Ids).

% Crea un temporal bajo /tmp y lo borra tanto si Goal pasa como si falla.
con_archivo_temporal(Texto, Goal) :-
    setup_call_cleanup(
        (   tmp_file_stream(utf8, File, Out),
            format(Out, '~s', [Texto]),
            close(Out)
        ),
        call(Goal, File),
        delete_file(File)).

historial_ampliado(LineasExtra, Texto) :-
    leer_archivo_candidatos('tests/fixtures/historial_candidatos.csv', Base),
    format(string(Texto), '~s~s', [Base, LineasExtra]).

leer_archivo_candidatos(File, Texto) :-
    setup_call_cleanup(
        open(File, read, In),
        read_string(In, _, Texto),
        close(In)).

% Ejecuta la CLI y limpia siempre los temporales de stdout y stderr.
ejecutar_cli_candidatos(Cmd, Codigo, Salida, Error) :-
    setup_call_cleanup(
        (   tmp_file_stream(utf8, SalidaF, OS), close(OS),
            tmp_file_stream(utf8, ErrorF, OE), close(OE)
        ),
        (   atom_concat(Cmd, ' > ', T1),
            atom_concat(T1, SalidaF, T2),
            atom_concat(T2, ' 2> ', T3),
            atom_concat(T3, ErrorF, Completo),
            shell(Completo, Codigo),
            leer_archivo_candidatos(SalidaF, Salida),
            leer_archivo_candidatos(ErrorF, Error)
        ),
        (   delete_file(SalidaF),
            delete_file(ErrorF)
        )).

% ---- AC1: excluye intentos y resueltos previos ----
test(excluye_intentados_y_resueltos) :-
    % 1001A si entra con las entradas base; asi las exclusiones no son falsos
    % positivos causados por el tope por tema.
    setup_candidatos(_Par, 1200, Base),
    assertion(member(candidato('1001A', _, _, _, _), Base)),
    historial_ampliado('1001A,2026-11-21,15,no,si\n', HistorialExtra),
    con_archivo_temporal(HistorialExtra, excluir_al_agregar_historial),
    con_archivo_temporal('1001A\n', excluir_al_agregar_resuelto),
    % El intento ya presente en el fixture tambien queda excluido.
    assertion(\+ member(candidato('1008A', _, _, _, _), Base)).

excluir_al_agregar_historial(HistorialFile) :-
    setup_candidatos_desde(_Par, HistorialFile, none, 1200, Candidatos),
    assertion(\+ member(candidato('1001A', _, _, _, _), Candidatos)).

excluir_al_agregar_resuelto(ResueltosFile) :-
    setup_candidatos_con_resueltos(_Par, 1200, ResueltosFile, Candidatos),
    assertion(\+ member(candidato('1001A', _, _, _, _), Candidatos)).

% ---- AC2: respeta la banda de nivel (nivel 1200 -> [1300, 1400]) ----
test(respeta_banda_de_nivel) :-
    setup_candidatos(_Par, 1200, Cand),
    maplist(rating_de, Cand, Ratings),
    assertion(member(1300, Ratings)),
    assertion(member(1400, Ratings)),
    assertion(\+ member(1200, Ratings)),
    assertion(\+ member(1500, Ratings)),
    assertion(\+ member(800, Ratings)),
    maplist(entre_1300_y_1400, Ratings).

entre_1300_y_1400(R) :- R >= 1300, R =< 1400.

% ---- AC3: ancestros sin cubrir entran al pool pero no se asignan (M1) ----
% M1: problemas_candidatos/8 ya no pre-filtra con todos_trabajables/3 sobre los
% estados del dia 1. Un tema cuyas prerrequisitos nunca se cubren (1009A ->
% a -> require_b -> require_c, nada cubierto) entra al pool (grupo con_tema) y
% el gating real lo hace cabe_en_dia/min_dia en asignar_por_preferencia: su
% min_dia falla (nunca trabajable) y se descarta limpiamente sin crash
% (RF-3.1). Cuando los ancestros se cubren, pasa a trabajable desde el dia 1.
test(excluye_problemas_con_tema_bloqueado) :-
    setup_candidatos(_Par, 1200, Cand),
    % M1: 1009A entra al pool (ya no se pre-filtra por trabajabilidad inicial).
    assertion(member(candidato('1009A', 1300, _, [a], con_tema), Cand)),
    % Un acierto en require_b y require_c los deja en_progreso. El problema
    % dependiente 1009A debe pasar entonces el filtro, sin estados mockeados.
    historial_ampliado(
        '1090A,2026-11-21,15,no,si\n1090B,2026-11-21,15,no,si\n',
        HistorialCubierto),
    con_archivo_temporal(HistorialCubierto, admitir_con_ancestros_cubiertos).

admitir_con_ancestros_cubiertos(HistorialFile) :-
    setup_candidatos_desde(_Par, HistorialFile, none, 1200, Candidatos),
    assertion(memberchk(candidato('1009A', 1300, _, [a], con_tema), Candidatos)).

% ---- AC4: problema cuyos tags son todos ignorados es candidato (sin_tema) ----
test(problema_sin_tema_seguido_es_candidato) :-
    setup_candidatos(_Par, 1200, Cand),
    assertion(member(candidato('1005A', 1300, _, [], sin_tema), Cand)),
    assertion(member(candidato('1005B', 1350, _, [], sin_tema), Cand)).

% ---- AC5: tope por tema, cercania y desempate alfabetico exacto ----
test(tope_por_tema_y_orden) :-
    setup_candidatos(_Par, 1200, Cand),
    ids_de_tema(Cand, graphs, GraphIds),
    assertion(GraphIds == ['1004B', '1004A', '1010B', '1010H', '1011D']),
    ids_de_tema(Cand, math, MathIds),
    assertion(length(MathIds, 5)).

% Si cinco multi-tag se descartan por el cupo de "a", el recorrido debe
% continuar y recuperar el siguiente candidato de "b", que antes era sexto.
test(multietiqueta_no_deja_otro_tema_sin_cupo) :-
    cargar_parametros('config/parametros.pl', Par),
    Candidatos = [
        candidato('A1', 1350, 45, ["a"], con_tema),
        candidato('A2', 1340, 30, ["a"], con_tema),
        candidato('A3', 1360, 30, ["a"], con_tema),
        candidato('A4', 1330, 30, ["a"], con_tema),
        candidato('A5', 1370, 30, ["a"], con_tema),
        candidato('X1', 1300, 30, ["a", "b"], con_tema),
        candidato('X2', 1300, 30, ["a", "b"], con_tema),
        candidato('X3', 1300, 30, ["a", "b"], con_tema),
        candidato('X4', 1300, 30, ["a", "b"], con_tema),
        candidato('X5', 1300, 30, ["a", "b"], con_tema),
        candidato('Z1', 1300, 30, ["b"], con_tema)
    ],
    _Cat = catalogo{result:resultado{problems:[problema{tags:["a", "b"]}]}},
    ordenar_por_cercania(Par, Candidatos, 1200, Ordenados),
    seleccionar_por_tema_y_total(Par, Ordenados, [], [], 1200, Seleccionados),
    assertion(\+ member(candidato('X1', _, _, _, _), Seleccionados)),
    assertion(member(candidato('Z1', _, _, _, _), Seleccionados)),
    ids_de_tema(Seleccionados, "a", IdsA),
    ids_de_tema(Seleccionados, "b", IdsB),
    assertion(length(IdsA, 5)),
    assertion(IdsB == ['Z1']).

% ---- AC6: el tope total conserva los 200 primeros por cercania ----
test(tope_total_con_catalogo_sintetico) :-
    cargar_parametros('config/parametros.pl', Par),
    once((
        candidatos_para_tope_total(0, Candidatos),
        assertion(length(Candidatos, 205)),
        maplist(candidato_a_problema, Candidatos, Problemas),
        _Cat = catalogo{result:resultado{problems:Problemas}},
        ordenar_por_cercania(Par, Candidatos, 1200, Ordenados),
        length(Esperados, 200),
        append(Esperados, _, Ordenados),
        seleccionar_por_tema_y_total(Par, Ordenados, [], [], 1200, Seleccionados),
        assertion(Seleccionados == Esperados)
    )).

candidatos_para_tope_total(41, []).
candidatos_para_tope_total(T, Candidatos) :-
    T < 41,
    format(string(Tema), 't~d', [T]),
    findall(Candidato,
            (   between(1, 5, J),
                format(atom(Id), 'c~d_~d', [T, J]),
                Rating is 1300 + ((T * 5 + J) mod 101),
                Candidato = candidato(Id, Rating, 30, [Tema], con_tema)
            ),
            Cinco),
    T1 is T + 1,
    candidatos_para_tope_total(T1, Resto),
    append(Cinco, Resto, Candidatos).

candidato_a_problema(candidato(_I, _R, _M, Temas, _G), problema{tags:Temas}).

% ---- AC7: escala con catalogo sintetico de 3000 problemas ----
test(escala_catalogo_sintetico) :-
    cargar_parametros('config/parametros.pl', Par),
    setup_call_cleanup(
        (   tmp_file_stream(utf8, Generado, Out),
            close(Out)
        ),
        (   generar_catalogo_3000(Generado),
            leer_historial('tests/fixtures/historial_candidatos.csv', Intentos),
            cargar_catalogo(Generado, Cat),
            problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
            leer_prerrequisitos('tests/fixtures/prerrequisitos_mini.csv', Pares),
            temas_del_catalogo(Par, Cat, TodosTemas),
            maplist(estado_de_tema(Par, Intentos, Idx), TodosTemas, Estados),
            get_time(T0),
            problemas_candidatos(Par, Cat, Intentos, [], Pares, Estados, 1200, Cand),
            get_time(T1),
            Ms is (T1 - T0) * 1000,
            length(Cand, Total),
            assertion(Ms < 5000),
            assertion(Total =< 200)
        ),
        delete_file(Generado)).

% Genera 3000 problemas deterministas, ratings 800-3000 y combinaciones de
% dos tags tomados de una lista de 30, con la misma forma del catalogo real.
generar_catalogo_3000(Path) :-
    setup_call_cleanup(
        open(Path, write, Out),
        (   format(Out, '{"status":"OK","result":{"problems":[', []),
            generar_problemas(1, 3000, Out),
            format(Out, ']}}', [])
        ),
        close(Out)).

generar_problemas(N, Max, _Out) :-
    N > Max,
    !.
generar_problemas(N, Max, Out) :-
    Rating is 800 + (N mod 2201),
    TagIdx1 is (N mod 30) + 1,
    TagIdx2 is ((N * 7) mod 30) + 1,
    (   N = Max -> Separador = ''
    ;   Separador = ','
    ),
    format(Out,
           '{"contestId":3000,"index":"~w","name":"P~w","rating":~w,"tags":["tag~w","tag~w"]}~s',
           [N, N, Rating, TagIdx1, TagIdx2, Separador]),
    N1 is N + 1,
    generar_problemas(N1, Max, Out).

% ---- AC8: seleccion determinista ----
test(seleccion_determinista) :-
    setup_candidatos(Par, 1200, Cand1),
    setup_candidatos(Par, 1200, Cand2),
    assertion(Cand1 == Cand2).

% ---- AC9: CLI imprime todos los campos y errores de --nivel ----
test(comando_candidatos_imprime_campos) :-
    comando_candidatos_fixture(Cmd),
    ejecutar_cli_candidatos(Cmd, Codigo, Salida, Error),
    assertion(Codigo = 0),
    assertion(Error == ""),
    assertion(sub_string(Salida, _, _, _, 'candidato: 1004B | rating: 1350 | limite: 30 | temas: graphs')),
    assertion(sub_string(Salida, _, _, _, 'temas: (sin_tema)')),
    assertion(sub_string(Salida, _, _, _, 'milisegundos: ')),
    total_de_salida(Salida, Total),
    split_string(Salida, "\n", "", Lineas),
    include(es_linea_candidato, Lineas, LineasCandidatos),
    assertion(length(LineasCandidatos, Total)).

comando_candidatos_fixture(Cmd) :-
    Cmd = 'swipl src/main.pl candidatos --catalogo tests/fixtures/catalogo_candidatos.json --prerrequisitos tests/fixtures/prerrequisitos_mini.csv --historial tests/fixtures/historial_candidatos.csv --nivel 1200'.

test(error_nivel_faltante) :-
    ejecutar_cli_candidatos('swipl src/main.pl candidatos --catalogo tests/fixtures/catalogo_candidatos.json --prerrequisitos tests/fixtures/prerrequisitos_mini.csv --historial tests/fixtures/historial_candidatos.csv', Codigo, _Salida, Error),
    assertion(Codigo = 1),
    assertion(sub_string(Error, _, _, _, 'error:')),
    assertion(sub_string(Error, _, _, _, 'falta_nivel')).

test(error_nivel_invalido) :-
    ejecutar_cli_candidatos('swipl src/main.pl candidatos --catalogo tests/fixtures/catalogo_candidatos.json --prerrequisitos tests/fixtures/prerrequisitos_mini.csv --historial tests/fixtures/historial_candidatos.csv --nivel invalido', Codigo, _Salida, Error),
    assertion(Codigo = 1),
    assertion(sub_string(Error, _, _, _, 'error:')),
    assertion(sub_string(Error, _, _, _, 'nivel_no_entero_o_negativo')).

es_linea_candidato(Linea) :-
    sub_string(Linea, 0, _, _, 'candidato: ').

total_de_salida(Salida, Total) :-
    split_string(Salida, "\n", "", Lineas),
    member(Linea, Lineas),
    sub_string(Linea, 0, _, _, 'total: '),
    sub_string(Linea, 7, _, 0, TotalStr),
    number_string(Total, TotalStr),
    !.

% ---- AC10: si existe el catalogo real, la CLI respeta el tope total ----
test(catalogo_real_respeta_tope_total) :-
    (   exists_file('datos/catalogo.json') ->
        ejecutar_cli_candidatos('swipl src/main.pl candidatos --nivel 1200', Codigo, Salida, Error),
        assertion(Codigo = 0),
        assertion(Error == ""),
        total_de_salida(Salida, Total),
        assertion(Total =< 200)
    ;   true
    ).

% ---- Continuidad de la tabla de limites usados por candidatos ----
test(limite_por_rating_en_tramos_continuos) :-
    cargar_parametros('config/parametros.pl', Par),
    assertion(once(limite_por_rating(Par, 1350, 30))),
    assertion(once(limite_por_rating(Par, 1650, 45))).

test(limite_por_rating_sin_tramo,
     [throws(error(dato_invalido(parametros, rating_sin_tramo(1350)), _))]) :-
    dict_create(Par, parametros,
                [limite_tiempo-[[0, 1000, 20], [1400, 1600, 45]]]),
    limite_por_rating(Par, 1350, _Minutos).

:- end_tests(candidatos).
