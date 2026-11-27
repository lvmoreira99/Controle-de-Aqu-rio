BEGIN;

-- A estrutura nova não reconstrói compras antigas; os dados de teste devem estar vazios.
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM public.itens)
    OR EXISTS (SELECT 1 FROM public.itens_unidades)
    OR EXISTS (SELECT 1 FROM public.itens_estoque_movimentos) THEN
    RAISE EXCEPTION 'A migração exige que os registros de teste de itens estejam vazios. Nenhum dado foi excluído.';
  END IF;
END
$guard$;

ALTER TABLE public.itens
  DROP COLUMN nome,
  DROP COLUMN sku,
  ADD COLUMN data_compra date NOT NULL DEFAULT current_date,
  ADD COLUMN custo_unitario numeric(10,2) NOT NULL DEFAULT 0 CHECK (custo_unitario >= 0),
  ADD COLUMN quantidade_compra numeric(14,3) NOT NULL DEFAULT 1 CHECK (quantidade_compra >= 0),
  ADD COLUMN data_validade date,
  ALTER COLUMN subcategoria_item SET NOT NULL,
  ADD CONSTRAINT itens_item_preenchido_check CHECK (length(btrim(subcategoria_item)) > 0),
  ADD CONSTRAINT itens_validade_consumivel_check CHECK (
    data_validade IS NULL OR (natureza_estoque = 'consumivel'
      AND grupo_item IN ('testes_medicao', 'quimicos_suplementos', 'alimentacao'))
  );

CREATE OR REPLACE FUNCTION private.validar_validade_compra()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
BEGIN
  IF NEW.data_validade IS DISTINCT FROM OLD.data_validade AND EXISTS (
    SELECT 1 FROM public.itens_estoque_movimentos
    WHERE item_id = NEW.id AND tipo = 'entrada' AND lote_id IS NULL
  ) THEN
    RAISE EXCEPTION 'Não é possível alterar a validade: esta compra possui entradas adicionais sem lote.';
  END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.validar_validade_compra() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_validar_validade_compra BEFORE UPDATE OF data_validade ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.validar_validade_compra();

CREATE OR REPLACE FUNCTION private.validar_unidade_item()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
DECLARE v_nome text;
BEGIN
  IF NEW.item_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.item_id IS DISTINCT FROM OLD.item_id) THEN
    SELECT subcategoria_item INTO v_nome FROM public.itens WHERE id = NEW.item_id AND user_id = NEW.user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Item sem permissão'; END IF;
    NEW.nome_item := v_nome;
  ELSIF TG_OP = 'INSERT' THEN
    RAISE EXCEPTION 'Informe o item da unidade';
  END IF;
  IF NEW.aquario_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.aquario_id IS DISTINCT FROM OLD.aquario_id) AND NOT EXISTS (
    SELECT 1 FROM public.aquarios WHERE id = NEW.aquario_id AND user_id = NEW.user_id
  ) THEN RAISE EXCEPTION 'Aquário sem permissão'; END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION private.registrar_movimento_saldo_estoque()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  contexto jsonb; saldo public.itens_estoque_saldos%ROWTYPE;
  antes numeric; depois numeric; mudanca numeric; item_nome text; item_unidade text;
