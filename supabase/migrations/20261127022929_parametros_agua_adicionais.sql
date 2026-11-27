ALTER TABLE public.parametros_agua
  ADD COLUMN oxigenio_dissolvido numeric(8,3),
  ADD COLUMN potassio numeric(8,3),
  ADD COLUMN ferro numeric(8,3),
  ADD COLUMN tds numeric(10,3);

ALTER TABLE public.faixas_ideais_parametros
  DROP CONSTRAINT faixas_ideais_parametros_parametro_chave_check;

ALTER TABLE public.faixas_ideais_parametros
  ADD CONSTRAINT faixas_ideais_parametros_parametro_chave_check
  CHECK (parametro_chave IN (
    'ph', 'temperatura', 'amonia', 'nitrito', 'nitrato', 'co2',
    'calcio', 'kh', 'gh', 'magnesio', 'oxigenio_dissolvido',
    'fosfato', 'potassio', 'ferro', 'salinidade', 'tds', 'reserva_alcalina'
  ));
