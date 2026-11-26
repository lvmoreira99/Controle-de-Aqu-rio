CREATE TABLE public.itens_estoque_movimentos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  item_id uuid REFERENCES public.itens(id) ON DELETE SET NULL,
  nome_item text NOT NULL,
  registrado_em timestamptz NOT NULL DEFAULT clock_timestamp(),
  tipo text NOT NULL CHECK (tipo IN ('saldo_inicial', 'entrada', 'consumo', 'ajuste_positivo', 'ajuste_negativo')),
  quantidade numeric(10,2) NOT NULL CHECK (quantidade >= 0),
  unidade text NOT NULL,
  saldo_anterior numeric(10,2) NOT NULL CHECK (saldo_anterior >= 0),
  saldo_posterior numeric(10,2) NOT NULL CHECK (saldo_posterior >= 0),
  custo numeric(10,2) CHECK (custo IS NULL OR custo >= 0),
  data_compra date,
  fornecedor text,
  observacoes text
);

CREATE INDEX itens_estoque_movimentos_item_idx ON public.itens_estoque_movimentos (item_id, registrado_em DESC);
CREATE INDEX itens_estoque_movimentos_user_idx ON public.itens_estoque_movimentos (user_id);
ALTER TABLE public.itens_estoque_movimentos ENABLE ROW LEVEL SECURITY;
CREATE POLICY movimentos_proprios ON public.itens_estoque_movimentos
  FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
REVOKE ALL ON public.itens_estoque_movimentos FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.itens_estoque_movimentos TO authenticated, service_role;

-- Não é possível reconstituir movimentos anteriores à instalação.
INSERT INTO public.itens_estoque_movimentos
  (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior, observacoes)
SELECT user_id, id, nome, 'saldo_inicial', quantidade_atual, unidade_medida, 0, quantidade_atual,
  'Saldo existente no início do histórico; movimentações anteriores não estão disponíveis.'
FROM public.itens;

CREATE OR REPLACE FUNCTION private.registrar_saldo_item()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  contexto jsonb;
  diferenca numeric;
  tipo_movimento text;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.unidade_medida IS DISTINCT FROM OLD.unidade_medida
      AND OLD.quantidade_atual <> 0 THEN
    RAISE EXCEPTION 'Não é possível alterar a unidade enquanto houver saldo. Registre a saída antes de mudar a unidade.';
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.quantidade_atual IS NOT DISTINCT FROM OLD.quantidade_atual THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    diferenca := NEW.quantidade_atual;
    tipo_movimento := 'saldo_inicial';
  ELSE
    diferenca := NEW.quantidade_atual - OLD.quantidade_atual;
    tipo_movimento := CASE WHEN diferenca > 0 THEN 'ajuste_positivo' ELSE 'ajuste_negativo' END;
  END IF;
  contexto := nullif(current_setting('aquario.movimento_estoque', true), '')::jsonb;
  IF contexto->>'item_id' = NEW.id::text THEN
    IF contexto->>'tipo' = 'entrada' AND diferenca > 0 THEN
      tipo_movimento := 'entrada';
    ELSIF contexto->>'tipo' = 'consumo' AND diferenca < 0 THEN
      tipo_movimento := 'consumo';
    END IF;
  ELSE
    contexto := NULL;
  END IF;

  INSERT INTO public.itens_estoque_movimentos
    (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
     custo, data_compra, fornecedor, observacoes)
  VALUES
    (NEW.user_id, NEW.id, NEW.nome, tipo_movimento, abs(diferenca), NEW.unidade_medida,
     CASE WHEN TG_OP = 'INSERT' THEN 0 ELSE OLD.quantidade_atual END, NEW.quantidade_atual,
     (contexto->>'custo')::numeric, (contexto->>'data_compra')::date,
     contexto->>'fornecedor', contexto->>'observacoes');
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.registrar_saldo_item() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER itens_registrar_saldo
  AFTER INSERT OR UPDATE OF quantidade_atual, unidade_medida ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.registrar_saldo_item();

CREATE OR REPLACE FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric)
RETURNS numeric LANGUAGE plpgsql SET search_path = 'public'
AS $function$
DECLARE
  saldo numeric;
  contexto_anterior text := current_setting('aquario.movimento_estoque', true);
BEGIN
  IF p_quantidade_usada IS NULL OR p_quantidade_usada <= 0
      OR p_quantidade_usada <> round(p_quantidade_usada, 2) THEN
    RAISE EXCEPTION 'Quantidade inválida';
  END IF;
  PERFORM set_config('aquario.movimento_estoque', jsonb_build_object('item_id', p_item_id, 'tipo', 'consumo')::text, true);
  UPDATE public.itens SET quantidade_atual = quantidade_atual - p_quantidade_usada
  WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel'
    AND quantidade_atual >= p_quantidade_usada
  RETURNING quantidade_atual INTO saldo;
  PERFORM set_config('aquario.movimento_estoque', coalesce(contexto_anterior, ''), true);
  IF saldo IS NULL THEN
    IF EXISTS (SELECT 1 FROM public.itens WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel') THEN
      RAISE EXCEPTION 'Saldo insuficiente para esta baixa';
    END IF;
    RAISE EXCEPTION 'Item não encontrado';
  END IF;
  RETURN saldo;
END
$function$;

CREATE OR REPLACE FUNCTION public.registrar_reposicao_item(p_item_id uuid, p_quantidade_comprada numeric, p_valor_pago numeric, p_data_compra date, p_vendedor text, p_observacoes text)
RETURNS void LANGUAGE plpgsql SET search_path = 'public'
AS $function$
DECLARE
  atualizado uuid;
  contexto_anterior text := current_setting('aquario.movimento_estoque', true);
BEGIN
  IF p_quantidade_comprada IS NULL OR p_quantidade_comprada <= 0
      OR p_quantidade_comprada <> round(p_quantidade_comprada, 2)
      OR p_valor_pago IS NULL OR p_valor_pago < 0 THEN
    RAISE EXCEPTION 'Valores inválidos';
  END IF;
  PERFORM set_config('aquario.movimento_estoque', jsonb_build_object(
    'item_id', p_item_id, 'tipo', 'entrada', 'custo', p_valor_pago,
    'data_compra', coalesce(p_data_compra, current_date), 'fornecedor', p_vendedor,
    'observacoes', p_observacoes)::text, true);
  UPDATE public.itens SET quantidade_atual = quantidade_atual + p_quantidade_comprada,
    custo_aquisicao = p_valor_pago, local_compra_vendedor = coalesce(nullif(p_vendedor, ''), local_compra_vendedor)
  WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel'
  RETURNING id INTO atualizado;
  PERFORM set_config('aquario.movimento_estoque', coalesce(contexto_anterior, ''), true);
  IF atualizado IS NULL THEN RAISE EXCEPTION 'Item não encontrado'; END IF;
  INSERT INTO public.itens_historico_compras
    (user_id, item_id, data_compra, quantidade_comprada, valor_pago, local_compra_vendedor, observacoes)
  VALUES (auth.uid(), p_item_id, coalesce(p_data_compra, current_date), p_quantidade_comprada, p_valor_pago, p_vendedor, p_observacoes);
END
$function$;
