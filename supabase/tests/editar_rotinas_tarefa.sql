-- Executar somente em ambiente de teste autorizado; os dados são revertidos.
BEGIN;
DO $test$
DECLARE
  dono uuid := gen_random_uuid();
  outro uuid := gen_random_uuid();
  tarefa uuid;
  pontual uuid;
  mensal uuid;
  rejeitada boolean;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (dono, 'teste-' || dono::text || '@example.invalid', jsonb_build_object('full_name', 'Teste', 'phone', '21999999999')),
    (outro, 'teste-' || outro::text || '@example.invalid', jsonb_build_object('full_name', 'Outro', 'phone', '21999999999'));
  PERFORM set_config('request.jwt.claim.sub', dono::text, true);

  INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia)
  VALUES ('pontual', 'Pontual', '2026-12-17') RETURNING id INTO pontual;
  PERFORM public.concluir_rotina_tarefa(pontual, '2026-12-18', '2026-12-17');
  PERFORM public.editar_rotina_tarefa(pontual, 'Editada', NULL, '2026-12-19', NULL, NULL, NULL, 'Descrição');
  IF NOT EXISTS (SELECT 1 FROM public.rotinas WHERE id = pontual AND status = 'concluida'
    AND data_conclusao = '2026-12-18' AND data_referencia = '2026-12-19') THEN
    RAISE EXCEPTION 'A edição da tarefa pontual não preservou a conclusão.';
  END IF;
  rejeitada := false;
  BEGIN
    PERFORM public.editar_rotina_tarefa(pontual, 'Inválida', NULL, '2026-12-19', NULL, 1, 'diaria', NULL);
  EXCEPTION WHEN raise_exception THEN rejeitada := true;
  END;
  IF NOT rejeitada THEN RAISE EXCEPTION 'Alteração de tipo aceita.'; END IF;

  INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia, data_fim, frequencia_valor, frequencia_unidade)
  VALUES ('recorrente', 'Diária', '2026-12-17', '2026-12-30', 1, 'diaria') RETURNING id INTO tarefa;
  PERFORM public.concluir_rotina_tarefa(tarefa, '2026-12-17', '2026-12-17');
  PERFORM public.concluir_rotina_tarefa(tarefa, '2026-12-18', '2026-12-18');
  PERFORM public.concluir_rotina_tarefa(tarefa, '2026-12-19', '2026-12-19');
  PERFORM public.editar_rotina_tarefa(tarefa, 'Nova série', NULL, '2026-12-17', '2026-12-19', 2, 'diaria', NULL);
  IF (SELECT count(*) FROM public.rotinas_historico_execucoes WHERE rotina_id = tarefa) <> 2
    OR EXISTS (SELECT 1 FROM public.rotinas_historico_execucoes WHERE rotina_id = tarefa
      AND (data_prevista = '2026-12-18' OR titulo_snapshot <> 'Nova série'))
    OR NOT EXISTS (SELECT 1 FROM public.rotinas_historico_execucoes WHERE rotina_id = tarefa
      AND data_prevista = '2026-12-19' AND data_conclusao = '2026-12-19') THEN
    RAISE EXCEPTION 'A edição não preservou corretamente as ocorrências.';
  END IF;

  INSERT INTO public.rotinas (tipo_rotina, titulo, data_referencia, frequencia_valor, frequencia_unidade)
  VALUES ('recorrente', 'Mensal', '2026-01-31', 1, 'mensal') RETURNING id INTO mensal;
  PERFORM public.concluir_rotina_tarefa(mensal, '2026-02-28', '2026-02-28');
  PERFORM public.concluir_rotina_tarefa(mensal, '2026-03-31', '2026-03-31');
  PERFORM public.editar_rotina_tarefa(mensal, 'Mensal', NULL, '2026-01-31', NULL, 2, 'mensal', NULL);
  IF (SELECT count(*) FROM public.rotinas_historico_execucoes WHERE rotina_id = mensal) <> 1
    OR NOT EXISTS (SELECT 1 FROM public.rotinas_historico_execucoes WHERE rotina_id = mensal AND data_prevista = '2026-03-31') THEN
    RAISE EXCEPTION 'A edição mensal não respeitou a frequência e o fim do mês.';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', outro::text, true);
  rejeitada := false;
  BEGIN
    PERFORM public.editar_rotina_tarefa(tarefa, 'Inválida', NULL, '2026-12-17', NULL, 1, 'diaria', NULL);
  EXCEPTION WHEN raise_exception THEN rejeitada := true;
  END;
  IF NOT rejeitada THEN RAISE EXCEPTION 'Edição por outro usuário aceita.'; END IF;
END
$test$;
ROLLBACK;
