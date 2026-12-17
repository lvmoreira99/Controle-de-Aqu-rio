ALTER TABLE public.rotinas
  ADD COLUMN data_fim date,
  ADD CONSTRAINT chk_rotina_data_fim CHECK (
    data_fim IS NULL OR (tipo_rotina = 'recorrente' AND data_fim >= data_referencia)
  ),
  ADD CONSTRAINT chk_rotina_descricao CHECK (
    tipo_rotina = 'tpa' OR observacoes IS NULL OR char_length(observacoes) <= 1000
  ) NOT VALID;

CREATE UNIQUE INDEX rotinas_historico_ocorrencia_unica
  ON public.rotinas_historico_execucoes (rotina_id, data_prevista);

CREATE FUNCTION public.concluir_rotina_tarefa(
  p_rotina_id uuid,
  p_data_conclusao date,
  p_data_prevista date
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rotina public.rotinas%ROWTYPE;
  v_meses integer;
  v_intervalo integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Autenticação obrigatória.';
  END IF;
  IF p_data_conclusao IS NULL OR p_data_prevista IS NULL THEN
    RAISE EXCEPTION 'As datas da ocorrência e de conclusão são obrigatórias.';
  END IF;

  SELECT * INTO v_rotina
  FROM public.rotinas
  WHERE id = p_rotina_id AND user_id = auth.uid()
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rotina não encontrada ou sem permissão.';
  END IF;
  IF v_rotina.tipo_rotina NOT IN ('pontual', 'recorrente') THEN
    RAISE EXCEPTION 'Somente tarefas pontuais ou recorrentes podem ser concluídas.';
  END IF;
  IF v_rotina.status <> 'pendente' THEN
    RAISE EXCEPTION 'Esta tarefa já foi concluída.';
  END IF;
  IF v_rotina.tipo_rotina = 'pontual' THEN
    IF p_data_prevista <> v_rotina.data_referencia THEN
      RAISE EXCEPTION 'Data da tarefa inválida.';
    END IF;
    UPDATE public.rotinas
    SET status = 'concluida', data_conclusao = p_data_conclusao
    WHERE id = v_rotina.id AND user_id = auth.uid();
    RETURN;
  END IF;

  IF p_data_prevista < v_rotina.data_referencia
    OR (v_rotina.data_fim IS NOT NULL AND p_data_prevista > v_rotina.data_fim) THEN
    RAISE EXCEPTION 'Data fora do período da recorrência.';
  END IF;
  IF v_rotina.frequencia_unidade IN ('diaria', 'semanal') THEN
    v_intervalo := v_rotina.frequencia_valor * CASE WHEN v_rotina.frequencia_unidade = 'semanal' THEN 7 ELSE 1 END;
    IF (p_data_prevista - v_rotina.data_referencia) % v_intervalo <> 0 THEN
      RAISE EXCEPTION 'A data não corresponde à frequência da tarefa.';
    END IF;
  ELSE
    v_meses := (extract(year FROM p_data_prevista)::integer - extract(year FROM v_rotina.data_referencia)::integer) * 12
      + extract(month FROM p_data_prevista)::integer - extract(month FROM v_rotina.data_referencia)::integer;
    v_intervalo := v_rotina.frequencia_valor * CASE WHEN v_rotina.frequencia_unidade = 'anual' THEN 12 ELSE 1 END;
    IF v_meses % v_intervalo <> 0
      OR (v_rotina.data_referencia + (v_meses || ' months')::interval)::date <> p_data_prevista THEN
      RAISE EXCEPTION 'A data não corresponde à frequência da tarefa.';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.rotinas_historico_execucoes
    WHERE rotina_id = v_rotina.id AND data_prevista = p_data_prevista
  ) THEN
    RAISE EXCEPTION 'Esta ocorrência já foi concluída.';
  END IF;
  INSERT INTO public.rotinas_historico_execucoes
    (user_id, rotina_id, aquario_id, titulo_snapshot, data_prevista, data_conclusao)
  VALUES
    (auth.uid(), v_rotina.id, v_rotina.aquario_id, v_rotina.titulo, p_data_prevista, p_data_conclusao);
END;
$$;

CREATE OR REPLACE FUNCTION public.concluir_rotina_tarefa(
  p_rotina_id uuid,
  p_data_conclusao date DEFAULT CURRENT_DATE
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_data_prevista date;
BEGIN
  SELECT data_referencia INTO v_data_prevista
  FROM public.rotinas
  WHERE id = p_rotina_id AND user_id = auth.uid();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rotina não encontrada ou sem permissão.';
  END IF;
  PERFORM public.concluir_rotina_tarefa(p_rotina_id, p_data_conclusao, v_data_prevista);
END;
$$;

REVOKE ALL ON FUNCTION public.concluir_rotina_tarefa(uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.concluir_rotina_tarefa(uuid, date, date) TO authenticated;
