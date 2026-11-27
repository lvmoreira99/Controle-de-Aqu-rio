-- Os usuários e dados de teste são revertidos na mesma transação.
BEGIN;

DO $setup$
DECLARE u uuid := gen_random_uuid(); outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u, 'parametros-' || u::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Parâmetros')),
    (outro, 'parametros-' || outro::text || '@example.invalid', jsonb_build_object('full_name', 'Outro Usuário'));
  UPDATE public.profiles SET telefone = '11999999999' WHERE id IN (u, outro);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('teste.parametros_outro', outro::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  u uuid := auth.uid();
  a uuid;
  b uuid;
  rejeitado boolean := false;
BEGIN
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Teste água doce', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO a;

  IF (SELECT count(*) FROM public.faixas_ideais_parametros WHERE aquario_id = a) <> 17 OR EXISTS (
    WITH esperado(chave, minimo, maximo) AS (VALUES
      ('ph', 6.5, 7.5), ('temperatura', 24, 26), ('amonia', 0, 0.5),
      ('nitrito', 0, 0.5), ('nitrato', 0, 20), ('co2', 20, 30),
      ('calcio', 350, 450), ('kh', 6, 8), ('gh', 10, 15),
      ('magnesio', 1200, 1400), ('oxigenio_dissolvido', 6, 8),
      ('fosfato', 0, 0.5), ('potassio', 10, 30), ('ferro', 0.1, 0.5),
      ('salinidade', 1025, 1035), ('cloro', 0, 0.5), ('tds', 200, 300)
    )
    SELECT 1 FROM esperado e LEFT JOIN public.faixas_ideais_parametros f
      ON f.aquario_id = a AND f.parametro_chave = e.chave
    WHERE f.id IS NULL OR f.user_id <> u OR NOT f.ativo
      OR f.valor_min <> e.minimo OR f.valor_max <> e.maximo
  ) THEN
    RAISE EXCEPTION 'As faixas iniciais não correspondem aos 17 valores esperados';
  END IF;

  INSERT INTO public.parametros_agua (aquario_id, cloro, salinidade) VALUES (a, 0, 1025.5);
  UPDATE public.faixas_ideais_parametros SET valor_min = 6, ativo = false
    WHERE aquario_id = a AND parametro_chave = 'ph';
  DELETE FROM public.faixas_ideais_parametros WHERE aquario_id = a AND parametro_chave = 'cloro';
  UPDATE public.aquarios SET nome = 'Teste editado' WHERE id = a;
  IF NOT EXISTS (SELECT 1 FROM public.faixas_ideais_parametros WHERE aquario_id = a
                 AND parametro_chave = 'ph' AND valor_min = 6 AND NOT ativo)
     OR EXISTS (SELECT 1 FROM public.faixas_ideais_parametros WHERE aquario_id = a AND parametro_chave = 'cloro') THEN
    RAISE EXCEPTION 'Editar o aquário não pode recriar ou alterar faixas';
  END IF;

  BEGIN
    UPDATE public.catalogo_parametros_agua SET nome = 'Não autorizado' WHERE chave = 'ph';
  EXCEPTION WHEN insufficient_privilege THEN rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Alteração do catálogo não foi bloqueada'; END IF;

  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.parametros_outro'), true);
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Teste outro usuário', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO b;
  IF (SELECT count(*) FROM public.faixas_ideais_parametros WHERE aquario_id = b) <> 17
     OR EXISTS (SELECT 1 FROM public.faixas_ideais_parametros WHERE aquario_id = a) THEN
    RAISE EXCEPTION 'Faixas iniciais ou isolamento entre usuários incorretos';
  END IF;
END
$test$;

ROLLBACK;
