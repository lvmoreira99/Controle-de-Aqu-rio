CREATE FUNCTION public.editar_rotina_tarefa(
  p_rotina_id uuid,
  p_titulo text,
  p_aquario_id uuid,
  p_data_referencia date,
  p_data_fim date,
  p_frequencia_valor integer,
  p_frequencia_unidade text,
  p_observacoes text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rotina public.rotinas%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Autenticação obrigatória.';
  END IF;

  SELECT * INTO v_rotina
  FROM public.rotinas
  WHERE id = p_rotina_id AND user_id = auth.uid()
  FOR UPDATE;
  IF NOT FOUND OR v_rotina.tipo_rotina NOT IN ('pontual', 'recorrente') THEN
    RAISE EXCEPTION 'Tarefa não encontrada ou sem permissão.';
  END IF;
  IF p_titulo IS NULL OR length(trim(p_titulo)) = 0 OR length(p_titulo) > 100
    OR p_data_referencia IS NULL
    OR (p_observacoes IS NOT NULL AND char_length(p_observacoes) > 1000) THEN
    RAISE EXCEPTION 'Dados da tarefa inválidos.';
  END IF;
  IF p_aquario_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.aquarios WHERE id = p_aquario_id AND user_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'Aquário inválido ou não pertence ao usuário.';
  END IF;
  IF v_rotina.tipo_rotina = 'pontual' THEN
    IF p_data_fim IS NOT NULL OR p_frequencia_valor IS NOT NULL OR p_frequencia_unidade IS NOT NULL THEN
      RAISE EXCEPTION 'Uma tarefa pontual não pode ter recorrência.';
    END IF;
  ELSIF p_frequencia_valor IS NULL OR p_frequencia_valor NOT BETWEEN 1 AND 365
    OR p_frequencia_unidade IS NULL OR p_frequencia_unidade NOT IN ('diaria', 'semanal', 'mensal', 'anual')
    OR (p_data_fim IS NOT NULL AND p_data_fim < p_data_referencia) THEN
    RAISE EXCEPTION 'Período ou frequência da tarefa inválido.';
  END IF;

  UPDATE public.rotinas
  SET titulo = trim(p_titulo),
      aquario_id = p_aquario_id,
      data_referencia = p_data_referencia,
      data_fim = p_data_fim,
      frequencia_valor = p_frequencia_valor,
      frequencia_unidade = p_frequencia_unidade,
      observacoes = p_observacoes
  WHERE id = v_rotina.id AND user_id = auth.uid();

  IF v_rotina.tipo_rotina = 'recorrente' THEN
    DELETE FROM public.rotinas_historico_execucoes h
    WHERE h.rotina_id = v_rotina.id AND h.user_id = auth.uid()
      AND (
        h.data_prevista < p_data_referencia
        OR (p_data_fim IS NOT NULL AND h.data_prevista > p_data_fim)
        OR CASE
          WHEN p_frequencia_unidade IN ('diaria', 'semanal') THEN
            (h.data_prevista - p_data_referencia) % (p_frequencia_valor * CASE WHEN p_frequencia_unidade = 'semanal' THEN 7 ELSE 1 END) <> 0
          ELSE
            (
              (extract(year FROM h.data_prevista)::integer - extract(year FROM p_data_referencia)::integer) * 12
              + extract(month FROM h.data_prevista)::integer - extract(month FROM p_data_referencia)::integer
            ) % (p_frequencia_valor * CASE WHEN p_frequencia_unidade = 'anual' THEN 12 ELSE 1 END) <> 0
            OR (p_data_referencia + (
              ((extract(year FROM h.data_prevista)::integer - extract(year FROM p_data_referencia)::integer) * 12
              + extract(month FROM h.data_prevista)::integer - extract(month FROM p_data_referencia)::integer) || ' months'
            )::interval)::date <> h.data_prevista
        END
      );

    UPDATE public.rotinas_historico_execucoes
    SET titulo_snapshot = trim(p_titulo), aquario_id = p_aquario_id
    WHERE rotina_id = v_rotina.id AND user_id = auth.uid();
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.editar_rotina_tarefa(uuid, text, uuid, date, date, integer, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.editar_rotina_tarefa(uuid, text, uuid, date, date, integer, text, text) TO authenticated;