BEGIN
  contexto := nullif(current_setting('aquario.estoque_contexto', true), '')::jsonb;
  IF contexto IS NULL THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RAISE EXCEPTION 'Movimente o estoque usando uma operação autorizada.';
  END IF;
  saldo := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  IF (contexto->>'item_id')::uuid IS DISTINCT FROM saldo.item_id THEN RAISE EXCEPTION 'Contexto de movimentação inválido.'; END IF;
  antes := CASE WHEN TG_OP = 'INSERT' THEN 0 ELSE OLD.quantidade END;
  depois := CASE WHEN TG_OP = 'DELETE' THEN 0 ELSE NEW.quantidade END;
  mudanca := depois - antes;
  IF contexto->>'tipo' = 'transferencia' AND mudanca > 0 THEN RETURN NEW; END IF;
  IF mudanca = 0 THEN
    IF TG_OP = 'UPDATE' AND OLD.local_id IS DISTINCT FROM NEW.local_id AND OLD.quantidade > 0 THEN
      SELECT subcategoria_item, unidade_medida INTO item_nome, item_unidade FROM public.itens WHERE id = saldo.item_id;
      INSERT INTO public.itens_estoque_movimentos
        (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
         observacoes, local_origem_id, local_destino_id, lote_id, unidade_id, operacao_id)
      VALUES (saldo.user_id, saldo.item_id, item_nome, 'transferencia', OLD.quantidade, item_unidade,
        OLD.quantidade, NEW.quantidade, contexto->>'observacoes', OLD.local_id, NEW.local_id,
        NEW.lote_id, NEW.unidade_id, coalesce(nullif(contexto->>'operacao_id', '')::uuid, gen_random_uuid()));
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;
  SELECT subcategoria_item, unidade_medida INTO item_nome, item_unidade FROM public.itens WHERE id = saldo.item_id;
  INSERT INTO public.itens_estoque_movimentos
    (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
     custo, data_compra, fornecedor, observacoes, local_origem_id, local_destino_id, lote_id, unidade_id, operacao_id)
  VALUES (saldo.user_id, saldo.item_id, item_nome, contexto->>'tipo', abs(mudanca), item_unidade, antes, depois,
    nullif(contexto->>'custo', '')::numeric, nullif(contexto->>'data', '')::date,
    contexto->>'fornecedor', contexto->>'observacoes', nullif(contexto->>'local_origem_id', '')::uuid,
    nullif(contexto->>'local_destino_id', '')::uuid, saldo.lote_id, saldo.unidade_id,
    coalesce(nullif(contexto->>'operacao_id', '')::uuid, gen_random_uuid()));
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.registrar_entrada_estoque(
  p_item_id uuid, p_quantidade numeric, p_valor_pago numeric, p_data_compra date,
  p_fornecedor text, p_observacoes text, p_local_id uuid DEFAULT NULL,
  p_controlar_lote boolean DEFAULT false, p_codigo_lote text DEFAULT NULL,
  p_data_fabricacao date DEFAULT NULL, p_data_abertura date DEFAULT NULL, p_validade date DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  item public.itens%ROWTYPE; v_local_id uuid; lote uuid;
  contexto_anterior text := current_setting('aquario.estoque_contexto', true); op uuid := gen_random_uuid();
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF p_quantidade IS NULL OR p_quantidade <= 0 OR p_quantidade <> round(p_quantidade, 3)
      OR p_valor_pago IS NULL OR p_valor_pago < 0 THEN RAISE EXCEPTION 'Quantidade ou valor de entrada inválido.'; END IF;
  SELECT * INTO item FROM public.itens WHERE id = p_item_id AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND OR item.natureza_estoque <> 'consumivel' THEN RAISE EXCEPTION 'Consumível não encontrado.'; END IF;
  IF item.data_validade IS NOT NULL AND NOT coalesce(p_controlar_lote, false) THEN
    RAISE EXCEPTION 'Uma nova compra de item com validade deve ser registrada como lote.';
  END IF;
  IF p_local_id IS NULL THEN
    INSERT INTO public.itens_estoque_locais (user_id, nome) VALUES (auth.uid(), 'Estoque principal')
    ON CONFLICT (user_id, nome) DO UPDATE SET nome = excluded.nome RETURNING id INTO v_local_id;
  ELSE
    SELECT id INTO v_local_id FROM public.itens_estoque_locais WHERE id = p_local_id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Local de estoque não encontrado.'; END IF;
  END IF;
  IF coalesce(p_controlar_lote, false) THEN
    IF p_data_abertura IS NOT NULL AND p_data_fabricacao IS NOT NULL AND p_data_abertura < p_data_fabricacao
        OR p_validade IS NOT NULL AND p_data_fabricacao IS NOT NULL AND p_validade < p_data_fabricacao
        OR p_validade IS NOT NULL AND p_data_abertura IS NOT NULL AND p_validade < p_data_abertura THEN
      RAISE EXCEPTION 'As datas do lote são inconsistentes.';
    END IF;
    INSERT INTO public.itens_estoque_lotes (user_id, item_id, codigo, data_fabricacao, data_abertura, validade)
    VALUES (auth.uid(), item.id, nullif(btrim(p_codigo_lote), ''), p_data_fabricacao, p_data_abertura, p_validade)
    RETURNING id INTO lote;
  ELSIF p_codigo_lote IS NOT NULL OR p_data_fabricacao IS NOT NULL OR p_data_abertura IS NOT NULL OR p_validade IS NOT NULL THEN
    RAISE EXCEPTION 'Ative o controle de lote para preencher os dados do lote.';
  END IF;
  PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
    'item_id', item.id, 'tipo', 'entrada', 'custo', p_valor_pago,
    'data', coalesce(p_data_compra, current_date), 'fornecedor', p_fornecedor,
    'observacoes', p_observacoes, 'local_destino_id', v_local_id, 'lote_id', lote, 'operacao_id', op)::text, true);
  IF lote IS NULL THEN
    INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, quantidade)
    VALUES (auth.uid(), item.id, v_local_id, p_quantidade)
    ON CONFLICT (item_id, local_id) WHERE lote_id IS NULL AND unidade_id IS NULL
    DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
  ELSE
    INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, lote_id, quantidade)
    VALUES (auth.uid(), item.id, v_local_id, lote, p_quantidade)
    ON CONFLICT (item_id, local_id, lote_id) WHERE lote_id IS NOT NULL
    DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
  END IF;
  INSERT INTO public.itens_historico_compras
    (user_id, item_id, data_compra, quantidade_comprada, valor_pago, local_compra_vendedor, observacoes)
  VALUES (auth.uid(), item.id, coalesce(p_data_compra, current_date), p_quantidade, p_valor_pago, p_fornecedor, p_observacoes);
  PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
  RETURN lote;
