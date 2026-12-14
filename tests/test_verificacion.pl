% Pruebas unitarias del issue F3-02 (verificación de dominio: selección,
% límite reducido y efecto en el estado). Una prueba por AC (AC1-AC8),
% deterministas, sin mocks, sin red. Los catálogos e intentos son sintéticos.
% Ejecutado dentro de tests/all.pl, que ya carga src/ (incluido
% src/verificaciones.pl, src/eventos.pl, src/temas.pl) y config/parametros.pl.
:- use_module(library(plunit)).
:- use_module(library(process)).

:- begin_tests(verificacion).

% ---------------------------------------------------------------------------
% Helpers
% ---------------------------------------------------------------------------

% Ejecuta swipl en subproceso con un Goal y devuelve (Code, Stdout, Stderr).
swipl_goal(Goal, Code, Stdout, Stderr) :-
    process_create(path(swipl),
                   ['-q', '-g', Goal, '-t', halt],
                   [stdout(pipe(Out)), stderr(pipe(Err)), stdin(null), process(PID)]),
    process_wait(PID, Estado),
    (   Estado = exit(Code0) -> Code = Code0
    ;   Code = 1
    ),
    read_string(Out, _, Stdout),
    read_string(Err, _, Stderr),
    close(Out),
    close(Err).

% Ejecuta el CLI `plan` real como subproceso y devuelve (Code, Stdout, Stderr).
% Captura stdout y stderr por pipe (sin shell/1, sin temporales de salida).
plan_cli(Args, Code, Stdout, Stderr) :-
    process_create(path(swipl),
                   ['-q','src/main.pl','plan'|Args],
                   [stdout(pipe(Out)), stderr(pipe(Err)), stdin(null), process(PID)]),
    process_wait(PID, Estado),
    (   Estado = exit(Code0) -> Code = Code0
    ;   Code = 1
    ),
    read_string(Out, _, Stdout),
    read_string(Err, _, Stderr),
    close(Out),
    close(Err).

% Extrae los identificadores (átomo) de una lista de candidato/5.
ids_de(Probs, Ids) :- maplist(arg(1), Probs, Ids).

% Construye un catálogo dict sintético a partir de una lista de problemas.
catalogo_sintetico(Ps, Cat) :-
    Cat = catalogo{result: resultado{problems: Ps}}.

% Carga los parámetros de verificación (racha=2, pct_x=70) desde config y los
% pone a disposición de Goal a través del dict inmutable Par.
con_parametros_verif(Par, Goal) :-
    cargar_parametros('config/parametros.pl', Par),
    Goal.

% ---------------------------------------------------------------------------
% AC1: solo se seleccionan problemas de temas dominado (RF-7.1).
% ---------------------------------------------------------------------------
test(verificacion_solo_dominados) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9001, index: 'A', name: 'P1', rating: 1200, tags: ["math"]},
              problema{contestId: 9001, index: 'B', name: 'P2', rating: 1200, tags: ["math", "graphs"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          Estados = [estado("math", dominado),
                     estado("dp", debil),
                     estado("greedy", en_progreso),
                     estado("trees", sin_datos)],
          Pares = ["graphs"-"dp"],
          Intentos = [],
          Resueltos = [],
          % "math" dominado => acierta y devuelve 9001A (9001B bloqueado por graphs->dp debil).
          problema_verificacion(Par, Cat, Intentos, Resueltos, Estados, Pares, "math", 1200, Problema),
          arg(1, Problema, Id),
          assertion(Id = '9001A'),
          % "dp" debil => no es dominado => falla limpiamente.
          \+ problema_verificacion(Par, Cat, Intentos, Resueltos, Estados, Pares, "dp", 1200, _),
          % "greedy" en_progreso => no es dominado => falla.
          \+ problema_verificacion(Par, Cat, Intentos, Resueltos, Estados, Pares, "greedy", 1200, _),
          % "trees" sin_datos => no es dominado => falla.
          \+ problema_verificacion(Par, Cat, Intentos, Resueltos, Estados, Pares, "trees", 1200, _)
      )).

