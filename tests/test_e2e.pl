% Pruebas de integración del issue F0-06 (camino feliz y reproducibilidad).
% Ejecuta el subcomando plan como proceso real y verifica el archivo de salida.
:- use_module(library(plunit)).
:- use_module(library(filesex)).
:- use_module(library(json)).
% Modulos cargados ANTES de begin_tests (modulo user): cargar dentro del
% begin_tests reproduciria el error "No permission to load source ... (trying
% to load into plunit_e2e)" al ser consultado desde tests/all.pl. Con esta
% posicion el fichero es autonomo individualmente y limpio dentro de all.pl.
:- consult('../src/catalogo.pl').
:- consult('../src/limites.pl').
:- consult('../config/parametros.pl').
:- consult('../src/historial.pl').
:- consult('../src/prerrequisitos.pl').
:- consult('../src/temas.pl').
:- consult('../src/candidatos.pl').
:- consult('../src/disponibilidad.pl').
:- consult('../src/plan.pl').
:- begin_tests(e2e).

% ---- AC6: camino feliz con comando de verificación ----
test(camino_feliz_e2e) :-
    % Ejecutar plan como proceso y verificar código 0 y archivo con 14 días.
    % Temporal unico por prueba (tmp_file/2) para no compartir ruta fija en
    % /tmp entre sesiones (condicion de carrera RNF-5).
    tmp_file(plan_salida_test, SalidaPath),
    format(atom(Comando),
           'swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --nivel 1200 --hoy 2026-11-23 --dias 14 --salida ~w', [SalidaPath]),
    setup_call_cleanup(
        true,
        (   (   shell(Comando, Code),
                Code =:= 0 ->
                (   exists_file(SalidaPath) -> true
                ;   assertion(false)
                ),
                cargar_catalogo('tests/fixtures/catalogo_plan.json', _Cat),
                leer_disponibilidad('tests/fixtures/disponibilidad_plan.csv', _Disp),
                leer_historial('tests/fixtures/historial_plan.csv', _Int),
                % Leer el JSON de verdad y verificar su estructura (B5).
                leer_plan_dias(SalidaPath, Dias),
                assertion(length(Dias, 14)),
                % 14 días con fechas consecutivas desde hoy (2026-11-23 .. 2026-12-06).
                % json_read_dict devuelve las fechas como cadenas, no como átomos.
                FechasEsperadas = ["2026-11-23","2026-11-24","2026-11-25","2026-11-26","2026-11-27","2026-11-28","2026-11-29","2026-11-30","2026-12-01","2026-12-02","2026-12-03","2026-12-04","2026-12-05","2026-12-06"],
                maplist(get_dict(fecha), Dias, FechasReales),
                assertion(FechasReales == FechasEsperadas),
                % Cada ítem tiene tipo y estado válidos (constraint dura del contrato).
                maplist(items_tipo_estado_validos, Dias),
                % La carga nunca excede la disponibilidad (constraint dura).
                maplist(carga_ok, Dias)
            ;   assertion(false)
            )
        ),
        (   exists_file(SalidaPath) -> delete_file(SalidaPath) ; true
        )).

% ---- AC7: salida idéntica en dos ejecuciones ----
test(salida_identica_en_dos_ejecuciones) :-
    tmp_file(plan_salida_test1, Salida1),
    tmp_file(plan_salida_test2, Salida2),
    format(atom(Comando1),
           'swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --nivel 1200 --hoy 2026-11-23 --dias 14 --salida ~w', [Salida1]),
    format(atom(Comando2),
           'swipl src/main.pl plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --nivel 1200 --hoy 2026-11-23 --dias 14 --salida ~w', [Salida2]),
    setup_call_cleanup(
        true,
        (   (   shell(Comando1, Code1),
                Code1 =:= 0,
                shell(Comando2, Code2),
                Code2 =:= 0 ->
                (   exists_file(Salida1),
                    exists_file(Salida2) ->
                    true
                ;   assertion(false)
                ),
                % Comparar archivos byte a byte
                format(atom(ComandoDiff), 'diff ~w ~w', [Salida1, Salida2]),
                shell(ComandoDiff, DiffCode),
                DiffCode =:= 0
            ;   assertion(false)
            )
        ),
        (   (exists_file(Salida1) -> delete_file(Salida1) ; true),
            (exists_file(Salida2) -> delete_file(Salida2) ; true)
        )).