END
$function$;

CREATE OR REPLACE FUNCTION public.mover_estoque_item(
  p_item_id uuid, p_tipo text, p_quantidade numeric, p_local_origem_id uuid DEFAULT NULL,
  p_local_destino_id uuid DEFAULT NULL, p_lote_id uuid DEFAULT NULL,
  p_custo numeric DEFAULT NULL, p_data date DEFAULT NULL, p_fornecedor text DEFAULT NULL,
  p_observacoes text DEFAULT NULL, p_permitir_vencido boolean DEFAULT false
)
RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  item public.itens%ROWTYPE;
  origem uuid;
  destino uuid;
  saldo record;
  restante numeric;
  disponivel numeric;
  total numeric;
  lote_data date;
  contexto_anterior text := current_setting('aquario.estoque_contexto', true);
  op uuid := gen_random_uuid();
  quantidade_lote numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF p_quantidade IS NULL OR p_quantidade <= 0 OR p_quantidade <> round(p_quantidade, 3) THEN
    RAISE EXCEPTION 'Informe uma quantidade positiva com até três casas decimais.';
  END IF;
  IF p_tipo NOT IN ('consumo','perda','descarte','descarte_vencido','ajuste_positivo','ajuste_negativo','transferencia','devolucao') THEN
    RAISE EXCEPTION 'Tipo de movimentação inválido.';
  END IF;
  SELECT * INTO item FROM public.itens WHERE id = p_item_id AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado.'; END IF;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','devolucao') AND item.natureza_estoque <> 'consumivel' THEN
    RAISE EXCEPTION 'Esta operação só se aplica a consumíveis.';
  END IF;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','transferencia','ajuste_negativo') THEN
    IF p_local_origem_id IS NULL THEN RAISE EXCEPTION 'Selecione o local de origem.'; END IF;
    SELECT id INTO origem FROM public.itens_estoque_locais WHERE id = p_local_origem_id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Local de origem sem permissão.'; END IF;
  END IF;
  IF p_tipo IN ('ajuste_positivo','devolucao','transferencia') THEN
    IF p_local_destino_id IS NULL THEN RAISE EXCEPTION 'Selecione o local de destino.'; END IF;
    SELECT id INTO destino FROM public.itens_estoque_locais WHERE id = p_local_destino_id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Local de destino sem permissão.'; END IF;
  END IF;
  IF p_tipo = 'transferencia' AND origem = destino THEN RAISE EXCEPTION 'Origem e destino precisam ser diferentes.'; END IF;
  IF p_lote_id IS NOT NULL THEN
    SELECT validade INTO lote_data FROM public.itens_estoque_lotes
    WHERE id = p_lote_id AND item_id = item.id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Lote não encontrado.'; END IF;
    IF p_tipo = 'consumo' AND lote_data IS NOT NULL AND lote_data < current_date AND NOT coalesce(p_permitir_vencido, false) THEN
      RAISE EXCEPTION USING MESSAGE = 'ITEM_VENCIDO: este lote venceu em ' || to_char(lote_data, 'DD/MM/YYYY') || '.';
    END IF;
    IF p_tipo = 'descarte_vencido' AND (lote_data IS NULL OR lote_data >= current_date) THEN
      RAISE EXCEPTION 'O lote selecionado não está vencido.';
    END IF;
  END IF;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','ajuste_negativo','transferencia') THEN
    SELECT coalesce(sum(s.quantidade),0) INTO disponivel FROM public.itens_estoque_saldos s
    LEFT JOIN public.itens_estoque_lotes l ON l.id = s.lote_id
    WHERE s.item_id = item.id AND s.local_id = origem AND (p_lote_id IS NULL OR s.lote_id = p_lote_id)
      AND s.unidade_id IS NULL
      AND (p_tipo <> 'descarte_vencido' OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) < current_date);
    IF p_quantidade > disponivel THEN RAISE EXCEPTION 'Saldo insuficiente neste local ou lote.'; END IF;
  END IF;
  restante := p_quantidade;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','ajuste_negativo','transferencia') THEN
    FOR saldo IN
      SELECT s.*, coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) AS validade
      FROM public.itens_estoque_saldos s
      LEFT JOIN public.itens_estoque_lotes l ON l.id = s.lote_id
      WHERE s.item_id = item.id AND s.local_id = origem AND s.unidade_id IS NULL
        AND s.quantidade > 0 AND (p_lote_id IS NULL OR s.lote_id = p_lote_id)
        AND (p_tipo <> 'consumo' OR coalesce(p_permitir_vencido, false)
          OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) IS NULL
          OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) >= current_date)
        AND (p_tipo <> 'descarte_vencido'
          OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) < current_date)
      ORDER BY coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) ASC NULLS LAST, s.id
      FOR UPDATE OF s
    LOOP
      EXIT WHEN restante <= 0;
      quantidade_lote := least(restante, saldo.quantidade);
      PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
        'item_id', item.id, 'tipo', CASE WHEN p_tipo = 'descarte_vencido' THEN 'descarte' ELSE p_tipo END,
        'custo', p_custo, 'data', p_data, 'fornecedor', p_fornecedor, 'observacoes', p_observacoes,
        'local_origem_id', origem, 'local_destino_id', destino, 'lote_id', saldo.lote_id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET quantidade = quantidade - quantidade_lote WHERE id = saldo.id;
      IF p_tipo = 'transferencia' THEN
        IF saldo.lote_id IS NULL THEN
          INSERT INTO public.itens_estoque_saldos (user_id,item_id,local_id,quantidade)
          VALUES (auth.uid(),item.id,destino,quantidade_lote)
          ON CONFLICT (item_id,local_id) WHERE lote_id IS NULL AND unidade_id IS NULL
          DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
        ELSE
          INSERT INTO public.itens_estoque_saldos (user_id,item_id,local_id,lote_id,quantidade)
          VALUES (auth.uid(),item.id,destino,saldo.lote_id,quantidade_lote)
          ON CONFLICT (item_id,local_id,lote_id) WHERE lote_id IS NOT NULL
          DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
        END IF;
      END IF;
      restante := restante - quantidade_lote;
    END LOOP;
    IF restante > 0 THEN
      IF p_tipo = 'consumo' AND NOT coalesce(p_permitir_vencido, false) AND p_lote_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.itens_estoque_saldos s
            LEFT JOIN public.itens_estoque_lotes l ON l.id = s.lote_id
            WHERE s.item_id = item.id AND s.local_id = origem AND s.unidade_id IS NULL AND s.quantidade > 0
              AND coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) < current_date
          ) THEN
        RAISE EXCEPTION USING MESSAGE = 'ITEM_VENCIDO: o estoque disponível inclui lote vencido.';
      END IF;
      RAISE EXCEPTION 'Saldo insuficiente neste local ou lote.';
    END IF;
  ELSIF p_tipo IN ('ajuste_positivo','devolucao') THEN
    PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
      'item_id', item.id, 'tipo', p_tipo, 'observacoes', p_observacoes,
      'local_destino_id', destino, 'operacao_id', op)::text, true);
    INSERT INTO public.itens_estoque_saldos (user_id,item_id,local_id,quantidade)
    VALUES (auth.uid(),item.id,destino,p_quantidade)
    ON CONFLICT (item_id,local_id) WHERE lote_id IS NULL AND unidade_id IS NULL
    DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
  END IF;
  PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
  SELECT coalesce(sum(quantidade),0) INTO total FROM public.itens_estoque_saldos WHERE item_id = item.id;
  RETURN total;