% ---------------------------------------------------------------------------
% AC2: el problema no está en Intentos ni en Resueltos (RF-7.2).
% ---------------------------------------------------------------------------
test(verificacion_no_resuelto_antes) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9003, index: 'A', name: 'P1', rating: 1200, tags: ["math"]},
              problema{contestId: 9003, index: 'B', name: 'P2', rating: 1200, tags: ["math"]},
              problema{contestId: 9003, index: 'C', name: 'P3', rating: 1200, tags: ["math"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          Estados = [estado("math", dominado)],
          Pares = [],
          Intentos = [intento('9003A', '2026-11-20', 10, no, si, 1)],
          Resueltos = ['9003B'],
          % 9003A está en Intentos, 9003B en Resueltos => solo 9003C.
          problema_verificacion(Par, Cat, Intentos, Resueltos, Estados, Pares, "math", 1200, Problema),
          arg(1, Problema, Id),
          assertion(Id = '9003C')
      )).

% ---------------------------------------------------------------------------
% AC3: minutos = floor(pct_x * X / 100) (RF-7.3).
%   rating 1400 => X=45 => 45*70//100 = 31.
%   rating 1200 => X=30 => 30*70//100 = 21.
% ---------------------------------------------------------------------------
test(verificacion_limite_reducido) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9004, index: 'A', name: 'P1', rating: 1400, tags: ["math"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          Estados = [estado("math", dominado)],
          Pares = [],
          Intentos = [],
          Resueltos = [],
          problema_verificacion(Par, Cat, Intentos, Resueltos, Estados, Pares, "math", 1400, Problema),
          arg(3, Problema, Minutos),
          assertion(Minutos =:= 31),
          catalogo_sintetico([
              problema{contestId: 9005, index: 'A', name: 'P1', rating: 1200, tags: ["math"]}
          ], Cat2),
          Estados2 = [estado("math", dominado)],
          problema_verificacion(Par, Cat2, Intentos, Resueltos, Estados2, Pares, "math", 1200, Problema2),
          arg(3, Problema2, Minutos2),
          assertion(Minutos2 =:= 21)
      )).

% ---------------------------------------------------------------------------
% AC4: tema más antiguo primero (última verificación; sin registro, último
% intento; empate => alfabético).
% ---------------------------------------------------------------------------
test(verificacion_tema_mas_antiguo) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9010, index: 'A', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9010, index: 'B', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9010, index: 'C', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9010, index: 'D', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9010, index: 'E', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9011, index: 'A', name: 'P', rating: 1200, tags: ["dp"]},
              problema{contestId: 9011, index: 'B', name: 'P', rating: 1200, tags: ["dp"]},
              problema{contestId: 9011, index: 'C', name: 'P', rating: 1200, tags: ["dp"]},
              problema{contestId: 9011, index: 'D', name: 'P', rating: 1200, tags: ["dp"]},
              problema{contestId: 9011, index: 'E', name: 'P', rating: 1200, tags: ["dp"]},
              problema{contestId: 9012, index: 'A', name: 'P', rating: 1200, tags: ["greedy"]},
              problema{contestId: 9012, index: 'B', name: 'P', rating: 1200, tags: ["greedy"]},
              problema{contestId: 9012, index: 'C', name: 'P', rating: 1200, tags: ["greedy"]},
              problema{contestId: 9012, index: 'D', name: 'P', rating: 1200, tags: ["greedy"]},
              problema{contestId: 9012, index: 'E', name: 'P', rating: 1200, tags: ["greedy"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          Intentos = [
              intento('9010A','2026-11-11',10,no,si,1),
              intento('9010B','2026-11-12',10,no,si,2),
              intento('9010C','2026-11-13',10,no,si,3),
              intento('9010D','2026-11-14',10,no,si,4),
              intento('9010E','2026-11-15',10,no,si,5),
              intento('9011A','2026-11-06',10,no,si,6),
              intento('9011B','2026-11-07',10,no,si,7),
              intento('9011C','2026-11-08',10,no,si,8),
              intento('9011D','2026-11-09',10,no,si,9),
              intento('9011E','2026-11-10',10,no,si,10),
              intento('9012A','2026-11-14',10,no,si,11),
              intento('9012B','2026-11-15',10,no,si,12),
              intento('9012C','2026-11-16',10,no,si,13),
              intento('9012D','2026-11-17',10,no,si,14),
              intento('9012E','2026-11-18',10,no,si,15)
          ],
          Verificaciones = [
              verificacion('2026-11-10', "dp", '9011A', acierto),
              verificacion('2026-11-18', "greedy", '9012A', acierto)
          ],
          temas_a_verificar(Par, Intentos, Cat, Idx, Verificaciones, Temas),
          assertion(Temas = ["dp", "math", "greedy"]),
          Verificaciones2 = [
              verificacion('2026-11-10', "dp", '9011A', acierto),
              verificacion('2026-11-10', "math", '9010A', acierto),
              verificacion('2026-11-18', "greedy", '9012A', acierto)
          ],
          temas_a_verificar(Par, Intentos, Cat, Idx, Verificaciones2, Temas2),
          assertion(Temas2 = ["dp", "math", "greedy"])
      )).

