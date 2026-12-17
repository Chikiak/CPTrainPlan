% Lectura de pesos de preferencia desde config/parametros.pl (F1-02).
% Los valores viven en el archivo de parametros; nada hardcodeado aqui.
% Par es el dict inmutable de parametros de la ejecucion.

peso(Par, debil, Valor) :- param_valor(Par, peso_debil, Valor).
peso(Par, banda, Valor) :- param_valor(Par, peso_banda, Valor).
peso(Par, progresiva, Valor) :- param_valor(Par, peso_progresiva, Valor).
peso(Par, variedad, Valor) :- param_valor(Par, peso_variedad, Valor).
