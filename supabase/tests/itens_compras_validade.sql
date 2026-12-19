-- Executar somente em banco local de teste com as migrations aplicadas.
BEGIN;

DO $setup$
DECLARE
  u uuid := gen_random_uuid(); outro uuid := gen_random_uuid();
  aquario uuid; aquario_outro uuid; energetico uuid; nao_energetico uuid;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'compras-' || u::text || '@example.invalid', '{"full_name":"Teste"}'),
    (outro, 'compras-' || outro::text || '@example.invalid', '{"full_name":"Outro"}');
  UPDATE public.profiles SET telefone = '11999999999' WHERE id IN (u, outro);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Teste', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO aquario;
  SELECT id INTO energetico FROM public.catalogo_itens WHERE user_id = u ORDER BY id LIMIT 1;
  SELECT id INTO nao_energetico FROM public.catalogo_itens WHERE user_id = u AND id <> energetico ORDER BY id LIMIT 1;
  UPDATE public.catalogo_itens SET usa_energia = true, tem_validade = true WHERE id = energetico;
  UPDATE public.catalogo_itens SET usa_energia = false, tem_validade = true WHERE id = nao_energetico;
  PERFORM set_config('request.jwt.claim.sub', outro::text, true);
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Outro', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO aquario_outro;
  PERFORM set_config('teste.usuario', u::text, true);
  PERFORM set_config('teste.outro', outro::text, true);
  PERFORM set_config('teste.aquario', aquario::text, true);
  PERFORM set_config('teste.aquario_outro', aquario_outro::text, true);
  PERFORM set_config('teste.energetico', energetico::text, true);
  PERFORM set_config('teste.nao_energetico', nao_energetico::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  dados jsonb; compra uuid; comum uuid; rejeitado boolean; unidade text;
  energia uuid := current_setting('teste.energetico')::uuid;
  sem_energia uuid := current_setting('teste.nao_energetico')::uuid;
  aquario uuid := current_setting('teste.aquario')::uuid;
  aquario_outro uuid := current_setting('teste.aquario_outro')::uuid;
  hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  SELECT g.sigla, jsonb_build_object('grupo_catalogo_id', c.grupo_id, 'item_catalogo_id', c.id,
    'quantidade_compra', 2, 'custo_aquisicao', 50, 'custo_unitario', 25,
    'data_compra', hoje, 'data_validade', hoje + 5, 'potencia_watts', 20, 'horas_uso_dia', 8)
  INTO unidade, dados FROM public.catalogo_itens c JOIN public.grandezas g ON g.id = c.id_grandeza
  WHERE c.id = energia;
  compra := public.salvar_item_compra(dados || jsonb_build_object('unidade_medida', unidade),
    ARRAY[aquario, NULL::uuid]);
  IF (SELECT count(*) FROM public.itens_energia_aquarios WHERE item_id = compra) <> 2
    OR (SELECT aquario_id FROM public.itens_energia_aquarios WHERE item_id = compra AND posicao = 1) <> aquario
    OR (SELECT aquario_id FROM public.itens_energia_aquarios WHERE item_id = compra AND posicao = 2) IS NOT NULL
    OR (SELECT aquario_id FROM public.itens WHERE id = compra) IS NOT NULL THEN
    RAISE EXCEPTION 'Atribuições energéticas incorretas.';
  END IF;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'quantidade_compra', 7),
    ARRAY[NULL::uuid, aquario]);
  IF (SELECT quantidade_compra FROM public.itens WHERE id = compra) <> 2
    OR (SELECT potencia_watts FROM public.itens WHERE id = compra) <> 20
    OR (SELECT horas_uso_dia FROM public.itens WHERE id = compra) <> 8
    OR (SELECT aquario_id FROM public.itens_energia_aquarios WHERE item_id = compra AND posicao = 2) <> aquario THEN
    RAISE EXCEPTION 'Edição não preservou quantidade ou energia.';
  END IF;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'unidade_medida', 'outra'),
    ARRAY[NULL::uuid, aquario]);
  IF (SELECT unidade_medida FROM public.itens WHERE id = compra) IS DISTINCT FROM unidade THEN
    RAISE EXCEPTION 'Unidade histórica da compra foi alterada.';
  END IF;
  rejeitado := false;
  BEGIN
    UPDATE public.itens_energia_aquarios SET aquario_id = NULL WHERE item_id = compra;
  EXCEPTION WHEN insufficient_privilege THEN rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Alteração direta de atribuições foi permitida.'; END IF;

  rejeitado := false;
  BEGIN
    PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'custo_aquisicao', 999),
      ARRAY[aquario_outro, NULL::uuid]);
  EXCEPTION WHEN raise_exception THEN rejeitado := true;
  END;
  IF NOT rejeitado OR (SELECT custo_aquisicao FROM public.itens WHERE id = compra) <> 50
    OR (SELECT aquario_id FROM public.itens_energia_aquarios WHERE item_id = compra AND posicao = 2) <> aquario THEN
    RAISE EXCEPTION 'Falha de propriedade não reverteu a compra e atribuições.';
  END IF;

  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(dados || '{"quantidade_compra":1.0001}', ARRAY[aquario]);
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Quantidade fracionária energética aceita.'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(dados, ARRAY[aquario]);
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Comprimento incorreto de aquários aceito.'; END IF;

  SELECT jsonb_build_object('grupo_catalogo_id', c.grupo_id, 'item_catalogo_id', c.id,
    'quantidade_compra', 1.5, 'aquario_id', aquario, 'data_validade', hoje)
  INTO dados FROM public.catalogo_itens c WHERE id = sem_energia;
  comum := public.salvar_item_compra(dados, NULL);
  IF (SELECT aquario_id FROM public.itens WHERE id = comum) <> aquario
    OR EXISTS (SELECT 1 FROM public.itens_energia_aquarios WHERE item_id = comum) THEN
    RAISE EXCEPTION 'Compra não energética incorreta.';
  END IF;
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(dados, ARRAY[aquario]);
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Atribuições indevidas aceitas.'; END IF;

  rejeitado := false;
  BEGIN
    PERFORM public.salvar_item_catalogo_com_grandeza(c.id, c.grupo_id, c.nome,
      c.id_grandeza, c.tem_validade, false) FROM public.catalogo_itens c WHERE c.id = energia;
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Desativação com aquários diferentes foi aceita.'; END IF;
  rejeitado := false;
  BEGIN
    PERFORM public.salvar_item_catalogo_com_grandeza(c.id, c.grupo_id, c.nome,
      c.id_grandeza, c.tem_validade, true) FROM public.catalogo_itens c WHERE c.id = sem_energia;
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Ativação de compra fracionária foi aceita.'; END IF;

  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra), ARRAY[aquario, aquario]);
  PERFORM public.salvar_item_catalogo_com_grandeza(c.id, c.grupo_id, c.nome,
    c.id_grandeza, c.tem_validade, false) FROM public.catalogo_itens c WHERE c.id = energia;
  IF (SELECT aquario_id FROM public.itens WHERE id = compra) IS DISTINCT FROM aquario
    OR EXISTS (SELECT 1 FROM public.itens_energia_aquarios WHERE item_id = compra)
    OR (SELECT potencia_watts FROM public.itens WHERE id = compra) <> 20 THEN
    RAISE EXCEPTION 'Desativação segura perdeu aquário ou potência.';
  END IF;
  PERFORM public.salvar_item_catalogo_com_grandeza(c.id, c.grupo_id, c.nome,
    c.id_grandeza, c.tem_validade, true) FROM public.catalogo_itens c WHERE c.id = energia;
  IF (SELECT aquario_id FROM public.itens WHERE id = compra) IS NOT NULL
    OR (SELECT count(*) FROM public.itens_energia_aquarios
        WHERE item_id = compra AND aquario_id = aquario) <> 2 THEN
    RAISE EXCEPTION 'Ativação segura não preservou aquário por unidade.';
  END IF;
  PERFORM set_config('teste.compra', compra::text, true);
  PERFORM set_config('teste.comum', comum::text, true);
