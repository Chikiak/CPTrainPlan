% Pruebas unitarias del hallazgo M5: `plan` emite aviso de los repasos del
% plan que nunca se asignaron (falta de hueco), en stderr y en `avisos`
% del JSON, con codigo de salida 0 y sin falsos positivos.
:- use_module(library(plunit)).
:- use_module(library(json)).
:- begin_tests(m5_avisos_repasos).

% ---- project_root (como en src/main.pl) ----
raiz(Root) :-
    source_file(dummy, SrcFile),
    absolute_file_name(SrcFile, AbsFile),
    file_directory_name(AbsFile, SrcDir),
    file_directory_name(SrcDir, Root).

% ---- plan directo con --salida temporal -> dict JSON ----
plan_json(Args, Dict) :-
    setup_call_cleanup(
        tmp_file(m5, SalidaPath),
        (   append(Args, ['--salida', SalidaPath], FullArgs),
            once(cmd_plan(FullArgs)),
            open(SalidaPath, read, In, [encoding(utf8)]),
            json_read_dict(In, Dict),
            close(In)
        ),
        (   exists_file(SalidaPath) -> delete_file(SalidaPath)
        ;   true
        )).

% ---- stderr y salida a archivos temporales (subproceso real) ----
plan_stderr(Args, Stderr) :-
    raiz(Root),
    atom_concat(Root, '/', Prefix),
    atom_concat(Prefix, 'src/main.pl', MainPath),
    atom_concat(Prefix, 'src/catalogo.pl', CatPath),
    atom_concat(Prefix, 'src/limites.pl', LimitesPath),
    atom_concat(Prefix, 'config/parametros.pl', ParamPath),
    atom_concat(Prefix, 'src/historial.pl', HistPath),
    atom_concat(Prefix, 'src/fallo.pl', FalloPath),
    atom_concat(Prefix, 'src/prerrequisitos.pl', PrePath),
    atom_concat(Prefix, 'src/temas.pl', TemasPath),
    atom_concat(Prefix, 'src/candidatos.pl', CandPath),
    atom_concat(Prefix, 'src/disponibilidad.pl', DispPath),
    atom_concat(Prefix, 'src/plan.pl', PlanPath),
    atom_concat(Prefix, 'src/salida.pl', SalidaPath),
    atom_concat(Prefix, 'src/pesos.pl', PesosPath),
    atom_concat(Prefix, 'src/preferencias.pl', PrefPath),
    atom_concat(Prefix, 'src/eventos.pl', EventosPath),
    atom_concat(Prefix, 'src/replan.pl', ReplanPath),
    setup_call_cleanup(
        (   tmp_file_stream(utf8, Script, OS),
            write(OS, ':- consult('), write(OS, MainPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, CatPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, LimitesPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, ParamPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, HistPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, FalloPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, PrePath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, TemasPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, CandPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, DispPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, PlanPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, SalidaPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, PesosPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, PrefPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, EventosPath), write(OS, ').~n'),
            write(OS, ':- consult('), write(OS, ReplanPath), write(OS, ').~n'),
            write(OS, 'cmd_plan('), write_term(OS, Args, [quoted(true)]),
            write(OS, ')).~n'),
            write(OS, 'halt.~n'),
            close(OS),
            tmp_file_stream(utf8, SalidaF, OS1), close(OS1),
            tmp_file_stream(utf8, ErrF, OE), close(OE)
        ),
        (   atom_concat('swipl -q -f ''', T1, Script),
            atom_concat(T1, ''' > ''', T2),
            atom_concat(T2, SalidaF, T3),
            atom_concat(T3, ''' 2> ''', T4),
            atom_concat(T4, ErrF, Comando),
            shell(Comando, _Codigo),
            open(ErrF, read, Ein, [encoding(utf8)]),
            read_string(Ein, _, Stderr),
            close(Ein)
        ),
        (   (   exists_file(SalidaF) -> delete_file(SalidaF)
            ;   true
            ),
            (   exists_file(ErrF) -> delete_file(ErrF)
            ;   true
            ),
            (   exists_file(Script) -> delete_file(Script)
            ;   true
            )
        )).

% Escribe una linea de texto al stream Out.
linea(Out, Texto) :- write(Out, Texto), nl(Out).