% ---------------------------------------------------------------------------
% AC5: una verificación acierto deja el tema dominado (RF-7.4).
% ---------------------------------------------------------------------------
test(verificacion_superada_mantiene_dominado) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9020, index: 'A', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9020, index: 'B', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9020, index: 'C', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9020, index: 'D', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9020, index: 'E', name: 'P', rating: 1200, tags: ["math"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          Intentos = [
              intento('9020A','2026-11-10',10,no,si,1),
              intento('9020B','2026-11-11',10,no,si,2),
              intento('9020C','2026-11-12',10,no,si,3),
              intento('9020D','2026-11-13',10,no,si,4),
              intento('9020E','2026-11-14',10,no,si,5)
          ],
          Verificaciones = [verificacion('2026-11-20', "math", '9001A', acierto)],
          estado_tema_con_verificaciones(Par, "math", Intentos, Idx, Verificaciones, Estado),
          assertion(Estado = dominado)
      )).

% ---------------------------------------------------------------------------
% AC6a: una verificación fallo deja el tema debil (RF-7.5), con y sin el
% problema de la verificación en Intentos.
% ---------------------------------------------------------------------------
test(verificacion_fallada_deja_debil) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9030, index: 'A', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'B', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'C', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'D', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'E', name: 'P', rating: 1200, tags: ["math"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          IntentosBase = [
              intento('9030A','2026-11-10',10,no,si,1),
              intento('9030B','2026-11-11',10,no,si,2),
              intento('9030C','2026-11-12',10,no,si,3),
              intento('9030D','2026-11-13',10,no,si,4),
              intento('9030E','2026-11-14',10,no,si,5)
          ],
          Verificaciones = [verificacion('2026-11-20', "math", '9001A', fallo)],
          estado_tema_con_verificaciones(Par, "math", IntentosBase, Idx, Verificaciones, E1),
          assertion(E1 = debil),
          append(IntentosBase, [intento('9001A','2026-11-20',10,no,no,6)], IntentosCon),
          estado_tema_con_verificaciones(Par, "math", IntentosCon, Idx, Verificaciones, E2),
          assertion(E2 = debil)
      )).

