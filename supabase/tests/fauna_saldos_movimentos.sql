-- Os usuários e dados de teste são criados e revertidos na mesma transação.
BEGIN;

DO $setup$
DECLARE u uuid := gen_random_uuid(); outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u, 'fauna-' || u::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Fauna')),
    (outro, 'fauna-' || outro::text || '@example.invalid', jsonb_build_object('full_name', 'Outro Usuário'));
  UPDATE public.profiles SET telefone = '11999999999' WHERE id IN (u, outro);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('teste.fauna_outro', outro::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  a uuid; b uuid; outro_a uuid; g uuid; outro_g uuid; entrada uuid; nova_entrada uuid;
  rejeitado boolean; u uuid := auth.uid();
BEGIN
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Origem teste', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO a;
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Destino teste', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO b;
  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.fauna_outro'), true);
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Aquário alheio', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO outro_a;
  outro_g := public.fauna_adicionar_entrada(NULL, outro_a, 'Outro', NULL, 'peixe', 1, 0, 0, 'doacao', current_date, NULL, NULL);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);

  g := public.fauna_adicionar_entrada(NULL, a, 'Lambari teste', NULL, 'peixe', 3, 10, 30, 'compra', current_date, NULL, NULL);
  IF public.fauna_adicionar_entrada(NULL, a, ' lambari  teste ', NULL, 'peixe', 2, 10, 20, 'compra', current_date, NULL, NULL) <> g THEN
    RAISE EXCEPTION 'Entradas equivalentes não foram agrupadas';
  END IF;
  SELECT id INTO entrada FROM public.fauna_entradas WHERE grupo_id = g AND quantidade = 3;
  IF (SELECT quantidade FROM public.fauna_saldos WHERE grupo_id = g AND aquario_id = a) <> 5 THEN
    RAISE EXCEPTION 'Entradas não somaram ao saldo';
  END IF;
  PERFORM public.fauna_movimentar(g, a, b, 4, NULL, current_date, NULL);
  IF (SELECT sum(quantidade) FROM public.fauna_saldos WHERE grupo_id = g) <> 5 OR
     (SELECT quantidade FROM public.fauna_saldos WHERE grupo_id = g AND aquario_id = b) <> 4 THEN
    RAISE EXCEPTION 'Transferência não preservou o saldo total';
  END IF;
  PERFORM public.fauna_movimentar(g, b, NULL, 2, 'morto', current_date, 'Teste de baixa');
  IF (SELECT sum(quantidade) FROM public.fauna_saldos WHERE grupo_id = g) <> 3 OR
    NOT EXISTS (SELECT 1 FROM public.fauna_movimentos WHERE grupo_id = g AND tipo = 'baixa' AND quantidade = 2 AND status = 'morto' AND motivo = 'Teste de baixa') THEN
    RAISE EXCEPTION 'Baixa ou histórico incorreto';
  END IF;
  rejeitado := false;
  BEGIN PERFORM public.fauna_movimentar(g, b, a, 3, NULL, current_date, NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Saldo insuficiente no aquário de origem.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado OR (SELECT sum(quantidade) FROM public.fauna_saldos WHERE grupo_id = g) <> 3 THEN
    RAISE EXCEPTION 'Saldo insuficiente não foi rejeitado atomicamente';
  END IF;
  rejeitado := false;
  BEGIN PERFORM public.fauna_movimentar(g, a, outro_a, 1, NULL, current_date, NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Aquário de destino inválido.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Destino de outro usuário foi aceito'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.fauna_movimentar(outro_g, outro_a, a, 1, NULL, current_date, NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Item não encontrado ou sem permissão.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado OR EXISTS (SELECT 1 FROM public.fauna_grupos WHERE id = outro_g) THEN
    RAISE EXCEPTION 'Isolamento de usuários falhou';
  END IF;
  rejeitado := false;
  BEGIN
    UPDATE public.fauna_saldos SET quantidade = 999 WHERE grupo_id = g;
  EXCEPTION WHEN insufficient_privilege THEN rejeitado := true;
  END;
  IF NOT rejeitado OR (SELECT sum(quantidade) FROM public.fauna_saldos WHERE grupo_id = g) <> 3 THEN
    RAISE EXCEPTION 'Alteração direta do saldo não foi bloqueada';
  END IF;
  rejeitado := false;
  BEGIN PERFORM public.fauna_editar_entrada(entrada, 4, 10, 40, current_date, 'compra', NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'Não é possível alterar a quantidade%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Quantidade movimentada não foi protegida'; END IF;
  PERFORM public.fauna_editar_entrada(entrada, 3, 12, 36, current_date - 1, 'compra', 'Correção');
  rejeitado := false;
  BEGIN PERFORM public.fauna_excluir_entrada(entrada);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'Não é possível excluir uma entrada%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Entrada movimentada foi excluída'; END IF;
  PERFORM public.fauna_adicionar_entrada(g, a, NULL, NULL, NULL, 2, 5, 10, 'compra', current_date, NULL, NULL);
  SELECT id INTO nova_entrada FROM public.fauna_entradas WHERE grupo_id = g AND NOT movimentada;
  PERFORM public.fauna_excluir_entrada(nova_entrada);
  IF (SELECT sum(quantidade) FROM public.fauna_saldos WHERE grupo_id = g) <> 3 THEN
    RAISE EXCEPTION 'Exclusão de entrada não corrigiu o saldo';
  END IF;
  PERFORM public.excluir_aquario(b, a);
  IF (SELECT quantidade FROM public.fauna_saldos WHERE grupo_id = g AND aquario_id = a) <> 3 OR
    NOT EXISTS (SELECT 1 FROM public.fauna_movimentos WHERE grupo_id = g AND tipo = 'transferencia' AND motivo = 'Exclusão de aquário') THEN
    RAISE EXCEPTION 'Migração de fauna ao excluir aquário falhou';
  END IF;
  PERFORM public.fauna_excluir_grupo(g);
  IF EXISTS (SELECT 1 FROM public.fauna_saldos WHERE grupo_id = g) OR
    EXISTS (SELECT 1 FROM public.fauna_entradas WHERE grupo_id = g) OR
    EXISTS (SELECT 1 FROM public.fauna_movimentos WHERE grupo_id = g) THEN
    RAISE EXCEPTION 'Exclusão do item deixou registros vinculados';
  END IF;
END
$test$;
RESET ROLE;

DO $legacy_setup$
DECLARE a uuid; b uuid; g uuid; f uuid;
BEGIN
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Origem legado', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO a;
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Destino legado', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO b;
  g := public.fauna_adicionar_entrada(NULL, a, 'Legado teste', NULL, 'peixe', 2, 0, 0, 'compra', current_date, NULL, NULL);
  INSERT INTO public.fauna (aquario_id, grupo_id, nome_popular, categoria_fauna, quantidade)
  VALUES (a, g, 'Legado teste', 'peixe', 2) RETURNING id INTO f;
  INSERT INTO public.fauna_movimentacoes_log (fauna_id, quantidade_movimentada, tipo_evento)
  VALUES (f, 2, 'criacao');
  PERFORM set_config('teste.fauna_legado_origem', a::text, true);
  PERFORM set_config('teste.fauna_legado_destino', b::text, true);
  PERFORM set_config('teste.fauna_legado_registro', f::text, true);
  PERFORM set_config('teste.fauna_legado_grupo', g::text, true);
END
$legacy_setup$;
SET LOCAL ROLE authenticated;
DO $legacy_test$
DECLARE
  a uuid := current_setting('teste.fauna_legado_origem')::uuid;
  b uuid := current_setting('teste.fauna_legado_destino')::uuid;
  f uuid := current_setting('teste.fauna_legado_registro')::uuid;
  g uuid := current_setting('teste.fauna_legado_grupo')::uuid;
BEGIN
  PERFORM public.excluir_aquario(a, b);
  IF NOT EXISTS (SELECT 1 FROM public.fauna WHERE id = f AND aquario_id = b)
    OR (SELECT count(*) FROM public.fauna_movimentacoes_log WHERE fauna_id = f) <> 1
    OR (SELECT count(*) FROM public.fauna_movimentos WHERE grupo_id = g AND tipo = 'transferencia') <> 1 THEN
    RAISE EXCEPTION 'Migração de legado gerou log duplicado ou perdeu o registro';
  END IF;
  PERFORM public.fauna_excluir_grupo(g);
  IF EXISTS (SELECT 1 FROM public.fauna WHERE id = f)
    OR EXISTS (SELECT 1 FROM public.fauna_movimentacoes_log WHERE fauna_id = f) THEN
    RAISE EXCEPTION 'Exclusão do item deixou registros legados vinculados';
  END IF;
END
$legacy_test$;
RESET ROLE;
ROLLBACK;
