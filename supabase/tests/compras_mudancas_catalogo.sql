-- Executar somente em banco local de teste com as migrations aplicadas.
BEGIN;

DO $setup$
DECLARE
  u uuid := gen_random_uuid(); grupo uuid; energia uuid; comum uuid; diferente uuid;
  unidade bigint; outra_unidade bigint; legado uuid; a uuid; b uuid;
BEGIN
  IF to_regclass('public.itens_historico_compras') IS NOT NULL OR EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'itens' AND column_name = 'categoria'
  ) THEN RAISE EXCEPTION 'Tabela de histórico ou categoria antiga ainda existe.'; END IF;
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'compra-catalogo-' || u::text || '@example.invalid', '{"full_name":"Teste"}');
  UPDATE public.profiles SET telefone = '11999999999' WHERE id = u;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  SELECT id INTO unidade FROM public.grandezas WHERE sigla = 'UN' AND ativo;
  SELECT id INTO outra_unidade FROM public.grandezas WHERE sigla = 'KG' AND ativo;
  IF unidade IS NULL OR outra_unidade IS NULL THEN RAISE EXCEPTION 'Grandezas de teste indisponíveis.'; END IF;
  grupo := public.criar_grupo_catalogo_com_grandeza('Mudanças teste', 'Inicial', false, unidade);
  energia := public.salvar_item_catalogo_com_grandeza(NULL, grupo, 'Energético', unidade, false, true);
  comum := public.salvar_item_catalogo_com_grandeza(NULL, grupo, 'Comum', unidade, false, false);
  diferente := public.salvar_item_catalogo_com_grandeza(NULL, grupo, 'Outra unidade', outra_unidade, false, false);
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('A', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO a;
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('B', 'doce_comunitario', 'doce', 30, 30, 30, 'Canister') RETURNING id INTO b;
  INSERT INTO public.itens (user_id, grupo_catalogo_id, item_catalogo_id, quantidade_compra, unidade_medida)
  VALUES (u, grupo, energia, 0, 'un') RETURNING id INTO legado;
  PERFORM set_config('teste.usuario', u::text, true);
  PERFORM set_config('teste.grupo', grupo::text, true);
  PERFORM set_config('teste.energia', energia::text, true);
  PERFORM set_config('teste.comum', comum::text, true);
  PERFORM set_config('teste.diferente', diferente::text, true);
  PERFORM set_config('teste.legado', legado::text, true);
  PERFORM set_config('teste.a', a::text, true);
  PERFORM set_config('teste.b', b::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  grupo uuid := current_setting('teste.grupo')::uuid;
  energia uuid := current_setting('teste.energia')::uuid;
  comum uuid := current_setting('teste.comum')::uuid;
  diferente uuid := current_setting('teste.diferente')::uuid;
  legado uuid := current_setting('teste.legado')::uuid;
  a uuid := current_setting('teste.a')::uuid;
  b uuid := current_setting('teste.b')::uuid;
  dados jsonb; compra uuid; sem_vinculo uuid; fornecedor uuid; custo uuid;
  rejeitado boolean;
BEGIN
  dados := jsonb_build_object('grupo_catalogo_id', grupo, 'item_catalogo_id', comum, 'quantidade_compra', 0);
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(dados, NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Quantidade da compra inválida.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Compra nova sem energia com quantidade zero foi aceita.'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(dados || '{"quantidade_compra":-1}', NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Quantidade da compra inválida.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Compra nova com quantidade negativa foi aceita.'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(dados || '{"quantidade_compra":0.0004}', NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Quantidade da compra inválida.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Quantidade arredondada a zero foi aceita.'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(dados || jsonb_build_object('item_catalogo_id', energia), ARRAY[]::uuid[]);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Quantidade da compra inválida.' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Compra energética nova com quantidade zero foi aceita.'; END IF;

  PERFORM public.salvar_item_compra(jsonb_build_object('id', legado, 'observacoes', 'Editado'), ARRAY[]::uuid[]);
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = legado AND quantidade_compra = 0 AND observacoes = 'Editado')
    THEN RAISE EXCEPTION 'Edição de quantidade zero legada foi recusada.'; END IF;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', legado, 'item_catalogo_id', comum), NULL);
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = legado AND item_catalogo_id = comum
      AND quantidade_compra = 0 AND unidade_medida = 'un') THEN
    RAISE EXCEPTION 'Troca com unidade equivalente em caixa diferente não preservou o legado.';
  END IF;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', legado, 'observacoes', 'Editado sem energia'), NULL);
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = legado AND quantidade_compra = 0
      AND observacoes = 'Editado sem energia') THEN
    RAISE EXCEPTION 'Edição de compra legada sem energia com quantidade zero foi recusada.';
  END IF;

  dados := jsonb_build_object('grupo_catalogo_id', grupo, 'item_catalogo_id', energia,
    'quantidade_compra', 2, 'potencia_watts', 20, 'horas_uso_dia', 8, 'custo_aquisicao', 50);
  compra := public.salvar_item_compra(dados, ARRAY[a, NULL::uuid]);
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'item_catalogo_id', comum), NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%atribuições de aquário diferentes%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado OR NOT EXISTS (SELECT 1 FROM public.itens WHERE id = compra AND item_catalogo_id = energia)
    OR (SELECT count(*) FROM public.itens_energia_aquarios WHERE item_id = compra) <> 2
    OR NOT EXISTS (SELECT 1 FROM public.itens_energia_aquarios WHERE item_id = compra AND posicao = 1 AND aquario_id = a)
    OR NOT EXISTS (SELECT 1 FROM public.itens_energia_aquarios WHERE item_id = compra AND posicao = 2 AND aquario_id IS NULL) THEN
    RAISE EXCEPTION 'Atribuições mistas com posição vazia foram perdidas.';
  END IF;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra), ARRAY[a, b]);
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'item_catalogo_id', comum), NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%atribuições de aquário diferentes%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Atribuições de aquários diferentes foram descartadas.'; END IF;
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'item_catalogo_id', diferente), NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%unidade da compra difere%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado OR (SELECT item_catalogo_id FROM public.itens WHERE id = compra) <> energia THEN
    RAISE EXCEPTION 'Troca de grandeza incompatível foi aceita.';
  END IF;

  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra), ARRAY[a, a]);
  rejeitado := false;
  BEGIN PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'item_catalogo_id', comum, 'aquario_id', b), NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%Preserve o aquário%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Troca alterou aquário uniforme sem preservá-lo.'; END IF;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'item_catalogo_id', comum), NULL);
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = compra AND item_catalogo_id = comum
      AND aquario_id = a AND quantidade_compra = 2 AND potencia_watts = 20 AND horas_uso_dia = 8 AND custo_aquisicao = 50)
    OR EXISTS (SELECT 1 FROM public.itens_energia_aquarios WHERE item_id = compra) THEN
    RAISE EXCEPTION 'Troca segura perdeu compra, energia ou aquário uniforme.';
  END IF;
  sem_vinculo := public.salvar_item_compra(dados, ARRAY[NULL::uuid, NULL::uuid]);
  PERFORM public.salvar_item_compra(jsonb_build_object('id', sem_vinculo, 'item_catalogo_id', comum), NULL);
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = sem_vinculo AND aquario_id IS NULL AND item_catalogo_id = comum)
    OR EXISTS (SELECT 1 FROM public.itens_energia_aquarios WHERE item_id = sem_vinculo) THEN
    RAISE EXCEPTION 'Troca segura de unidades não vinculadas falhou.';
  END IF;

  INSERT INTO public.fornecedores (nome) VALUES ('Fornecedor de teste') RETURNING id INTO fornecedor;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'fornecedor_id', fornecedor,
    'local_compra_vendedor', 'Fornecedor de teste'), NULL);
  INSERT INTO public.custos_manutencao (descricao, valor, local_compra_vendedor)
  VALUES ('Custo teste', 1, 'Fornecedor de teste') RETURNING id INTO custo;
  UPDATE public.fornecedores SET nome = 'Fornecedor atualizado' WHERE id = fornecedor;
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = compra AND local_compra_vendedor = 'Fornecedor atualizado')
    OR NOT EXISTS (SELECT 1 FROM public.custos_manutencao WHERE id = custo AND fornecedor_id = fornecedor
      AND local_compra_vendedor = 'Fornecedor atualizado') THEN
    RAISE EXCEPTION 'Sincronização de fornecedor após remover histórico falhou.';
  END IF;
  rejeitado := false;
  BEGIN PERFORM public.excluir_catalogo_item('fornecedor', fornecedor);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%está em uso%' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Fornecedor em uso foi excluído.'; END IF;
  PERFORM public.salvar_item_compra(jsonb_build_object('id', compra, 'fornecedor_id', NULL,
    'local_compra_vendedor', NULL), NULL);
  DELETE FROM public.custos_manutencao WHERE id = custo;
  PERFORM public.excluir_catalogo_item('fornecedor', fornecedor);
  IF EXISTS (SELECT 1 FROM public.fornecedores WHERE id = fornecedor) THEN
    RAISE EXCEPTION 'Fornecedor não utilizado não foi excluído.';
  END IF;
END
$test$;
RESET ROLE;
ROLLBACK;
