-- Os usuários e dados criados por este teste são revertidos.
BEGIN;

DO $setup$
DECLARE u uuid := gen_random_uuid(); outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'validade-' || u::text || '@example.invalid', '{"full_name":"Teste"}'),
    (outro, 'validade-' || outro::text || '@example.invalid', '{"full_name":"Outro"}');
  UPDATE public.profiles SET telefone = '11999999999' WHERE id IN (u, outro);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('teste.usuario', u::text, true);
  PERFORM set_config('teste.outro_usuario', outro::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE i uuid; local_id uuid; rejeitado boolean; hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  INSERT INTO public.itens (grupo_item, categoria_item, subcategoria_item, categoria, natureza_estoque,
    quantidade_atual, quantidade_compra, custo_unitario, custo_aquisicao, data_compra, data_validade)
  VALUES ('alimentacao', 'Rações secas', 'Flocos', 'consumivel', 'consumivel', 3, 3, 2, 6, hoje, hoje + 5)
  RETURNING id INTO i;
  SELECT id INTO local_id FROM public.itens_estoque_locais WHERE nome = 'Estoque principal';
  PERFORM public.mover_estoque_item(i, 'consumo', 1, local_id);
  IF (SELECT quantidade_atual FROM public.itens WHERE id = i) <> 2
    OR (SELECT custo_aquisicao FROM public.itens WHERE id = i) <> 6 THEN
    RAISE EXCEPTION 'Saldo ou custo inicial incorreto';
  END IF;
  rejeitado := false;
  BEGIN PERFORM public.mover_estoque_item(i, 'consumo', 3, local_id);
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Saldo insuficiente aceito'; END IF;
  UPDATE public.itens SET data_validade = hoje - 1 WHERE id = i;
  rejeitado := false;
  BEGIN PERFORM public.mover_estoque_item(i, 'consumo', 1, local_id);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'ITEM_VENCIDO:%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Compra inicial vencida consumida sem confirmação'; END IF;
  UPDATE public.itens SET data_validade = hoje + 5 WHERE id = i;
  INSERT INTO public.itens (grupo_item, categoria_item, subcategoria_item, categoria, natureza_estoque, quantidade_atual, data_validade)
  VALUES ('alimentacao','Rações secas','Hoje','consumivel','consumivel',1,hoje),
    ('alimentacao','Rações secas','Sem saldo','consumivel','consumivel',0,hoje),
    ('alimentacao','Rações secas','Sem validade','consumivel','consumivel',1,NULL);
  PERFORM set_config('teste.item', i::text, true);
END
$test$;

SELECT set_config('request.jwt.claim.sub', current_setting('teste.outro_usuario'), true);
INSERT INTO public.itens (grupo_item, categoria_item, subcategoria_item, categoria, natureza_estoque, quantidade_atual, data_validade)
VALUES ('alimentacao','Rações secas','Outro usuário','consumivel','consumivel',1,
  (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date + 5);
SELECT set_config('request.jwt.claim.sub', current_setting('teste.usuario'), true);
DO $test$
BEGIN
  IF EXISTS (SELECT 1 FROM public.itens WHERE subcategoria_item = 'Outro usuário') THEN
    RAISE EXCEPTION 'Itens de outro usuário visíveis';
  END IF;
END
$test$;

RESET ROLE;
SELECT public.processar_validade_itens();
SELECT public.processar_validade_itens();
DO $test$
DECLARE i uuid := current_setting('teste.item')::uuid;
BEGIN
  IF (SELECT count(*) FROM public.notificacoes WHERE tipo = 'item_validade_proxima' AND metadata->>'item_id' = i::text) <> 1
    OR (SELECT count(*) FROM public.notificacoes WHERE user_id = current_setting('teste.usuario')::uuid
      AND tipo = 'item_validade_hoje' AND titulo LIKE '%Hoje%') <> 1
    OR EXISTS (SELECT 1 FROM public.notificacoes WHERE user_id = current_setting('teste.usuario')::uuid
      AND (titulo LIKE '%Sem saldo%' OR titulo LIKE '%Sem validade%')) THEN
    RAISE EXCEPTION 'Avisos de validade, saldo zero ou deduplicação incorretos';
  END IF;
END
$test$;

ROLLBACK;
