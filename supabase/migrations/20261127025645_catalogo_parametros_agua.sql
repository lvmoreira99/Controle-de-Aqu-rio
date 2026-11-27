CREATE TABLE public.catalogo_parametros_agua (
  chave text PRIMARY KEY,
  nome text NOT NULL,
  ordem integer NOT NULL UNIQUE,
  faixa_min numeric(10,3),
  faixa_max numeric(10,3),
  legado boolean NOT NULL DEFAULT false,
  CHECK (
    (legado AND faixa_min IS NULL AND faixa_max IS NULL)
    OR (NOT legado AND faixa_min IS NOT NULL AND faixa_max IS NOT NULL AND faixa_max >= faixa_min)
  )
);

INSERT INTO public.catalogo_parametros_agua (chave, nome, ordem, faixa_min, faixa_max, legado) VALUES
  ('ph', 'pH', 1, 6.5, 7.5, false),
  ('temperatura', 'Temperatura (°C)', 2, 24, 26, false),
  ('amonia', 'Amônia (NH₃)', 3, 0, 0.5, false),
  ('nitrito', 'Nitrito (NO₂⁻)', 4, 0, 0.5, false),
  ('nitrato', 'Nitrato (NO₃⁻)', 5, 0, 20, false),
  ('co2', 'CO₂', 6, 20, 30, false),
  ('calcio', 'Cálcio (Ca²⁺)', 7, 350, 450, false),
  ('kh', 'KH (Dureza Carbonática)', 8, 6, 8, false),
  ('gh', 'GH (Dureza Geral)', 9, 10, 15, false),
  ('magnesio', 'Magnésio (Mg²⁺)', 10, 1200, 1400, false),
  ('oxigenio_dissolvido', 'Oxigênio Dissolvido', 11, 6, 8, false),
  ('fosfato', 'Fosfato (PO₄³⁻)', 12, 0, 0.5, false),
  ('potassio', 'Potássio (K)', 13, 10, 30, false),
  ('ferro', 'Ferro (Fe)', 14, 0.1, 0.5, false),
  ('salinidade', 'Salinidade', 15, 1025, 1035, false),
  ('cloro', 'Cloro', 16, 0, 0.5, false),
  ('tds', 'TDS (Sólidos Dissolvidos Totais)', 17, 200, 300, false),
  ('reserva_alcalina', 'Reserva alcalina', 18, NULL, NULL, true);

ALTER TABLE public.catalogo_parametros_agua ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.catalogo_parametros_agua FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.catalogo_parametros_agua TO authenticated;
GRANT ALL ON public.catalogo_parametros_agua TO service_role;
CREATE POLICY catalogo_parametros_leitura ON public.catalogo_parametros_agua
  FOR SELECT TO authenticated USING (true);

ALTER TABLE public.parametros_agua
  ADD COLUMN cloro numeric(8,3),
  ALTER COLUMN salinidade TYPE numeric(10,3);

ALTER TABLE public.faixas_ideais_parametros
  DROP CONSTRAINT faixas_ideais_parametros_parametro_chave_check,
  ADD CONSTRAINT faixas_ideais_parametros_catalogo_fkey
    FOREIGN KEY (parametro_chave) REFERENCES public.catalogo_parametros_agua(chave);

CREATE FUNCTION private.inicializar_faixas_parametros()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.faixas_ideais_parametros
    (user_id, aquario_id, parametro_chave, valor_min, valor_max, ativo)
  SELECT NEW.user_id, NEW.id, chave, faixa_min, faixa_max, true
  FROM public.catalogo_parametros_agua
  WHERE NOT legado;
  RETURN NEW;
END
$function$;

CREATE TRIGGER aquarios_inicializar_faixas
  AFTER INSERT ON public.aquarios
  FOR EACH ROW EXECUTE FUNCTION private.inicializar_faixas_parametros();
