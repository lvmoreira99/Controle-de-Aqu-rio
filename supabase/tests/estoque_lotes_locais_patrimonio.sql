-- Execute com permissão para criar usuários temporários. Todos os dados são revertidos.
BEGIN;

DO $setup$
DECLARE
  u uuid := gen_random_uuid();
  outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u, 'estoque-' || u::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Estoque')),
    (outro, 'estoque-' || outro::text || '@example.invalid', jsonb_build_object('full_name', 'Outro Usuário'));
  UPDATE public.profiles SET telefone = '11999999999' WHERE id IN (u, outro);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('teste.outro_usuario', outro::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  local_principal uuid;
  local_secundario uuid;
  item_patrimonio uuid;
  unidade_1 uuid;
  unidade_2 uuid;
  item_novo uuid;
  item_consumivel uuid;
  lote_vencido uuid;
  lote_valido uuid;
  total numeric;
  rejeitado boolean;
BEGIN
  local_principal := public.criar_local_estoque('Estoque principal');
  local_secundario := public.criar_local_estoque('Armário de manutenção');

  INSERT INTO public.itens (subcategoria_item, categoria, natureza_estoque, quantidade_atual, unidade_medida)
  VALUES ('Bomba patrimonial', 'equipamento', 'fixo', 2, 'un')
  RETURNING id INTO item_patrimonio;
  INSERT INTO public.itens_unidades (item_id, identificacao, local_id)
  VALUES (item_patrimonio, 'Bomba 1', local_principal) RETURNING id INTO unidade_1;
  INSERT INTO public.itens_unidades (item_id, identificacao, local_id)
  VALUES (item_patrimonio, 'Bomba 2', local_principal) RETURNING id INTO unidade_2;
  SELECT quantidade_atual INTO total FROM public.itens WHERE id = item_patrimonio;
  IF total <> 2 OR (SELECT sum(quantidade) FROM public.itens_estoque_saldos WHERE item_id = item_patrimonio) <> 2
      OR EXISTS (SELECT 1 FROM public.itens_estoque_saldos WHERE item_id = item_patrimonio AND unidade_id IS NULL AND quantidade <> 0) THEN
    RAISE EXCEPTION 'Conversão de unidades patrimoniais duplicou ou alterou o saldo';
  END IF;
  IF (SELECT count(*) FROM public.itens_estoque_movimentos
      WHERE item_id = item_patrimonio AND tipo IN ('patrimonio_entrada', 'patrimonio_saida')) <> 4 THEN
    RAISE EXCEPTION 'Conversão patrimonial não registrou as saídas e entradas correspondentes';
  END IF;

  UPDATE public.itens_unidades SET status = 'descartado' WHERE id = unidade_1;
  IF (SELECT quantidade_atual FROM public.itens WHERE id = item_patrimonio) <> 1 THEN
    RAISE EXCEPTION 'Descarte patrimonial não reduziu o saldo';
  END IF;
  UPDATE public.itens_unidades SET status = 'ativo' WHERE id = unidade_1;
  UPDATE public.itens_unidades SET local_id = local_secundario WHERE id = unidade_1;
  IF (SELECT quantidade_atual FROM public.itens WHERE id = item_patrimonio) <> 2
      OR NOT EXISTS (SELECT 1 FROM public.itens_estoque_saldos WHERE unidade_id = unidade_1 AND local_id = local_secundario AND quantidade = 1)
      OR NOT EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE item_id = item_patrimonio AND unidade_id = unidade_1
        AND tipo = 'transferencia' AND local_origem_id = local_principal AND local_destino_id = local_secundario) THEN
    RAISE EXCEPTION 'Reativação ou transferência patrimonial inconsistente';
  END IF;
  IF (SELECT count(*) FROM public.itens_estoque_movimentos
      WHERE item_id = item_patrimonio AND tipo = 'transferencia' AND unidade_id = unidade_1
        AND local_origem_id = local_principal AND local_destino_id = local_secundario) <> 1 THEN
    RAISE EXCEPTION 'Uma transferência patrimonial gerou registros duplicados';
  END IF;

  INSERT INTO public.itens (subcategoria_item, categoria, natureza_estoque, quantidade_atual, unidade_medida)
  VALUES ('Unidade nova', 'equipamento', 'fixo', 0, 'un')
  RETURNING id INTO item_novo;
  INSERT INTO public.itens_unidades (item_id, identificacao, local_id)
  VALUES (item_novo, 'Nova 1', local_principal) RETURNING id INTO unidade_2;
  IF (SELECT quantidade_atual FROM public.itens WHERE id = item_novo) <> 1 THEN
    RAISE EXCEPTION 'Nova unidade patrimonial não foi adicionada ao saldo';
  END IF;

  INSERT INTO public.itens (subcategoria_item, categoria, natureza_estoque, quantidade_atual, unidade_medida)
  VALUES ('Ração teste', 'consumivel', 'consumivel', 0, 'g')
  RETURNING id INTO item_consumivel;
  lote_vencido := public.registrar_entrada_estoque(
    item_consumivel, 5, 25, current_date - 10, 'Fornecedor', 'Lote vencido',
    local_principal, true, 'VENCIDO', current_date - 100, current_date - 90, current_date - 1
  );
  lote_valido := public.registrar_entrada_estoque(
    item_consumivel, 3, 18, current_date, 'Fornecedor', 'Lote válido',
    local_principal, true, 'VALIDO', current_date - 2, current_date - 1, current_date + 30
  );
  PERFORM public.mover_estoque_item(
    item_consumivel, 'transferencia', 2, local_principal, local_secundario, lote_valido,
    NULL, NULL, NULL, 'Transferência de lote'
  );
  IF (SELECT quantidade_atual FROM public.itens WHERE id = item_consumivel) <> 8 THEN
    RAISE EXCEPTION 'Transferência alterou indevidamente o saldo total';
  END IF;

  rejeitado := false;
  BEGIN
    PERFORM public.mover_estoque_item(
      item_consumivel, 'consumo', 4, local_principal, NULL, NULL,
      NULL, NULL, NULL, 'Consumo com lote expirado'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'ITEM_VENCIDO:%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado OR (SELECT quantidade_atual FROM public.itens WHERE id = item_consumivel) <> 8 THEN
    RAISE EXCEPTION 'Consumo automático não alertou ou alterou o saldo antes da confirmação';
  END IF;

  PERFORM public.mover_estoque_item(
    item_consumivel, 'consumo', 4, local_principal, NULL, NULL,
    NULL, NULL, NULL, 'Consumo confirmado', true
  );
  IF (SELECT quantidade_atual FROM public.itens WHERE id = item_consumivel) <> 4
      OR (SELECT quantidade FROM public.itens_estoque_saldos WHERE item_id = item_consumivel AND lote_id = lote_vencido AND local_id = local_principal) <> 1
      OR (SELECT quantidade FROM public.itens_estoque_saldos WHERE item_id = item_consumivel AND lote_id = lote_valido AND local_id = local_principal) <> 1 THEN
    RAISE EXCEPTION 'Consumo confirmado não respeitou a ordem FEFO';
  END IF;

  PERFORM public.mover_estoque_item(
    item_consumivel, 'descarte_vencido', 1, local_principal, NULL, lote_vencido,
    NULL, NULL, NULL, 'Descarte vencido'
  );
  IF (SELECT quantidade_atual FROM public.itens WHERE id = item_consumivel) <> 3
      OR (SELECT quantidade FROM public.itens_estoque_saldos WHERE item_id = item_consumivel AND lote_id = lote_valido AND local_id = local_principal) <> 1
      OR NOT EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE item_id = item_consumivel AND tipo = 'descarte' AND lote_id = lote_vencido) THEN
    RAISE EXCEPTION 'Descarte de vencido afetou saldo válido ou não foi registrado';
  END IF;

  PERFORM public.mover_estoque_item(item_consumivel, 'devolucao', 1, NULL, local_principal, NULL,
    NULL, NULL, NULL, 'Devolução');
  IF (SELECT quantidade_atual FROM public.itens WHERE id = item_consumivel) <> 4 THEN
    RAISE EXCEPTION 'Devolução não aumentou o saldo';
  END IF;

  rejeitado := false;
  BEGIN
    UPDATE public.itens SET quantidade_atual = 99 WHERE id = item_consumivel;
  EXCEPTION WHEN raise_exception THEN rejeitado := true;
  END;
  IF NOT rejeitado OR (SELECT quantidade_atual FROM public.itens WHERE id = item_consumivel) <> 4 THEN
    RAISE EXCEPTION 'Edição direta do saldo agregado foi permitida';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.outro_usuario'), true);
  IF EXISTS (SELECT 1 FROM public.itens_estoque_locais WHERE id = local_principal)
      OR EXISTS (SELECT 1 FROM public.itens_estoque_lotes WHERE item_id = item_consumivel)
      OR EXISTS (SELECT 1 FROM public.itens_estoque_saldos WHERE item_id = item_consumivel) THEN
    RAISE EXCEPTION 'Estoque de outro usuário está visível';
  END IF;
  rejeitado := false;
  BEGIN
    PERFORM public.mover_estoque_item(item_consumivel, 'consumo', 1, local_principal);
  EXCEPTION WHEN raise_exception THEN rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Movimentação de item alheio foi permitida'; END IF;
END
$test$;

RESET ROLE;
ROLLBACK;
