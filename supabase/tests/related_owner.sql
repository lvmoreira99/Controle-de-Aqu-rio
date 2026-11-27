-- Run in a Supabase SQL editor with permissions to insert temporary auth users.
-- The transaction is rolled back; no test records are retained.
BEGIN;

DO $test$
DECLARE
  u uuid := gen_random_uuid();
  other_user uuid := gen_random_uuid();
  aquarium uuid;
  other_aquarium uuid;
  item uuid;
  other_item uuid;
  routine uuid;
  other_routine uuid;
  rejected boolean;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u, 'teste-' || u::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Um', 'phone', '21999999999')),
    (other_user, 'teste-' || other_user::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Dois', 'phone', '21999999999'));

  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  INSERT INTO public.aquarios (user_id, nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES (u, 'Teste Dono', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO aquarium;
  INSERT INTO public.itens (user_id, aquario_id, subcategoria_item, categoria, natureza_estoque)
  VALUES (u, aquarium, 'Teste Item', 'consumivel', 'consumivel') RETURNING id INTO item;
  INSERT INTO public.cronogramas_manutencao (user_id, aquario_id, titulo, frequencia_dias, proxima_execucao)
  VALUES (u, aquarium, 'Teste Rotina', 7, current_date) RETURNING id INTO routine;
  INSERT INTO public.itens_historico_compras (user_id, item_id, quantidade_comprada, valor_pago) VALUES (u, item, 1, 1);
  INSERT INTO public.aquario_galeria (user_id, aquario_id, foto_url, storage_path) VALUES (u, aquarium, 'teste', 'teste');
  INSERT INTO public.fauna (user_id, aquario_id, nome_popular, quantidade) VALUES (u, aquarium, 'Teste', 1);
  INSERT INTO public.parametros_agua (user_id, aquario_id, ph) VALUES (u, aquarium, 7);
  INSERT INTO public.faixas_ideais_parametros (user_id, aquario_id, parametro_chave, valor_min, valor_max) VALUES (u, aquarium, 'ph', 6, 8);
  INSERT INTO public.custos_manutencao (user_id, aquario_id, cronograma_id, descricao, valor) VALUES (u, aquarium, routine, 'Teste', 1);

  PERFORM set_config('request.jwt.claim.sub', other_user::text, true);
  INSERT INTO public.aquarios (user_id, nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES (other_user, 'Teste Outro', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO other_aquarium;
  INSERT INTO public.itens (user_id, aquario_id, subcategoria_item, categoria, natureza_estoque)
  VALUES (other_user, other_aquarium, 'Outro Item', 'consumivel', 'consumivel') RETURNING id INTO other_item;
  INSERT INTO public.cronogramas_manutencao (user_id, aquario_id, titulo, frequencia_dias, proxima_execucao)
  VALUES (other_user, other_aquarium, 'Outra Rotina', 7, current_date) RETURNING id INTO other_routine;

  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  rejected := false;
  BEGIN
    INSERT INTO public.parametros_agua (user_id, aquario_id, ph) VALUES (u, other_aquarium, 7);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Aquário sem permissão' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Aquário alheio não foi rejeitado'; END IF;

  rejected := false;
  BEGIN
    INSERT INTO public.itens_historico_compras (user_id, item_id, quantidade_comprada, valor_pago) VALUES (u, other_item, 1, 1);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Item sem permissão' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Item alheio não foi rejeitado'; END IF;

  rejected := false;
  BEGIN
    INSERT INTO public.custos_manutencao (user_id, aquario_id, cronograma_id, descricao, valor)
    VALUES (u, aquarium, other_routine, 'Inválido', 1);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Cronograma sem permissão' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Cronograma alheio não foi rejeitado'; END IF;
END
$test$;

ROLLBACK;
