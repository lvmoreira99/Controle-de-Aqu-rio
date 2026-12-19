-- Execute em ambiente de teste após a migration; os dados são revertidos.
BEGIN;

DO $setup$
DECLARE u uuid := gen_random_uuid(); outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'teste-validade-' || u::text || '@example.invalid', '{"full_name":"Teste"}'),
    (outro, 'teste-validade-' || outro::text || '@example.invalid', '{"full_name":"Outro"}');
  UPDATE public.profiles SET telefone = '11999999999' WHERE id IN (u, outro);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('teste.usuario', u::text, true);
  PERFORM set_config('teste.outro', outro::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  grupo uuid; unidade bigint; com_validade uuid; sem_validade uuid; compra uuid;
  hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
  rejeitado boolean := false;
BEGIN
  SELECT id INTO grupo FROM public.grupos_itens WHERE chave = 'equipamentos';
  SELECT id INTO unidade FROM public.grandezas WHERE ativo LIMIT 1;
  com_validade := public.salvar_item_catalogo_com_grandeza(NULL, grupo, 'Com validade', unidade, true, true);
  sem_validade := public.salvar_item_catalogo_com_grandeza(NULL, grupo, 'Sem validade', unidade, false, false);
  IF NOT EXISTS (SELECT 1 FROM public.catalogo_itens WHERE id = com_validade AND tem_validade AND usa_energia)
    OR NOT EXISTS (SELECT 1 FROM public.catalogo_itens WHERE id = sem_validade AND NOT tem_validade AND NOT usa_energia) THEN
    RAISE EXCEPTION 'As opções não foram salvas por item.';
  END IF;
  INSERT INTO public.itens (grupo_catalogo_id, item_catalogo_id, categoria, natureza_estoque,
    quantidade_atual, quantidade_compra, custo_unitario, custo_aquisicao, data_compra, data_validade)
  VALUES (grupo, com_validade, 'consumivel', 'consumivel', 1, 1, 1, 1, hoje, hoje + 5)
  RETURNING id INTO compra;
  BEGIN
    INSERT INTO public.itens (grupo_catalogo_id, item_catalogo_id, categoria, natureza_estoque,
      quantidade_atual, quantidade_compra, custo_unitario, custo_aquisicao, data_compra, data_validade)
    VALUES (grupo, sem_validade, 'consumivel', 'consumivel', 1, 1, 1, 1, hoje, hoje + 5);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%não permite controle de validade%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Item sem validade aceitou data de vencimento.'; END IF;
  PERFORM set_config('teste.compra', compra::text, true);
  PERFORM set_config('teste.catalogo', com_validade::text, true);
  PERFORM set_config('teste.grupo', grupo::text, true);
  PERFORM set_config('teste.unidade', unidade::text, true);
END
$test$;

RESET ROLE;
SELECT public.processar_validade_itens();
DO $test$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.notificacoes
    WHERE user_id = current_setting('teste.usuario')::uuid
      AND tipo = 'item_validade_proxima' AND metadata->>'item_id' = current_setting('teste.compra')) THEN
    RAISE EXCEPTION 'Notificação do item com validade não foi gerada.';
  END IF;
END
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE rejeitado boolean := false;
BEGIN
  PERFORM public.salvar_item_catalogo_com_grandeza(
    current_setting('teste.catalogo')::uuid, current_setting('teste.grupo')::uuid,
    'Com validade', current_setting('teste.unidade')::bigint, false, false);
  UPDATE public.itens SET data_validade = data_validade WHERE id = current_setting('teste.compra')::uuid;
  IF (SELECT data_validade FROM public.itens WHERE id = current_setting('teste.compra')::uuid) IS NULL THEN
    RAISE EXCEPTION 'Data anterior foi perdida ao desativar o controle.';
  END IF;
  BEGIN
    UPDATE public.itens SET data_validade = data_validade + 1 WHERE id = current_setting('teste.compra')::uuid;
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%não permite controle de validade%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Data alterada com controle desativado.'; END IF;
END
$test$;
RESET ROLE;
DELETE FROM public.notificacoes
WHERE user_id = current_setting('teste.usuario')::uuid
  AND metadata->>'item_id' = current_setting('teste.compra');
SELECT public.processar_validade_itens();
DO $test$
BEGIN
  IF EXISTS (SELECT 1 FROM public.notificacoes
    WHERE user_id = current_setting('teste.usuario')::uuid
      AND metadata->>'item_id' = current_setting('teste.compra')) THEN
    RAISE EXCEPTION 'Notificação gerada com controle de validade desativado.';
  END IF;
END
$test$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', current_setting('teste.outro'), true);
DO $test$
DECLARE rejeitado boolean := false;
BEGIN
  BEGIN
    PERFORM public.salvar_item_catalogo_com_grandeza(
      current_setting('teste.catalogo')::uuid, current_setting('teste.grupo')::uuid,
      'Outro', current_setting('teste.unidade')::bigint, true, true);
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Outro usuário conseguiu alterar o item.'; END IF;
END
$test$;

ROLLBACK;