% ---------------------------------------------------------------------------
% AC6b: recuperación por racha (2 aciertos seguidos posteriores al fallo).
% ---------------------------------------------------------------------------
test(verificacion_recupera_con_dos_aciertos) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9030, index: 'A', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'B', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'C', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'D', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9030, index: 'E', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9031, index: 'A', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9031, index: 'B', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9031, index: 'C', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9031, index: 'D', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9031, index: 'E', name: 'P', rating: 1200, tags: ["math"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          IntentosBase = [
              intento('9030A','2026-11-10',10,no,si,1),
              intento('9030B','2026-11-11',10,no,si,2),
              intento('9030C','2026-11-12',10,no,si,3),
              intento('9030D','2026-11-13',10,no,si,4),
              intento('9030E','2026-11-14',10,no,si,5)
          ],
          Verificaciones = [verificacion('2026-11-20', "math", '9001A', fallo)],
          % 1 acierto después del fallo => racha 1 < 2 => sigue debil.
          append(IntentosBase, [intento('9031A','2026-11-21',10,no,si,6)], Intentos1),
          estado_tema_con_verificaciones(Par, "math", Intentos1, Idx, Verificaciones, E1),
          assertion(E1 = debil),
          % acierto, fallo, acierto => racha rota => sigue debil.
          append(IntentosBase, [intento('9031A','2026-11-21',10,no,si,6),
                                intento('9031B','2026-11-22',10,no,no,7),
                                intento('9031C','2026-11-23',10,no,si,8)], Intentos2),
          estado_tema_con_verificaciones(Par, "math", Intentos2, Idx, Verificaciones, E2),
          assertion(E2 = debil),
          % 2 aciertos seguidos => recupera a dominado.
          append(IntentosBase, [intento('9031D','2026-11-21',10,no,si,6),
                                intento('9031E','2026-11-22',10,no,si,7)], Intentos3),
          estado_tema_con_verificaciones(Par, "math", Intentos3, Idx, Verificaciones, E3),
          assertion(E3 = dominado)
      )).

% ---------------------------------------------------------------------------
% AC7: sin verificaciones el estado es intacto; CLI con --verificaciones.
% ---------------------------------------------------------------------------
test(sin_verificaciones_estado_intacto) :-
    con_parametros_verif(Par,
      (   catalogo_sintetico([
              problema{contestId: 9040, index: 'A', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9040, index: 'B', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9040, index: 'C', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9040, index: 'D', name: 'P', rating: 1200, tags: ["math"]},
              problema{contestId: 9040, index: 'E', name: 'P', rating: 1200, tags: ["math"]}
          ], Cat),
          problemas_lista(Cat, Lista), indice_catalogo(Lista, Idx),
          cargar_parametros('config/parametros.pl', Par),
          Secuencias = [
              [],
              [acierto],
              [fallo, acierto],
              [acierto, acierto, fallo, acierto],
              [acierto, acierto, acierto, acierto, acierto]
          ],
          maplist(secuencia_estado_intacto(Par, Idx), Secuencias)
      )),
    % CLI con --verificaciones válido => código 0, stderr vacío.
    plan_cli(['--catalogo','tests/fixtures/catalogo_plan.json',
              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
              '--historial','tests/fixtures/historial_fallos.csv',
              '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
              '--nivel','1200',
              '--hoy','2026-11-23',
              '--dias','14',
              '--verificaciones','tests/fixtures/verificaciones.csv'],
             Code, _Stdout, Stderr),
    assertion(Code =:= 0),
    assertion(Stderr == ""),
    % CLI con --verificaciones ruta inexistente => código 1 y error: en stderr.
    plan_cli(['--catalogo','tests/fixtures/catalogo_plan.json',
              '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
              '--historial','tests/fixtures/historial_fallos.csv',
              '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
              '--nivel','1200',
              '--hoy','2026-11-23',
              '--dias','14',
              '--verificaciones','ruta/inexistente.csv'],
             Code2, _Stdout2, Stderr2),
    assertion(Code2 =:= 1),
    (   sub_string(Stderr2, _, _, _, 'error:') -> true ; assertion(false) ).

secuencia_estado_intacto(Par, Idx, Secuencia) :-
    (   Secuencia = [] -> Intentos = []
    ;   build_intentos(Secuencia, '2026-11-10', Intentos)
    ),
    veredictos_por_tema(Par, "math", Intentos, Idx, Veredictos),
    estado_tema(Par, Veredictos, Estado1),
    estado_tema_con_verificaciones(Par, "math", Intentos, Idx, [], Estado2),
    assertion(Estado1 = Estado2).

% build_intentos(+Secuencia, +FechaBaseISO, -Intentos): intento por veredicto,
% fechas 2026-11-10 .. 2026-11-14, resuelto=si si acierto, no si fallo.
build_intentos([], _, []).
build_intentos([V|Vs], FechaBase, [Intento|Rest]) :-
    (   V = acierto -> Resuelto = si
    ;   V = fallo -> Resuelto = no
    ),
    Intento = intento('9040A', FechaBase, 10, no, Resuelto, 1),
    fecha_siguiente(FechaBase, FechaSig),
    build_intentos(Vs, FechaSig, Rest).