% ---- AC8: error si carpeta de salida no existe ----
test(error_salida_en_carpeta_inexistente) :-
    % Directorio derivado de tmp_file/2 (no creado, no compartido globalmente)
    % en lugar de /tmp/carpeta_que_no_existe/plan.json (condicion de carrera).
    tmp_file(carpeta_inexistente, CarpetaPath),
    (   exists_file(CarpetaPath) -> delete_file(CarpetaPath) ; true ),
    atom_concat(CarpetaPath, '/plan.json', SalidaPath),
    format(atom(Args),
           'plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --nivel 1200 --hoy 2026-11-23 --dias 14 --salida ~s',
           [SalidaPath]),
    cli_stderr(Args, Code, Stderr),
    Code =:= 1,
    % La salida de error empieza por 'error:' y nombra la ruta de salida.
    (   sub_string(Stderr, _, _, _, 'error:') -> true ; assertion(false) ),
    (   sub_string(Stderr, _, _, _, SalidaPath) -> true ; assertion(false) ),
    % No queda un fichero a medias en la ruta de salida.
    \+ exists_file(SalidaPath).

% Helper: ejecuta el CLI y devuelve (Codigo, Stderr) capturando stderr en un archivo.
cli_stderr(Args, Code, Stderr) :-
    file_tmp_name(Tmp),
    atom_concat('swipl src/main.pl ', Args, Prefijo),
    atom_concat(Prefijo, ' 2>', ComandoConRedir),
    atom_concat(ComandoConRedir, ' ', Comando),
    atom_concat(Comando, Tmp, ComandoFinal),
    shell(ComandoFinal, Code),
    (   exists_file(Tmp) ->
        open(Tmp, read, In),
        read_string(In, _, Stderr),
        close(In),
        delete_file(Tmp)
    ;   Stderr = ''
    ).

% Helper: ejecuta el CLI y devuelve (Codigo, Stdout) capturando stdout en un archivo.
cli_stdout(Args, Code, Stdout) :-
    file_tmp_name(Tmp),
    atom_concat('swipl src/main.pl ', Args, Prefijo),
    atom_concat(Prefijo, ' 1>', ComandoConRedir),
    atom_concat(ComandoConRedir, ' ', Comando),
    atom_concat(Comando, Tmp, ComandoFinal),
    shell(ComandoFinal, Code),
    (   exists_file(Tmp) ->
        open(Tmp, read, In),
        read_string(In, _, Stdout),
        close(In),
        delete_file(Tmp)
    ;   Stdout = ''
    ).

% Helper: nombre de archivo temporal único en /tmp. tmp_file/2 lo genera unico
% por llamada, de modo que dos sesiones no comparten ruta (sin condicion de
% carrera). Es determinista (una unica solucion).
file_tmp_name(P) :- tmp_file(b1_parse, P).

% ---- B1: una opción válida nunca es culpada por un error posterior ----
test(b1_nivel_invalido_no_culpa_a_hoy) :-
    % --nivel abc es el error real (no entero); --hoy es válido y nunca debe ser acusado.
    cli_stderr('plan --nivel abc --hoy 2026-11-23', Code, Stderr),
    Code =:= 1,
    (   sub_string(Stderr, _, _, _, 'nivel') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'error: opción desconocida o bandera sin valor: --hoy') ->
        assertion(false)
    ;   true
    ).

% ---- B2: --nivel debe ser entero (12.5 rechazado, abc diagnóstico claro) ----
test(b2_nivel_flotante_rechazado) :-
    cli_stderr('plan --nivel 12.5 --hoy 2026-11-23 --dias 2', Code, Stderr),
    Code =:= 1,
    (   sub_string(Stderr, _, _, _, 'error:') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'nivel') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'entero') -> true
    ;   assertion(false)
    ).

test(b2_nivel_no_entero_diagnostico_claro) :-
    cli_stderr('plan --nivel abc --hoy 2026-11-23 --dias 2', Code, Stderr),
    Code =:= 1,
    (   sub_string(Stderr, _, _, _, 'error:') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'nivel') -> true
    ;   assertion(false)
    ),
    % Nunca se acusa a --hoy siendo válido (B1).
    (   sub_string(Stderr, _, _, _, 'error: opción desconocida o bandera sin valor: --hoy') ->
        assertion(false)
    ;   true
    ),
    (   sub_string(Stderr, _, _, _, 'error: --hoy es obligatorio') ->
        assertion(false)
    ;   true
    ).