END
$function$;

ALTER TABLE public.notificacoes DROP CONSTRAINT notificacoes_tipo_check;
ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_tipo_check
  CHECK (tipo IN ('ciclagem_concluida', 'item_validade_proxima', 'item_validade_hoje'));

CREATE OR REPLACE FUNCTION public.processar_validade_itens()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date; total integer;
BEGIN
  WITH saldos_validade AS (
    SELECT i.id AS item_id, i.user_id, i.aquario_id, i.subcategoria_item, i.marca, i.unidade_medida,
      i.data_validade AS validade, NULL::uuid AS lote_id, sum(s.quantidade) AS quantidade
    FROM public.itens i JOIN public.itens_estoque_saldos s ON s.item_id = i.id AND s.user_id = i.user_id
    WHERE i.grupo_item IN ('testes_medicao', 'quimicos_suplementos', 'alimentacao')
      AND i.natureza_estoque = 'consumivel' AND i.status <> 'descartado'
      AND i.data_validade IN (hoje, hoje + 5) AND s.lote_id IS NULL
    GROUP BY i.id
    HAVING sum(s.quantidade) > 0
    UNION ALL
    SELECT i.id, i.user_id, i.aquario_id, i.subcategoria_item, i.marca, i.unidade_medida,
      l.validade, l.id, sum(s.quantidade)
    FROM public.itens i
    JOIN public.itens_estoque_lotes l ON l.item_id = i.id AND l.user_id = i.user_id
    JOIN public.itens_estoque_saldos s ON s.item_id = i.id AND s.lote_id = l.id AND s.user_id = i.user_id
    WHERE i.grupo_item IN ('testes_medicao', 'quimicos_suplementos', 'alimentacao')
      AND i.natureza_estoque = 'consumivel' AND i.status <> 'descartado' AND l.validade IN (hoje, hoje + 5)
    GROUP BY i.id, l.id
    HAVING sum(s.quantidade) > 0
  )
  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT user_id,
    CASE WHEN validade = hoje THEN 'item_validade_hoje' ELSE 'item_validade_proxima' END,
    CASE WHEN validade = hoje THEN 'Vence hoje — ' ELSE 'Próximo do vencimento — ' END || subcategoria_item,
    format('%s%s vence em %s. Saldo disponível: %s %s.',
      subcategoria_item, CASE WHEN nullif(btrim(marca), '') IS NULL THEN '' ELSE ' · ' || marca END,
      to_char(validade, 'DD/MM/YYYY'), quantidade, unidade_medida),
    aquario_id,
    'validade:' || coalesce(lote_id::text, 'item:' || item_id::text) || ':' || validade::text || ':' ||
      CASE WHEN validade = hoje THEN 'hoje' ELSE '5dias' END,
    jsonb_build_object('item_id', item_id, 'lote_id', lote_id, 'validade', validade)
  FROM saldos_validade
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;
  GET DIAGNOSTICS total = ROW_COUNT;
  RETURN total;
END
$function$;
REVOKE ALL ON FUNCTION public.processar_validade_itens() FROM PUBLIC, anon, authenticated;
SELECT cron.schedule('aquamanager-validade-itens', '*/15 * * * *', 'SELECT public.processar_validade_itens();');

COMMIT;
