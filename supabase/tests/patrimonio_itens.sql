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
  PERFORM set_config('teste.primeiro', u::text, true);
  PERFORM set_config('teste.segundo', outro::text, true);
END
$setup$;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  item uuid;
  unidade uuid;
  local_reserva uuid;
  outro_aquario uuid;
  rejeitado boolean;
BEGIN
  INSERT INTO public.itens (subcategoria_item, categoria, natureza_estoque)
  VALUES ('Bomba', 'equipamento', 'fixo') RETURNING id INTO item;
  INSERT INTO public.itens_unidades (item_id, identificacao, instrumento)
  VALUES (item, 'Bomba 1', true) RETURNING id INTO unidade;
  local_reserva := public.criar_local_estoque('Reserva');
  UPDATE public.itens_unidades SET local_id = local_reserva WHERE id = unidade;
  IF NOT EXISTS (SELECT 1 FROM public.itens_unidades WHERE id = unidade AND local_id = local_reserva AND localizacao = 'Reserva') THEN
    RAISE EXCEPTION 'Edição da unidade falhou';
  END IF;
  PERFORM public.registrar_evento_unidade(unidade, 'calibracao', '2026-01-01', '2026-06-01', 10, 'Teste');
  PERFORM public.registrar_evento_unidade(unidade, 'calibracao', '2025-01-01', '2025-06-01', NULL, NULL);
  IF NOT EXISTS (SELECT 1 FROM public.itens_unidades WHERE id = unidade AND ultima_calibracao = '2026-01-01' AND proxima_calibracao = '2026-06-01')
    OR (SELECT count(*) FROM public.itens_unidades_eventos WHERE unidade_id = unidade) <> 2 THEN
    RAISE EXCEPTION 'Histórico ou datas de calibração incorretos';
  END IF;
  rejeitado := false;
  BEGIN
    PERFORM public.registrar_evento_unidade(unidade, 'manutencao', '2026-01-01', '2025-01-01', NULL, NULL);
  EXCEPTION WHEN raise_exception THEN rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Data de próxima manutenção inválida foi aceita'; END IF;
  rejeitado := false;
  BEGIN
    INSERT INTO public.itens_unidades_eventos (unidade_id, tipo, data_evento) VALUES (unidade, 'manutencao', current_date);
  EXCEPTION WHEN insufficient_privilege THEN rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Inserção direta no histórico foi permitida'; END IF;

  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.segundo'), true);
  INSERT INTO public.aquarios (nome, tipo, categoria_agua, comprimento_cm, largura_cm, altura_cm, tipo_filtragem)
  VALUES ('Outro', 'doce_comunitario', 'doce', 50, 40, 30, 'Sump') RETURNING id INTO outro_aquario;
  IF EXISTS (SELECT 1 FROM public.itens_unidades WHERE id = unidade)
    OR EXISTS (SELECT 1 FROM public.itens_unidades_eventos WHERE unidade_id = unidade) THEN
    RAISE EXCEPTION 'Patrimônio de outro usuário está visível';
  END IF;
  rejeitado := false;
  BEGIN
    PERFORM public.registrar_evento_unidade(unidade, 'reparo', current_date, NULL, NULL, NULL);
  EXCEPTION WHEN raise_exception THEN rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Evento em unidade alheia foi permitido'; END IF;
  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.primeiro'), true);
  rejeitado := false;
  BEGIN
    UPDATE public.itens_unidades SET aquario_id = outro_aquario WHERE id = unidade;
  EXCEPTION WHEN raise_exception THEN rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Vínculo com aquário alheio foi permitido'; END IF;
END
$test$;
RESET ROLE;
ROLLBACK;
