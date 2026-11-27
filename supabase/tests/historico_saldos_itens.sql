-- Execute com permissão para criar usuários temporários. Todos os dados são revertidos.
BEGIN;

DO $setup$
DECLARE
  u uuid := gen_random_uuid();
  outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u, 'teste-' || u::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Um', 'phone', '21999999999')),
    (outro, 'teste-' || outro::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Dois', 'phone', '21999999999'));
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('teste.outro_usuario', outro::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  item uuid;
  local_id uuid;
  saldo numeric;
  rejeitado boolean;
BEGIN
  INSERT INTO public.itens (subcategoria_item, categoria, natureza_estoque, quantidade_atual, unidade_medida)
  VALUES ('Teste', 'consumivel', 'consumivel', 5, 'ml') RETURNING id INTO item;
  IF NOT EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE item_id = item AND tipo = 'saldo_inicial' AND saldo_posterior = 5) THEN
    RAISE EXCEPTION 'Saldo inicial não registrado';
  END IF;
  PERFORM public.registrar_reposicao_item(item, 3, 10, '2026-01-02', 'Fornecedor teste', 'Compra teste');
  PERFORM public.dar_baixa_consumivel(item, 2);
  SELECT id INTO local_id FROM public.itens_estoque_locais WHERE user_id = auth.uid() AND nome = 'Estoque principal';
  PERFORM public.mover_estoque_item(item, 'ajuste_negativo', 2, local_id, NULL, NULL, NULL, NULL, NULL, 'Ajuste de teste');
  IF (SELECT count(*) FROM public.itens_estoque_movimentos WHERE item_id = item) <> 4
    OR NOT EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE item_id = item AND tipo = 'entrada' AND quantidade = 3 AND custo = 10 AND fornecedor = 'Fornecedor teste')
    OR NOT EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE item_id = item AND tipo = 'consumo' AND quantidade = 2 AND saldo_anterior = 8 AND saldo_posterior = 6)
    OR NOT EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE item_id = item AND tipo = 'ajuste_negativo' AND quantidade = 2 AND saldo_posterior = 4) THEN
    RAISE EXCEPTION 'Movimentações inconsistentes';
  END IF;

  rejeitado := false;
  BEGIN
    UPDATE public.itens SET unidade_medida = 'L' WHERE id = item;
  EXCEPTION WHEN raise_exception THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Mudança de unidade com saldo foi permitida'; END IF;
  rejeitado := false;
  BEGIN
    PERFORM public.dar_baixa_consumivel(item, 0.0001);
  EXCEPTION WHEN raise_exception THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Baixa com precisão inválida foi permitida'; END IF;
  rejeitado := false;
  BEGIN
    PERFORM public.dar_baixa_consumivel(item, 5);
  EXCEPTION WHEN raise_exception THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Baixa acima do saldo foi permitida'; END IF;
  SELECT quantidade_atual INTO saldo FROM public.itens WHERE id = item;
  IF saldo <> 4 OR (SELECT count(*) FROM public.itens_estoque_movimentos WHERE item_id = item) <> 4 THEN
    RAISE EXCEPTION 'Baixa rejeitada alterou o saldo ou histórico';
  END IF;
  rejeitado := false;
  BEGIN
    DELETE FROM public.itens_estoque_movimentos WHERE item_id = item;
  EXCEPTION WHEN insufficient_privilege THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Exclusão direta de movimentos foi permitida'; END IF;

  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.outro_usuario'), true);
  IF EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE item_id = item) THEN
    RAISE EXCEPTION 'Histórico visível a outro usuário';
  END IF;
END
$test$;
RESET ROLE;
ROLLBACK;
