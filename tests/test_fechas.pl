% Pruebas del issue F2-05: B6 (fechas imposibles), opción repetida y
% determinismo de los helpers de fecha. Sin mocks, sin red.
%
% Este fichero se ejecuta dentro de tests/all.pl, que es quien carga
% src/historial.pl (de donde salen bisiesto/1 y dia_valido_mes/3); por eso ya
% no hace consultas propias aqui. Ejecutado suelto, sin all.pl, esos dos
% predicados no estarian disponibles.
%
% Cada prueba ejecuta el comando real `swipl -q src/main.pl plan ...` con
% process_create (sin shell/1), comprueba el código de salida real Y el
% mensaje real de stderr, y borra TODOS los temporales (CSV de entrada, JSON
% de salida, stdout y stderr) con tmp_file_stream/3 + setup_call_cleanup/3:
% ni un assertion fallido deja ficheros en /tmp.
:- use_module(library(plunit)).
:- use_module(library(process)).

:- begin_tests(fechas).

% ---------------------------------------------------------------------------
% Helpers: ejecución real del CLI, sin shell/1
% ---------------------------------------------------------------------------

% fechas_ejecutar(+Args, -Code, -Stdout, -Stderr)
%   Ejecuta `swipl -q src/main.pl plan <Args...>` como proceso real y devuelve
%   el código numérico real y el texto real de stdout y stderr. Los dos
%   temporales se borran en el cleanup, asi que no quedan residuos si una
%   aserción falla antes. stdin(null) para que el hijo no herede la entrada.
fechas_ejecutar(Args, Code, Stdout, Stderr) :-
    setup_call_cleanup(tmp_file_stream(utf8, OutPath, OutStream),
        setup_call_cleanup(tmp_file_stream(utf8, ErrPath, ErrStream),
            (   process_create(path(swipl),
                               ['-q','src/main.pl','plan'|Args],
                               [stdout(stream(OutStream)),
                                stderr(stream(ErrStream)),
                                stdin(null),
                                process(PID)]),
                process_wait(PID, Estado),
                fechas_codigo_de_estado(Estado, Code),
                % Se leen con los ficheros aun presentes: el cleanup los borra.
                fechas_leer_texto(OutPath, Stdout),
                fechas_leer_texto(ErrPath, Stderr)
            ),
            fechas_limpiar(ErrStream, ErrPath)),
        fechas_limpiar(OutStream, OutPath)).

% Código numérico real del proceso: una señal u otra condición cuenta como 1.
fechas_codigo_de_estado(exit(Code), Code) :- !.
fechas_codigo_de_estado(_, 1).

fechas_cerrar(Stream) :- catch(close(Stream), _, true).

% Cierra el flujo y borra el temporal pase lo que pase en el goal.
fechas_limpiar(Stream, Path) :-
    fechas_cerrar(Stream),
    (   exists_file(Path) -> delete_file(Path)
    ;   true
    ).

% Lee un fichero de texto. UTF-8 explicito: los mensajes del CLI llevan
% acentos ("línea", "opción") y deben compararse por contenido.
fechas_leer_texto(Path, Texto) :-
    (   exists_file(Path) ->
        setup_call_cleanup(open(Path, read, In, [encoding(utf8)]),
                           read_string(In, _, Texto),
                           close(In))
    ;   Texto = ""
    ).

% El texto empieza por ese prefijo.
fechas_empieza_por(Texto, Prefijo) :- string_concat(Prefijo, _, Texto).

% El texto contiene ese fragmento (átomo o cadena). once/1 porque sub_string/5
% con la posición sin ligar deja choicepoint y la prueba debe ser determinista.
fechas_contiene(Texto, Fragmento) :- once(sub_string(Texto, _, _, _, Fragmento)).

% fechas_plan(+Historial, +Disponibilidad, +Salida, -Code, -Stdout, -Stderr)
%   Comando `plan` real sobre los fixtures compartidos, sustituyendo las rutas
%   dadas (los temporales de cada prueba).
fechas_plan(Historial, Disponibilidad, Salida, Code, Stdout, Stderr) :-
    fechas_ejecutar(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                     '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                     '--historial', Historial,
                     '--disponibilidad', Disponibilidad,
                     '--nivel', '1200',
                     '--hoy', '2026-11-23',
                     '--dias', '2',
                     '--salida', Salida],
                    Code, Stdout, Stderr).

