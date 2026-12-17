-- Executar apenas em ambiente de teste com permissão para criar usuários temporários.
BEGIN;

DO $test$
DECLARE
  u uuid := gen_random_uuid();
  outro uuid := gen_random_uuid();
  rotina uuid;
  mensal uuid;
  rejeitada boolean;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u, 'teste-' || u::text || '@example.invalid', jsonb_build_object('full_name', 'Teste', 'phone', '21999999999')),
    (outro, 'teste-' || outro::text || '@example.invalid', jsonb_build_object('full_name', 'Outro', 'phone', '21999999999'));
  PERFORM set_config('request.jwt.claim.sub', u::text, true);

  INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia, data_fim, frequencia_valor, frequencia_unidade, observacoes)
  VALUES ('recorrente', 'Diária', '2026-12-17', '2026-12-30', 1, 'diaria', repeat('a', 1000))
  RETURNING id INTO rotina;

  PERFORM public.concluir_rotina_tarefa(rotina, '2026-12-17', '2026-12-19');
  PERFORM public.concluir_rotina_tarefa(rotina, '2026-12-17', '2026-12-17');
  IF (SELECT count(*) FROM public.rotinas_historico_execucoes WHERE rotina_id = rotina) <> 2
    OR (SELECT data_referencia FROM public.rotinas WHERE id = rotina) <> '2026-12-17' THEN
    RAISE EXCEPTION 'As ocorrências não foram concluídas independentemente.';
  END IF;

  rejeitada := false;
  BEGIN
    PERFORM public.concluir_rotina_tarefa(rotina, '2026-12-17', '2026-12-19');
  EXCEPTION WHEN raise_exception THEN rejeitada := true;
  END;
  IF NOT rejeitada THEN RAISE EXCEPTION 'Conclusão duplicada aceita.'; END IF;

  rejeitada := false;
  BEGIN
    PERFORM public.concluir_rotina_tarefa(rotina, '2026-12-17', '2026-12-31');
  EXCEPTION WHEN raise_exception THEN rejeitada := true;
  END;
  IF NOT rejeitada THEN RAISE EXCEPTION 'Data após o fim aceita.'; END IF;

  INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia, frequencia_valor, frequencia_unidade)
  VALUES ('recorrente', 'Mensal', '2026-01-31', 1, 'mensal') RETURNING id INTO mensal;
  PERFORM public.concluir_rotina_tarefa(mensal, '2026-01-31', '2026-02-28');
  PERFORM public.concluir_rotina_tarefa(mensal, '2026-01-31', '2026-03-31');
  rejeitada := false;
  BEGIN
    PERFORM public.concluir_rotina_tarefa(mensal, '2026-01-31', '2026-03-28');
  EXCEPTION WHEN raise_exception THEN rejeitada := true;
  END;
  IF NOT rejeitada THEN RAISE EXCEPTION 'Data fora da frequência aceita.'; END IF;

  rejeitada := false;
  BEGIN
    INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia, observacoes)
    VALUES ('pontual', 'Descrição longa', '2026-12-17', repeat('a', 1001));
  EXCEPTION WHEN check_violation THEN rejeitada := true;
  END;
  IF NOT rejeitada THEN RAISE EXCEPTION 'Descrição com mais de 1000 caracteres aceita.'; END IF;

  PERFORM set_config('request.jwt.claim.sub', outro::text, true);
  rejeitada := false;
  BEGIN
    PERFORM public.concluir_rotina_tarefa(rotina, '2026-12-17', '2026-12-18');
  EXCEPTION WHEN raise_exception THEN rejeitada := true;
  END;
  IF NOT rejeitada THEN RAISE EXCEPTION 'Conclusão por outro usuário aceita.'; END IF;
END
$test$;

ROLLBACK;
