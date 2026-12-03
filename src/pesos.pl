% Lectura de pesos de preferencia desde config/parametros.pl (F1-02).
% Los valores viven en el archivo de parametros; nada hardcodeado aqui.

peso(debil, Valor) :- peso_debil(Valor).
peso(banda, Valor) :- peso_banda(Valor).
peso(progresiva, Valor) :- peso_progresiva(Valor).
peso(variedad, Valor) :- peso_variedad(Valor).

orden_pesos([debil, banda, progresiva, variedad]).
