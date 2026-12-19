-- Executar somente em banco local de teste com as migrations aplicadas.
BEGIN;

CREATE FUNCTION pg_temp.bloquear_exclusao_aquario_teste()
RETURNS trigger LANGUAGE plpgsql AS $function$
BEGIN
  IF OLD.id::text = current_setting('teste.exclusao_bloqueada', true) THEN
    RAISE EXCEPTION 'Exclusão bloqueada pelo teste.';
  END IF;
  RETURN OLD;
END
$function$;
CREATE TRIGGER teste_bloquear_exclusao_aquario BEFORE DELETE ON public.aquarios
  FOR EACH ROW EXECUTE FUNCTION pg_temp.bloquear_exclusao_aquario_teste();

DO $setup$
DECLARE u uuid := gen_random_uuid(); outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'exclusao-aquario-' || u::text || '@example.invalid', '{"full_name":"Teste"}'),
    (outro, 'exclusao-aquario-' || outro::text || '@example.invalid', '{"full_name":"Outro"}');
  UPDATE public.profiles SET telefone = '11999999999' WHERE id IN (u, outro);
  PERFORM set_config('teste.usuario', u::text, true);
  PERFORM set_config('teste.outro', outro::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  u uuid := current_setting('teste.usuario')::uuid;
  origem uuid; destino uuid; sem_destino uuid; alheio uuid;
  catalogo_energia uuid; catalogo_comum uuid; dados jsonb;
  energetico_migrar uuid; comum_migrar uuid; energetico_desvincular uuid; comum_desvincular uuid;
  fauna_migrar uuid; fauna_desvincular uuid; rejeitado boolean;
BEGIN
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Origem', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO origem;
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Destino', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO destino;
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Sem destino', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO sem_destino;
  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.outro'), true);
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Alheio', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO alheio;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);

  SELECT id INTO catalogo_energia FROM public.catalogo_itens WHERE user_id = u ORDER BY id LIMIT 1;
  SELECT id INTO catalogo_comum FROM public.catalogo_itens
    WHERE user_id = u AND id <> catalogo_energia ORDER BY id LIMIT 1;
  PERFORM public.salvar_item_catalogo_com_grandeza(c.id, c.grupo_id, c.nome,
    c.id_grandeza, c.tem_validade, true) FROM public.catalogo_itens c WHERE c.id = catalogo_energia;
  PERFORM public.salvar_item_catalogo_com_grandeza(c.id, c.grupo_id, c.nome,
    c.id_grandeza, c.tem_validade, false) FROM public.catalogo_itens c WHERE c.id = catalogo_comum;

  SELECT jsonb_build_object('grupo_catalogo_id', c.grupo_id, 'item_catalogo_id', c.id,
    'quantidade_compra', 4, 'custo_aquisicao', 120, 'custo_unitario', 30,
    'data_compra', '2023-01-30', 'potencia_watts', 20, 'horas_uso_dia', 8)
  INTO dados FROM public.catalogo_itens c WHERE c.id = catalogo_energia;
  energetico_migrar := public.salvar_item_compra(dados, ARRAY[origem, origem, destino, NULL::uuid]);
  energetico_desvincular := public.salvar_item_compra(dados, ARRAY[sem_destino, destino, NULL::uuid, sem_destino]);

  SELECT jsonb_build_object('grupo_catalogo_id', c.grupo_id, 'item_catalogo_id', c.id,
    'quantidade_compra', 1.5, 'custo_aquisicao', 45, 'custo_unitario', 30,
    'data_compra', '2023-01-30')
  INTO dados FROM public.catalogo_itens c WHERE c.id = catalogo_comum;
  comum_migrar := public.salvar_item_compra(dados || jsonb_build_object('aquario_id', origem), NULL);
  comum_desvincular := public.salvar_item_compra(dados || jsonb_build_object('aquario_id', sem_destino), NULL);
  fauna_migrar := public.fauna_adicionar_entrada(NULL, origem, 'Peixe migrar', NULL, 'peixe', 2, 0, 0, 'doacao', current_date, NULL, NULL);
  fauna_desvincular := public.fauna_adicionar_entrada(NULL, sem_destino, 'Peixe sem destino', NULL, 'peixe', 3, 0, 0, 'doacao', current_date, NULL, NULL);

  rejeitado := false;
  BEGIN PERFORM public.excluir_aquario(origem, alheio);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Aquário de destino inválido.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Destino de outro usuário foi aceito.'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.excluir_aquario(origem, origem);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Aquário de destino inválido.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'O próprio aquário foi aceito como destino.'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.excluir_aquario(alheio, destino);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Aquário não encontrado ou sem permissão.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Aquário de outro usuário foi excluído.'; END IF;

  PERFORM set_config('teste.exclusao_bloqueada', origem::text, true);
  rejeitado := false;
  BEGIN PERFORM public.excluir_aquario(origem, destino);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Exclusão bloqueada pelo teste.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado
    OR NOT EXISTS (SELECT 1 FROM public.aquarios WHERE id = origem)
    OR NOT EXISTS (SELECT 1 FROM public.itens WHERE id = comum_migrar AND aquario_id = origem)
    OR (SELECT count(*) FROM public.itens_energia_aquarios
      WHERE item_id = energetico_migrar AND aquario_id = origem AND posicao IN (1, 2)) <> 2
    OR NOT EXISTS (SELECT 1 FROM public.fauna_saldos WHERE grupo_id = fauna_migrar AND aquario_id = origem AND quantidade = 2)
    OR EXISTS (SELECT 1 FROM public.fauna_movimentos
      WHERE grupo_id = fauna_migrar AND tipo = 'transferencia' AND motivo = 'Exclusão de aquário') THEN
    RAISE EXCEPTION 'Falha ao excluir não reverteu fauna, compras e atribuições.';
  END IF;
  PERFORM set_config('teste.exclusao_bloqueada', '', true);

  PERFORM public.excluir_aquario(origem, destino);
  IF EXISTS (SELECT 1 FROM public.aquarios WHERE id = origem)
    OR NOT EXISTS (SELECT 1 FROM public.itens WHERE id = comum_migrar AND aquario_id = destino
      AND quantidade_compra = 1.5 AND custo_aquisicao = 45 AND data_compra = '2023-01-30')
    OR NOT EXISTS (SELECT 1 FROM public.itens WHERE id = energetico_migrar AND aquario_id IS NULL
      AND quantidade_compra = 4 AND custo_aquisicao = 120 AND potencia_watts = 20 AND horas_uso_dia = 8)
    OR (SELECT count(*) FROM public.itens_energia_aquarios WHERE item_id = energetico_migrar) <> 4
    OR (SELECT count(*) FROM public.itens_energia_aquarios
      WHERE item_id = energetico_migrar AND aquario_id = destino AND posicao IN (1, 2, 3)) <> 3
    OR NOT EXISTS (SELECT 1 FROM public.itens_energia_aquarios
      WHERE item_id = energetico_migrar AND posicao = 4 AND aquario_id IS NULL)
    OR NOT EXISTS (SELECT 1 FROM public.fauna_saldos WHERE grupo_id = fauna_migrar AND aquario_id = destino AND quantidade = 2)
    OR NOT EXISTS (SELECT 1 FROM public.fauna_movimentos
      WHERE grupo_id = fauna_migrar AND tipo = 'transferencia' AND motivo = 'Exclusão de aquário') THEN
    RAISE EXCEPTION 'Exclusão com destino não preservou compras, posições ou fauna.';
  END IF;

  PERFORM public.excluir_aquario(sem_destino, NULL);
  IF EXISTS (SELECT 1 FROM public.aquarios WHERE id = sem_destino)
    OR NOT EXISTS (SELECT 1 FROM public.itens WHERE id = comum_desvincular AND aquario_id IS NULL
      AND quantidade_compra = 1.5 AND custo_aquisicao = 45 AND data_compra = '2023-01-30')
    OR NOT EXISTS (SELECT 1 FROM public.itens WHERE id = energetico_desvincular AND aquario_id IS NULL
      AND quantidade_compra = 4 AND custo_aquisicao = 120 AND potencia_watts = 20 AND horas_uso_dia = 8)
    OR (SELECT count(*) FROM public.itens_energia_aquarios WHERE item_id = energetico_desvincular) <> 4
    OR (SELECT count(*) FROM public.itens_energia_aquarios
      WHERE item_id = energetico_desvincular AND aquario_id IS NULL AND posicao IN (1, 3, 4)) <> 3
    OR NOT EXISTS (SELECT 1 FROM public.itens_energia_aquarios
      WHERE item_id = energetico_desvincular AND posicao = 2 AND aquario_id = destino)
    OR EXISTS (SELECT 1 FROM public.fauna_saldos WHERE grupo_id = fauna_desvincular AND quantidade > 0)
    OR NOT EXISTS (SELECT 1 FROM public.fauna_movimentos
      WHERE grupo_id = fauna_desvincular AND tipo = 'baixa' AND status = 'excluido'
        AND quantidade = 3 AND motivo = 'Exclusão de aquário') THEN
    RAISE EXCEPTION 'Exclusão sem destino não preservou compras, posições ou fauna.';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.outro'), true);
  IF NOT EXISTS (SELECT 1 FROM public.aquarios WHERE id = alheio) THEN
    RAISE EXCEPTION 'Aquário de outro usuário foi alterado.';
  END IF;
END
$test$;
RESET ROLE;
ROLLBACK;