END
$test$;

SELECT set_config('request.jwt.claim.sub', current_setting('teste.outro'), true);
DO $test$
DECLARE rejeitado boolean := false;
BEGIN
  IF EXISTS (SELECT 1 FROM public.itens_energia_aquarios WHERE item_id = current_setting('teste.compra')::uuid) THEN
    RAISE EXCEPTION 'Atribuições de outro usuário visíveis.';
  END IF;
  BEGIN
    PERFORM public.salvar_item_compra(jsonb_build_object('id', current_setting('teste.compra')::uuid), ARRAY[]::uuid[]);
  EXCEPTION WHEN raise_exception THEN rejeitado := true; END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Compra de outro usuário editada.'; END IF;
END
$test$;

RESET ROLE;
SELECT public.processar_validade_itens();
SELECT public.processar_validade_itens();
DO $test$
BEGIN
  IF (SELECT count(*) FROM public.notificacoes
      WHERE metadata->>'item_id' = current_setting('teste.compra') AND tipo = 'item_validade_proxima') <> 1
    OR (SELECT count(*) FROM public.notificacoes
      WHERE metadata->>'item_id' = current_setting('teste.comum') AND tipo = 'item_validade_hoje') <> 1 THEN
    RAISE EXCEPTION 'Validade ou deduplicação incorreta.';
  END IF;
END
$test$;
ROLLBACK;