% ---- B2: --dias entero positivo (negativo y no entero rechazados) ----
test(b2_dias_negativo_rechazado) :-
    cli_stderr('plan --nivel 1200 --hoy 2026-11-23 --dias -3', Code, Stderr),
    Code =:= 1,
    (   sub_string(Stderr, _, _, _, 'error:') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'dias') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'domain_error') -> assertion(false)
    ;   true
    ).

test(b2_dias_no_entero_rechazado) :-
    cli_stderr('plan --nivel 1200 --hoy 2026-11-23 --dias abc', Code, Stderr),
    Code =:= 1,
    (   sub_string(Stderr, _, _, _, 'error:') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'dias') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'domain_error') -> assertion(false)
    ;   true
    ).

% ---- B2: --hoy con formato ISO YYYY-MM-DD ----
test(b2_hoy_formato_iso_rechazado) :-
    cli_stderr('plan --nivel 1200 --hoy abc --dias 2', Code, Stderr),
    Code =:= 1,
    (   sub_string(Stderr, _, _, _, 'error:') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'hoy') -> true
    ;   assertion(false)
    ),
    (   sub_string(Stderr, _, _, _, 'fecha_iso') -> true
    ;   assertion(false)
    ).

% ---- B1: un catálogo mal formado (sin result.problems) no acusa a --catalogo ----
test(b1_catalogo_malformado_no_culpa_a_catalogo) :-
    tmp_file(b1_catalogo_sin_problems, Generado),
    setup_call_cleanup(
        (   open(Generado, write, Out),
            format(Out, '{"status":"OK","result":{}}', []),
            close(Out)
        ),
        (   atom_concat('catalogo --catalogo ', Generado, Args),
            cli_stderr(Args, Code, Stderr),
            Code =:= 1,
            (   sub_string(Stderr, _, _, _, 'error: opción desconocida o bandera sin valor: --catalogo') ->
                assertion(false)
            ;   true
            ),
            % El diagnóstico real (catálogo/problemas) se conserva en el mensaje de error.
            (   (sub_string(Stderr, _, _, _, 'problems'); sub_string(Stderr, _, _, _, 'problema')) -> true
            ;   assertion(false)
            )
        ),
        (   exists_file(Generado) -> delete_file(Generado) ; true
        )).

% ---- B3: ruta texto del plan (sin --salida) exige motivo con estado real ----
% El síntoma de B3 vivía en esta ruta: 'Temas: geometry=' (estado vacio) o
% 'Temas: ' (sin tema). Exigir un tema con estado real es discriminante:
% pre-fix daba 'Temas: math=' (sin estado) y nunca 'Temas: math=sin_datos'.
test(plan_ruta_texto_motivo_con_estado_real) :-
    Args = 'plan --catalogo tests/fixtures/catalogo_plan.json --prerrequisitos tests/fixtures/prerrequisitos_plan.csv --historial tests/fixtures/historial_plan.csv --disponibilidad tests/fixtures/disponibilidad_plan.csv --nivel 1200 --hoy 2026-11-23 --dias 14',
    cli_stdout(Args, Code, Out),
    assertion(Code =:= 0),
    % Hay al menos una linea de temas
    (   sub_string(Out, _, _, _, 'Temas: ') -> true
    ;   assertion(false)
    ),
    % Al menos un tema con estado real (no vacio tras el '=')
    (   sub_string(Out, _, _, _, 'Temas: math=sin_datos') -> true
    ;   sub_string(Out, _, _, _, 'Temas: strings=en_progreso') -> true
    ;   assertion(false)
    ).

% Leer los días de un archivo JSON de plan (JSON real con library(json)).
leer_plan_dias(Path, Dias) :-
    open(Path, read, In, [encoding(utf8)]),
    json_read_dict(In, Dict),
    close(In),
    get_dict(dias, Dict, Dias).

% Cada ítem del día tiene tipo y estado válidos (contrato de salida).
items_tipo_estado_validos(Dia) :-
    get_dict(items, Dia, Items),
    maplist(item_tipo_estado_valido, Items).

item_tipo_estado_valido(Item) :-
    get_dict(tipo, Item, Tipo),
    memberchk(Tipo, ["nuevo","repaso","simulacro","verificacion"]),
    get_dict(estado, Item, Estado),
    memberchk(Estado, ["hecho","pendiente"]).

% Constraint dura: la carga del día no excede su disponibilidad.
carga_ok(Dia) :-
    get_dict(carga, Dia, Carga),
    get_dict(disponible, Dia, Disponible),
    Carga =< Disponible.
