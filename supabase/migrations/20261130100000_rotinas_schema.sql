ALTER TABLE public.aquarios
  ADD COLUMN IF NOT EXISTS proxima_tpa_prevista date NOT NULL DEFAULT (CURRENT_DATE + 7);

UPDATE public.aquarios
SET proxima_tpa_prevista = COALESCE(data_montagem, CURRENT_DATE) + 7;

CREATE OR REPLACE FUNCTION public.fn_aquario_init_tpa_prevista()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.proxima_tpa_prevista := COALESCE(NEW.data_montagem, CURRENT_DATE) + 7;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS aquarios_init_tpa_prevista ON public.aquarios;
CREATE TRIGGER aquarios_init_tpa_prevista
  BEFORE INSERT ON public.aquarios
  FOR EACH ROW
  EXECUTE FUNCTION public.fn_aquario_init_tpa_prevista();

CREATE OR REPLACE FUNCTION public.fn_aquario_guard_tpa_prevista()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.proxima_tpa_prevista IS DISTINCT FROM OLD.proxima_tpa_prevista
    AND current_setting('rotinas.internal_tpa_forecast_update', true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'A previsão de TPA só pode ser atualizada pelo registro de uma TPA.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS aquarios_guard_tpa_prevista ON public.aquarios;
CREATE TRIGGER aquarios_guard_tpa_prevista
  BEFORE UPDATE OF proxima_tpa_prevista ON public.aquarios
  FOR EACH ROW
  EXECUTE FUNCTION public.fn_aquario_guard_tpa_prevista();

CREATE TABLE IF NOT EXISTS public.rotinas (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  aquario_id uuid REFERENCES public.aquarios(id) ON DELETE CASCADE,
  tipo_rotina text NOT NULL,
  titulo text NOT NULL,
  percentual_agua_substituida numeric(5,2),
  litros_substituidos numeric(8,2),
  data_referencia date NOT NULL DEFAULT CURRENT_DATE,
  frequencia_valor integer,
  frequencia_unidade text,
  status text NOT NULL DEFAULT 'pendente',
  data_conclusao date,
  observacoes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_rotina_tipo CHECK (tipo_rotina IN ('tpa', 'pontual', 'recorrente')),
  CONSTRAINT chk_rotina_titulo CHECK (length(trim(titulo)) >= 1 AND length(titulo) <= 100),
  CONSTRAINT chk_rotina_percentual CHECK (
    percentual_agua_substituida IS NULL
    OR (percentual_agua_substituida > 0 AND percentual_agua_substituida <= 100)
  ),
  CONSTRAINT chk_rotina_frequencia_valor CHECK (
    frequencia_valor IS NULL OR frequencia_valor >= 1
  ),
  CONSTRAINT chk_rotina_frequencia_unidade CHECK (
    frequencia_unidade IS NULL OR frequencia_unidade IN ('diaria', 'semanal', 'mensal', 'anual')
  ),
  CONSTRAINT chk_rotina_status CHECK (status IN ('pendente', 'concluida')),
  CONSTRAINT chk_rotina_tpa_campos CHECK (
    (tipo_rotina = 'tpa' AND aquario_id IS NOT NULL
      AND percentual_agua_substituida IS NOT NULL AND status = 'concluida')
    OR
    (tipo_rotina <> 'tpa' AND percentual_agua_substituida IS NULL)
  ),
  CONSTRAINT chk_rotina_recorrente_campos CHECK (
    (tipo_rotina = 'recorrente' AND frequencia_valor IS NOT NULL AND frequencia_unidade IS NOT NULL)
    OR
    (tipo_rotina <> 'recorrente' AND frequencia_valor IS NULL AND frequencia_unidade IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS rotinas_user_data_idx
  ON public.rotinas (user_id, data_referencia);
CREATE INDEX IF NOT EXISTS rotinas_aquario_data_idx
  ON public.rotinas (aquario_id, data_referencia);

CREATE TABLE IF NOT EXISTS public.rotinas_historico_execucoes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  rotina_id uuid NOT NULL REFERENCES public.rotinas(id) ON DELETE CASCADE,
  aquario_id uuid REFERENCES public.aquarios(id) ON DELETE SET NULL,
  titulo_snapshot text NOT NULL,
  data_prevista date NOT NULL,
  data_conclusao date NOT NULL DEFAULT CURRENT_DATE,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS rotinas_historico_user_data_idx
  ON public.rotinas_historico_execucoes (user_id, data_conclusao);

ALTER TABLE public.rotinas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rotinas_historico_execucoes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rotinas_acesso_proprio ON public.rotinas;
CREATE POLICY rotinas_acesso_proprio
  ON public.rotinas
  FOR ALL
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS rotinas_historico_acesso_proprio ON public.rotinas_historico_execucoes;
CREATE POLICY rotinas_historico_acesso_proprio
  ON public.rotinas_historico_execucoes
  FOR ALL
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

CREATE OR REPLACE FUNCTION public.fn_rotinas_before_insert()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_litragem numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Autenticação obrigatória.';
  END IF;

  NEW.user_id := auth.uid();

  IF NEW.aquario_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.aquarios a
      WHERE a.id = NEW.aquario_id
        AND a.user_id = auth.uid()
    ) THEN
      RAISE EXCEPTION 'Aquário inválido ou não pertence ao usuário.';
    END IF;
  END IF;

  IF NEW.tipo_rotina = 'tpa' THEN
    SELECT a.litragem_bruta
    INTO v_litragem
    FROM public.aquarios a
    WHERE a.id = NEW.aquario_id
      AND a.user_id = auth.uid();

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Aquário inválido ou não pertence ao usuário.';
    END IF;

    NEW.litros_substituidos := ROUND((v_litragem * NEW.percentual_agua_substituida) / 100.0, 2);
    NEW.titulo := COALESCE(NULLIF(trim(NEW.titulo), ''), 'TPA - Troca Parcial de Água');
    NEW.status := 'concluida';
    NEW.data_conclusao := NEW.data_referencia;
  ELSE
    NEW.litros_substituidos := NULL;
    NEW.status := 'pendente';
    NEW.data_conclusao := NULL;
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_rotinas_before_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_litragem numeric;
BEGIN
  IF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    RAISE EXCEPTION 'Alteração de proprietário bloqueada.';
  END IF;

  IF NEW.aquario_id IS NOT NULL AND NEW.aquario_id IS DISTINCT FROM OLD.aquario_id
    AND NOT EXISTS (
      SELECT 1
      FROM public.aquarios a
      WHERE a.id = NEW.aquario_id
        AND a.user_id = auth.uid()
    ) THEN
    RAISE EXCEPTION 'Aquário inválido ou não pertence ao usuário.';
  END IF;

  IF NEW.tipo_rotina = 'tpa' THEN
    SELECT a.litragem_bruta
    INTO v_litragem
    FROM public.aquarios a
    WHERE a.id = NEW.aquario_id
      AND a.user_id = OLD.user_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Aquário inválido ou não pertence ao usuário.';
    END IF;
    NEW.litros_substituidos := ROUND((v_litragem * NEW.percentual_agua_substituida) / 100.0, 2);
    NEW.status := 'concluida';
    NEW.data_conclusao := NEW.data_referencia;
  ELSE
    NEW.litros_substituidos := NULL;
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_rotinas_after_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_previous_setting text := current_setting('rotinas.internal_tpa_forecast_update', true);
BEGIN
  IF NEW.tipo_rotina = 'tpa' THEN
    PERFORM set_config('rotinas.internal_tpa_forecast_update', 'on', true);
    UPDATE public.aquarios
    SET proxima_tpa_prevista = NEW.data_referencia + 7
    WHERE id = NEW.aquario_id
      AND user_id = NEW.user_id
      AND (NEW.data_referencia + 7 > proxima_tpa_prevista OR proxima_tpa_prevista <= CURRENT_DATE);
    PERFORM set_config('rotinas.internal_tpa_forecast_update', COALESCE(v_previous_setting, ''), true);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS rotinas_before_insert ON public.rotinas;
CREATE TRIGGER rotinas_before_insert
  BEFORE INSERT ON public.rotinas
  FOR EACH ROW
  EXECUTE FUNCTION public.fn_rotinas_before_insert();

DROP TRIGGER IF EXISTS rotinas_before_update ON public.rotinas;
CREATE TRIGGER rotinas_before_update
  BEFORE UPDATE ON public.rotinas
  FOR EACH ROW
  EXECUTE FUNCTION public.fn_rotinas_before_update();

DROP TRIGGER IF EXISTS rotinas_after_insert ON public.rotinas;
CREATE TRIGGER rotinas_after_insert
  AFTER INSERT ON public.rotinas
  FOR EACH ROW
  EXECUTE FUNCTION public.fn_rotinas_after_insert();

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
  v_rotina public.rotinas%ROWTYPE;
  v_proxima_data date;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Autenticação obrigatória.';
  END IF;
  IF p_data_conclusao IS NULL THEN
    RAISE EXCEPTION 'A data de conclusão é obrigatória.';
  END IF;

  SELECT *
  INTO v_rotina
  FROM public.rotinas
  WHERE id = p_rotina_id
    AND user_id = auth.uid()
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
    UPDATE public.rotinas
    SET status = 'concluida',
        data_conclusao = p_data_conclusao
    WHERE id = v_rotina.id
      AND user_id = auth.uid();
    RETURN;
  END IF;

  INSERT INTO public.rotinas_historico_execucoes (
    user_id, rotina_id, aquario_id, titulo_snapshot, data_prevista, data_conclusao
  )
  VALUES (
    auth.uid(), v_rotina.id, v_rotina.aquario_id, v_rotina.titulo,
    v_rotina.data_referencia, p_data_conclusao
  );

  v_proxima_data := CASE v_rotina.frequencia_unidade
    WHEN 'diaria' THEN (v_rotina.data_referencia + (v_rotina.frequencia_valor || ' days')::interval)::date
    WHEN 'semanal' THEN (v_rotina.data_referencia + (v_rotina.frequencia_valor || ' weeks')::interval)::date
    WHEN 'mensal' THEN (v_rotina.data_referencia + (v_rotina.frequencia_valor || ' months')::interval)::date
    WHEN 'anual' THEN (v_rotina.data_referencia + (v_rotina.frequencia_valor || ' years')::interval)::date
  END;

  UPDATE public.rotinas
  SET data_referencia = v_proxima_data,
      status = 'pendente',
      data_conclusao = NULL
  WHERE id = v_rotina.id
    AND user_id = auth.uid();
END;
$$;

CREATE OR REPLACE FUNCTION public.reabrir_rotina_pontual(p_rotina_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Autenticação obrigatória.';
  END IF;

  UPDATE public.rotinas
  SET status = 'pendente',
      data_conclusao = NULL
  WHERE id = p_rotina_id
    AND user_id = auth.uid()
    AND tipo_rotina = 'pontual'
    AND status = 'concluida';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tarefa pontual concluída não encontrada ou sem permissão.';
  END IF;
END;
$$;

REVOKE ALL ON public.rotinas_historico_execucoes FROM anon, authenticated;
GRANT SELECT ON public.rotinas_historico_execucoes TO authenticated;
REVOKE ALL ON public.rotinas FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.rotinas TO authenticated;
REVOKE ALL ON FUNCTION public.concluir_rotina_tarefa(uuid, date) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reabrir_rotina_pontual(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.concluir_rotina_tarefa(uuid, date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reabrir_rotina_pontual(uuid) TO authenticated;