% ---------------------------------------------------------------------------
% AC1: fecha imposible rechazada en el historial (B6)
% ---------------------------------------------------------------------------
% Las cuatro fechas imposibles (dia de mas, mes de mas, dia cero y febrero de
% mas) deben rechazarse con el mensaje de src/historial.pl y código 1: se
% comprueba CÓDIGO y MENSAJE real, no solo que el proceso acabe en 1.
test(fecha_imposible_rechazada_historial) :-
    FechasMalas = ['2026-02-31', '2026-04-31', '2026-13-01', '2026-11-00'],
    maplist(fecha_mala_en_historial, FechasMalas).

fecha_mala_en_historial(BadFecha) :-
    setup_call_cleanup(tmp_file_stream(utf8, HistPath, HistStream),
        setup_call_cleanup(tmp_file_stream(utf8, SalidaPath, SalStream),
            (   format(HistStream, 'problema,fecha,minutos,ayuda,resuelto~n', []),
                format(HistStream, 'P1,~s,10,no,no~n', [BadFecha]),
                flush_output(HistStream),
                fechas_plan(HistPath,
                            'tests/fixtures/disponibilidad_plan.csv',
                            SalidaPath, Code, _Stdout, Stderr),
                Code =:= 1,
                fechas_empieza_por(Stderr, "error: "),
                fechas_contiene(Stderr, "fecha_no_iso"),
                fechas_contiene(Stderr, BadFecha)
            ),
            fechas_limpiar(SalStream, SalidaPath)),
        fechas_limpiar(HistStream, HistPath)).

% ---------------------------------------------------------------------------
% AC1: fecha imposible rechazada en la disponibilidad (B6)
% ---------------------------------------------------------------------------
test(fecha_imposible_rechazada_disponibilidad) :-
    FechasMalas = ['2026-02-31', '2026-04-31', '2026-13-01', '2026-11-00'],
    maplist(fecha_mala_en_disponibilidad, FechasMalas).

fecha_mala_en_disponibilidad(BadFecha) :-
    setup_call_cleanup(tmp_file_stream(utf8, DispPath, DispStream),
        setup_call_cleanup(tmp_file_stream(utf8, SalidaPath, SalStream),
            (   format(DispStream, 'fecha,minutos~n', []),
                format(DispStream, '~s,60~n', [BadFecha]),
                flush_output(DispStream),
                fechas_plan('tests/fixtures/historial_plan.csv',
                            DispPath, SalidaPath, Code, _Stdout, Stderr),
                Code =:= 1,
                fechas_empieza_por(Stderr, "error: "),
                fechas_contiene(Stderr, "fecha_no_iso"),
                fechas_contiene(Stderr, BadFecha)
            ),
            fechas_limpiar(SalStream, SalidaPath)),
        fechas_limpiar(DispStream, DispPath)).

% ---------------------------------------------------------------------------
% AC3: opción repetida en el CLI (--nivel N --nivel M): mensaje claro
% ---------------------------------------------------------------------------
test(opcion_repetida_error_claro) :-
    setup_call_cleanup(tmp_file_stream(utf8, SalidaPath, SalStream),
        (   fechas_ejecutar(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                             '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                             '--historial', 'tests/fixtures/historial_plan.csv',
                             '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                             '--nivel', '1200',
                             '--nivel', '999',
                             '--hoy', '2026-11-23',
                             '--dias', '2',
                             '--salida', SalidaPath],
                            Code, _Stdout, Stderr),
            Code =:= 1,
            fechas_empieza_por(Stderr, "error: argumentos: opcion_repetida")
        ),
        fechas_limpiar(SalStream, SalidaPath)).

% ---------------------------------------------------------------------------
% AC4: --hoy con fecha imposible rechazada desde el CLI (B6)
% ---------------------------------------------------------------------------
test(hoy_imposible_rechazado) :-
    fechas_ejecutar(['--catalogo', 'tests/fixtures/catalogo_plan.json',
                     '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
                     '--historial', 'tests/fixtures/historial_plan.csv',
                     '--disponibilidad', 'tests/fixtures/disponibilidad_plan.csv',
                     '--nivel', '1200',
                     '--hoy', '2026-02-31',
                     '--dias', '2'],
                    Code, _Stdout, Stderr),
    Code =:= 1,
    fechas_empieza_por(Stderr, "error: argumentos: hoy_no_es_fecha_iso").

% ---------------------------------------------------------------------------
% AC2: determinismo de los helpers de fecha (bisiesto/dia_valido_mes)
% ---------------------------------------------------------------------------
test(suite_sin_warnings_determinismo) :-
    bisiesto(2024),
    dia_valido_mes(2024, 2, 29),
    \+ dia_valido_mes(2026, 2, 29),
    \+ bisiesto(2026).

:- end_tests(fechas).