% fecha_siguiente('2026-11-10','2026-11-11') etc. (solo las fechas que usamos: 10..14).
fecha_siguiente('2026-11-10', '2026-11-11').
fecha_siguiente('2026-11-11', '2026-11-12').
fecha_siguiente('2026-11-12', '2026-11-13').
fecha_siguiente('2026-11-13', '2026-11-14').
fecha_siguiente('2026-11-14', '2026-11-15').

% ---------------------------------------------------------------------------
% AC8: CSV inválido => error: y código 1 (fecha imposible, resultado inválido,
% columnas != 4). Patrón de tests/test_fechas.pl (subproceso real).
% ---------------------------------------------------------------------------
test(verificaciones_csv_invalido_error) :-
    Casos = [
        fecha_imposible('2026-02-31', "math", '2001A', acierto),
        resultado_invalido('2026-11-20', "math", '2001A', regular),
        columnas_incorrectas('2026-11-20', "math", '2001A')
    ],
    maplist(csv_invalido_caso, Casos).

csv_invalido_caso(fecha_imposible(F, T, P, R)) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, CsvPath, CsvStream),
        (   escribir_filas_csv(CsvStream, [['fecha','tema','problema','resultado'], [F, T, P, R]]),
            flush_output(CsvStream),
            close(CsvStream),
            plan_cli(['--catalogo','tests/fixtures/catalogo_plan.json',
                      '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                      '--historial','tests/fixtures/historial_fallos.csv',
                      '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                      '--nivel','1200',
                      '--hoy','2026-11-23',
                      '--dias','14',
                      '--verificaciones',CsvPath],
                     Code, _Stdout, Stderr),
            assertion(Code =:= 1),
            (   sub_string(Stderr, _, _, _, 'error:') -> true ; assertion(false) )
        ),
        (   catch(close(CsvStream), _, true),
            delete_file(CsvPath)
        )).
csv_invalido_caso(resultado_invalido(F, T, P, R)) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, CsvPath, CsvStream),
        (   escribir_filas_csv(CsvStream, [['fecha','tema','problema','resultado'], [F, T, P, R]]),
            flush_output(CsvStream),
            close(CsvStream),
            plan_cli(['--catalogo','tests/fixtures/catalogo_plan.json',
                      '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                      '--historial','tests/fixtures/historial_fallos.csv',
                      '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                      '--nivel','1200',
                      '--hoy','2026-11-23',
                      '--dias','14',
                      '--verificaciones',CsvPath],
                     Code, _Stdout, Stderr),
            assertion(Code =:= 1),
            (   sub_string(Stderr, _, _, _, 'error:') -> true ; assertion(false) )
        ),
        (   catch(close(CsvStream), _, true),
            delete_file(CsvPath)
        )).
csv_invalido_caso(columnas_incorrectas(F, T, P)) :-
    setup_call_cleanup(
        tmp_file_stream(utf8, CsvPath, CsvStream),
        (   escribir_filas_csv(CsvStream, [['fecha','tema','problema','resultado'], [F, T, P]]),
            flush_output(CsvStream),
            close(CsvStream),
            plan_cli(['--catalogo','tests/fixtures/catalogo_plan.json',
                      '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
                      '--historial','tests/fixtures/historial_fallos.csv',
                      '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
                      '--nivel','1200',
                      '--hoy','2026-11-23',
                      '--dias','14',
                      '--verificaciones',CsvPath],
                     Code, _Stdout, Stderr),
            assertion(Code =:= 1),
            (   sub_string(Stderr, _, _, _, 'error:') -> true ; assertion(false) )
        ),
        (   catch(close(CsvStream), _, true),
            delete_file(CsvPath)
        )).

escribir_filas_csv(_Out, []).
escribir_filas_csv(Out, [Cols|Rest]) :-
    atomic_list_concat(Cols, ",", Linea),
    format(Out, '~s~n', [Linea]),
    escribir_filas_csv(Out, Rest).

:- end_tests(verificacion).