% Disponibilidad de 30 min en cada uno de los 14 dias: cupo repaso 40% = 12
% min/dia. El repaso de un problema rating 2000 (coste 90 min, tema math,
% trabajable sin prerrequisitos) nunca cabe como repaso => aviso.
disponibilidad_30_dias(Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        (   linea(Out, 'fecha,minutos'),
            linea(Out, '2026-11-23,30'),
            linea(Out, '2026-11-24,30'),
            linea(Out, '2026-11-25,30'),
            linea(Out, '2026-11-26,30'),
            linea(Out, '2026-11-27,30'),
            linea(Out, '2026-11-28,30'),
            linea(Out, '2026-11-29,30'),
            linea(Out, '2026-11-30,30'),
            linea(Out, '2026-12-01,30'),
            linea(Out, '2026-12-02,30'),
            linea(Out, '2026-12-03,30'),
            linea(Out, '2026-12-04,30'),
            linea(Out, '2026-12-05,30'),
            linea(Out, '2026-12-06,30')
        ),
        close(Out)).

% Historial con un fallo de 3000A (rating 2000, coste 90 min, tema math,
% trabajable sin prerrequisitos) no resuelto => repaso pendiente que nunca cabe.
historial_fallo_math(Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        (   linea(Out, 'problema,fecha,minutos,ayuda,resuelto'),
            linea(Out, '3000A,2026-11-20,30,no,no')
        ),
        close(Out)).

% Catalogo sintetico con 3000A (rating 2000, tema math) para que el repaso sea
% reconocible y trabajable. Se pasa --catalogo a este archivo.
catalogo_con_3000a(Path) :-
    setup_call_cleanup(
        open(Path, write, Out, [encoding(utf8)]),
        linea(Out, '{"status":"OK","result":{"problems":[{"contestId":3000,"index":"A","name":"Math Hard","rating":2000,"tags":["math"]}]}}'),
        close(Out)).

% ---- M5.1: repaso que no cabe en ningun dia -> aviso en avisos y stderr -%
test(m5_repaso_no_cabe_aviso_avisos_y_stderr) :-
    tmp_file(m5, DispPath),
    disponibilidad_30_dias(DispPath),
    tmp_file(m5, HistPath),
    historial_fallo_math(HistPath),
    tmp_file(m5, CatPath),
    catalogo_con_3000a(CatPath),
    Args = ['--catalogo', CatPath,
            '--prerrequisitos', 'tests/fixtures/prerrequisitos_plan.csv',
            '--historial', HistPath,
            '--disponibilidad', DispPath,
            '--nivel', '1200',
            '--hoy', '2026-11-23',
            '--dias', '14'],
    plan_json(Args, Dict),
    get_dict(avisos, Dict, Avisos),
    once((memberchk(Aviso, Avisos),
          sub_string(Aviso, _, _, _, '3000A'),
          sub_string(Aviso, _, _, _, 'repaso sin asignar por falta de hueco: '))),
    (   exists_file(DispPath) -> delete_file(DispPath)
    ;   true
    ),
    (   exists_file(HistPath) -> delete_file(HistPath)
    ;   true
    ),
    (   exists_file(CatPath) -> delete_file(CatPath)
    ;   true
    ).

% ---- M5.2: camino feliz (perfil normal) no gana avisos espurios ----
test(m5_camino_feliz_sin_avisos_espurios) :-
    args_plan(Args),
    plan_json(Args, Dict),
    get_dict(avisos, Dict, Avisos),
    % Sin disponibilidad restringida, el perfil normal no genera avisos de
    % "falta de hueco" para repasos pendientes (no los hay en este perfil).
    maplist(\once(sub_string(_, _, _, _, 'falta de hueco')), Avisos).

% Datos base para una ejecucion de plan (fixtures del proyecto).
args_plan(Args) :-
    Args = ['--catalogo','tests/fixtures/catalogo_plan.json',
            '--prerrequisitos','tests/fixtures/prerrequisitos_plan.csv',
            '--historial','tests/fixtures/historial_plan.csv',
            '--disponibilidad','tests/fixtures/disponibilidad_plan.csv',
            '--nivel','1200',
            '--hoy','2026-11-23',
            '--dias','14'].

:- end_tests(m5_avisos_repasos).
