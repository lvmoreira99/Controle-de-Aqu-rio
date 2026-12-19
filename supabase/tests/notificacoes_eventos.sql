-- Os usuários e dados de teste são revertidos ao final.
BEGIN;

DO $test$
DECLARE
  u uuid := gen_random_uuid();
  a uuid;
  rotina uuid;
  mensal uuid;
  notificacao uuid;
  hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'notificacoes-' || u::text || '@example.invalid', '{"full_name":"Teste"}');
  UPDATE public.profiles SET telefone = '11999999999' WHERE id = u;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);

  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Teste', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO a;
  INSERT INTO public.parametros_agua (aquario_id, ph, data_hora) VALUES (a, 8.5, now());
  INSERT INTO public.parametros_agua (aquario_id, ph, data_hora) VALUES (a, 8.6, now() + interval '1 second');
  IF (SELECT count(*) FROM public.notificacoes WHERE user_id = u AND tipo = 'parametro_fora_faixa') <> 1 THEN
    RAISE EXCEPTION 'A condição contínua de parâmetros não deve gerar duplicatas.';
  END IF;
  INSERT INTO public.parametros_agua (aquario_id, ph, data_hora) VALUES (a, 7, now() + interval '2 seconds');
  INSERT INTO public.parametros_agua (aquario_id, ph, data_hora) VALUES (a, 8.7, now() + interval '3 seconds');
  IF (SELECT count(*) FROM public.notificacoes WHERE user_id = u AND tipo = 'parametro_fora_faixa') <> 2 THEN
    RAISE EXCEPTION 'A nova ocorrência de parâmetros deve gerar outro aviso.';
  END IF;
  INSERT INTO public.parametros_agua (aquario_id, ph, amonia, data_hora)
  VALUES (a, 8.7, 1, now() + interval '4 seconds');
  IF (SELECT count(*) FROM public.notificacoes WHERE user_id = u AND tipo = 'parametro_fora_faixa') <> 3 THEN
    RAISE EXCEPTION 'Outro parâmetro fora da faixa deve gerar novo aviso.';
  END IF;
  INSERT INTO public.parametros_agua (aquario_id, ph, amonia, data_hora)
  VALUES (a, 7, 1, now() + interval '5 seconds');
  INSERT INTO public.parametros_agua (aquario_id, ph, amonia, data_hora)
  VALUES (a, 8.7, 1, now() + interval '6 seconds');
  IF (SELECT count(*) FROM public.notificacoes WHERE user_id = u AND tipo = 'parametro_fora_faixa') <> 4 THEN
    RAISE EXCEPTION 'Um parâmetro que voltou a sair da faixa deve gerar novo aviso.';
  END IF;

  INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia, frequencia_valor, frequencia_unidade)
  VALUES ('recorrente', 'Teste', hoje, 1, 'diaria') RETURNING id INTO rotina;
  PERFORM private.processar_notificacoes_agendadas(hoje, 'rotinas', rotina);
  PERFORM private.processar_notificacoes_agendadas(hoje, 'rotinas', rotina);
  IF (SELECT count(*) FROM public.notificacoes WHERE user_id = u AND metadata->>'rotina_id' = rotina::text) <> 1 THEN
    RAISE EXCEPTION 'Uma ocorrência de rotina deve gerar somente uma notificação.';
  END IF;
  DELETE FROM public.notificacoes WHERE user_id = u AND metadata->>'rotina_id' = rotina::text;
  PERFORM private.processar_notificacoes_agendadas(hoje, 'rotinas', rotina);
  IF EXISTS (SELECT 1 FROM public.notificacoes WHERE user_id = u AND metadata->>'rotina_id' = rotina::text) THEN
    RAISE EXCEPTION 'Notificação excluída foi criada novamente.';
  END IF;
  PERFORM private.processar_notificacoes_agendadas(hoje + 1, 'rotinas', rotina);
  SELECT id INTO notificacao FROM public.notificacoes WHERE user_id = u AND metadata->>'rotina_id' = rotina::text;
  IF notificacao IS NULL THEN RAISE EXCEPTION 'Nova ocorrência de rotina não foi notificada.'; END IF;
  UPDATE public.notificacoes SET created_at = now() - interval '7 days' WHERE id = notificacao;
  PERFORM private.expirar_notificacoes();
  PERFORM private.processar_notificacoes_agendadas(hoje + 1, 'rotinas', rotina);
  IF EXISTS (SELECT 1 FROM public.notificacoes WHERE user_id = u AND metadata->>'rotina_id' = rotina::text) THEN
    RAISE EXCEPTION 'Notificação expirada não foi removida ou foi criada novamente.';
  END IF;

  INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia, frequencia_valor, frequencia_unidade)
  VALUES ('recorrente', 'Mensal', '2028-01-31', 1, 'mensal') RETURNING id INTO mensal;
  PERFORM private.processar_notificacoes_agendadas('2028-02-29', 'rotinas', mensal);
  PERFORM private.processar_notificacoes_agendadas('2028-03-30', 'rotinas', mensal);
  IF (SELECT count(*) FROM public.notificacoes WHERE user_id = u AND metadata->>'rotina_id' = mensal::text) <> 1 THEN
    RAISE EXCEPTION 'A recorrência mensal deve respeitar o fim de fevereiro.';
  END IF;
  PERFORM public.concluir_rotina_tarefa(mensal, hoje, '2028-03-31');
  PERFORM private.processar_notificacoes_agendadas('2028-03-31', 'rotinas', mensal);
  IF (SELECT count(*) FROM public.notificacoes WHERE user_id = u AND metadata->>'rotina_id' = mensal::text) <> 1 THEN
    RAISE EXCEPTION 'Uma ocorrência concluída não deve gerar aviso.';
  END IF;

END
$test$;

DO $setup$
DECLARE
  u uuid := gen_random_uuid();
  outro uuid := gen_random_uuid();
  n uuid;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'notificacoes-' || u::text || '@example.invalid', '{"full_name":"Teste"}'),
    (outro, 'notificacoes-' || outro::text || '@example.invalid', '{"full_name":"Outro"}');
  UPDATE public.profiles SET telefone = '11999999999', cadastro_completo = true WHERE id IN (u, outro);
  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, dedupe_key)
  VALUES (outro, 'estoque_baixo', 'Outro', 'Teste', 'teste-rls') RETURNING id INTO n;
  PERFORM set_config('teste.usuario', u::text, true);
  PERFORM set_config('teste.notificacao_alheia', n::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  n uuid := current_setting('teste.notificacao_alheia')::uuid;
  alterados integer;
BEGIN
  IF EXISTS (SELECT 1 FROM public.notificacoes WHERE id = n) THEN
    RAISE EXCEPTION 'Notificação de outro usuário visível.';
  END IF;
  UPDATE public.notificacoes SET read_at = now() WHERE id = n;
  GET DIAGNOSTICS alterados = ROW_COUNT;
  IF alterados <> 0 THEN RAISE EXCEPTION 'Notificação de outro usuário foi alterada.'; END IF;
  DELETE FROM public.notificacoes WHERE id = n;
  GET DIAGNOSTICS alterados = ROW_COUNT;
  IF alterados <> 0 THEN RAISE EXCEPTION 'Notificação de outro usuário foi excluída.'; END IF;
END
$test$;
RESET ROLE;

ROLLBACK;
