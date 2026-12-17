-- As chaves de eventos continuam registradas depois da exclusão da notificação.
CREATE TABLE private.notificacoes_eventos (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  dedupe_key text NOT NULL,
  PRIMARY KEY (user_id, dedupe_key)
);

LOCK TABLE public.notificacoes IN SHARE ROW EXCLUSIVE MODE;

INSERT INTO private.notificacoes_eventos (user_id, dedupe_key)
SELECT user_id, dedupe_key FROM public.notificacoes
ON CONFLICT DO NOTHING;

CREATE FUNCTION private.registrar_evento_notificacao()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO private.notificacoes_eventos (user_id, dedupe_key)
  VALUES (NEW.user_id, NEW.dedupe_key)
  ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER notificacoes_registrar_evento
BEFORE INSERT ON public.notificacoes
FOR EACH ROW EXECUTE FUNCTION private.registrar_evento_notificacao();

ALTER TABLE public.notificacoes DROP CONSTRAINT notificacoes_tipo_check;
ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_tipo_check CHECK (
  tipo IN ('ciclagem_concluida', 'item_validade_proxima', 'item_validade_hoje',
    'estoque_baixo', 'parametro_fora_faixa', 'rotina_prevista', 'unidade_prazo')
);

CREATE FUNCTION private.notificar_estoque_baixo()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_antes boolean := false;
  v_agora boolean;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    v_antes := OLD.natureza_estoque = 'consumivel'
      AND OLD.status <> 'descartado'
      AND OLD.quantidade_atual <= OLD.quantidade_minima_alerta;
  END IF;
  v_agora := NEW.natureza_estoque = 'consumivel'
    AND NEW.status <> 'descartado'
    AND NEW.quantidade_atual <= NEW.quantidade_minima_alerta;
  IF v_agora AND NOT v_antes THEN
    INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
    VALUES (NEW.user_id, 'estoque_baixo', 'Estoque baixo — ' || NEW.subcategoria_item,
      format('%s em estoque; mínimo de %s.', NEW.quantidade_atual, NEW.quantidade_minima_alerta),
      NEW.aquario_id, 'estoque:' || NEW.id::text || ':' || gen_random_uuid()::text,
      jsonb_build_object('item_id', NEW.id));
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER itens_notificar_estoque
AFTER INSERT OR UPDATE OF quantidade_atual, quantidade_minima_alerta, natureza_estoque, status
ON public.itens FOR EACH ROW EXECUTE FUNCTION private.notificar_estoque_baixo();

CREATE TABLE private.notificacoes_parametros_estado (
  aquario_id uuid PRIMARY KEY REFERENCES public.aquarios(id) ON DELETE CASCADE,
  fora_da_faixa boolean NOT NULL
);

LOCK TABLE public.parametros_agua, public.faixas_ideais_parametros IN SHARE ROW EXCLUSIVE MODE;

CREATE FUNCTION private.parametros_fora_da_faixa(p_aquario_id uuid)
RETURNS text LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT string_agg(
    format('%s: %s (ideal %s–%s)', c.nome, m.dados ->> f.parametro_chave, f.valor_min, f.valor_max),
    ' · ' ORDER BY c.ordem
  )
  FROM (
    SELECT to_jsonb(p) AS dados
    FROM public.parametros_agua p
    WHERE p.aquario_id = p_aquario_id
    ORDER BY p.data_hora DESC, p.created_at DESC, p.id DESC
    LIMIT 1
  ) m
  JOIN public.faixas_ideais_parametros f ON f.aquario_id = p_aquario_id AND f.ativo
  JOIN public.catalogo_parametros_agua c ON c.chave = f.parametro_chave
  WHERE m.dados ->> f.parametro_chave IS NOT NULL
    AND ((m.dados ->> f.parametro_chave)::numeric < f.valor_min
      OR (m.dados ->> f.parametro_chave)::numeric > f.valor_max);
$$;

INSERT INTO private.notificacoes_parametros_estado (aquario_id, fora_da_faixa)
SELECT id, private.parametros_fora_da_faixa(id) IS NOT NULL FROM public.aquarios;

CREATE FUNCTION private.processar_notificacao_parametros(v_aquario uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_detalhes text;
  v_antes boolean;
  v_aquario_row public.aquarios%ROWTYPE;
BEGIN
  SELECT * INTO v_aquario_row FROM public.aquarios WHERE id = v_aquario FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  v_detalhes := private.parametros_fora_da_faixa(v_aquario);
  SELECT fora_da_faixa INTO v_antes
  FROM private.notificacoes_parametros_estado WHERE aquario_id = v_aquario;
  INSERT INTO private.notificacoes_parametros_estado (aquario_id, fora_da_faixa)
  VALUES (v_aquario, v_detalhes IS NOT NULL)
  ON CONFLICT (aquario_id) DO UPDATE SET fora_da_faixa = EXCLUDED.fora_da_faixa;
  IF v_detalhes IS NOT NULL AND NOT coalesce(v_antes, false) THEN
    INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
    VALUES (v_aquario_row.user_id, 'parametro_fora_faixa',
      'Parâmetro fora da faixa — ' || v_aquario_row.nome, v_detalhes, v_aquario,
      'parametro:' || v_aquario::text || ':' || gen_random_uuid()::text, '{}'::jsonb);
  END IF;
END;
$$;

CREATE FUNCTION private.notificar_parametros()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF TG_OP IN ('UPDATE', 'DELETE') THEN
    PERFORM private.processar_notificacao_parametros(OLD.aquario_id);
  END IF;
  IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND NEW.aquario_id IS DISTINCT FROM OLD.aquario_id) THEN
    PERFORM private.processar_notificacao_parametros(NEW.aquario_id);
  END IF;
  RETURN NULL;
END;
$$;

CREATE TRIGGER parametros_notificar_evento
AFTER INSERT OR UPDATE OR DELETE ON public.parametros_agua
FOR EACH ROW EXECUTE FUNCTION private.notificar_parametros();
CREATE TRIGGER faixas_notificar_evento
AFTER INSERT OR UPDATE OR DELETE ON public.faixas_ideais_parametros
FOR EACH ROW EXECUTE FUNCTION private.notificar_parametros();

CREATE FUNCTION private.processar_notificacoes_agendadas(p_hoje date, p_tabela text DEFAULT NULL, p_id uuid DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT a.user_id, 'rotina_prevista', 'Fazer hoje — TPA',
    a.nome || ' · ' || to_char(p_hoje, 'DD/MM/YYYY'), a.id,
    'tpa:' || a.id::text || ':' || p_hoje::text,
    jsonb_build_object('date', p_hoje)
  FROM public.aquarios a
  WHERE a.proxima_tpa_prevista = p_hoje
    AND (p_tabela IS NULL OR (p_tabela = 'aquarios' AND a.id = p_id))
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;

  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT r.user_id, 'rotina_prevista', 'Fazer hoje — ' || r.titulo,
    'Tarefa ' || CASE WHEN r.tipo_rotina = 'recorrente' THEN 'recorrente' ELSE 'pontual' END
      || ' · ' || to_char(p_hoje, 'DD/MM/YYYY'), r.aquario_id,
    'rotina:' || r.id::text || ':' || p_hoje::text,
    jsonb_build_object('date', p_hoje, 'rotina_id', r.id)
  FROM public.rotinas r
  WHERE r.status = 'pendente' AND r.tipo_rotina IN ('pontual', 'recorrente')
    AND (p_tabela IS NULL OR (p_tabela = 'rotinas' AND r.id = p_id))
    AND r.data_referencia <= p_hoje AND (r.data_fim IS NULL OR r.data_fim >= p_hoje)
    AND NOT EXISTS (
      SELECT 1 FROM public.rotinas_historico_execucoes h
      WHERE h.rotina_id = r.id AND h.data_prevista = p_hoje
    )
    AND (
      (r.tipo_rotina = 'pontual' AND r.data_referencia = p_hoje)
      OR (r.tipo_rotina = 'recorrente' AND (
        (r.frequencia_unidade IN ('diaria', 'semanal')
          AND (p_hoje - r.data_referencia) % (r.frequencia_valor *
            CASE WHEN r.frequencia_unidade = 'semanal' THEN 7 ELSE 1 END) = 0)
        OR (r.frequencia_unidade IN ('mensal', 'anual')
          AND (((extract(year FROM p_hoje)::integer - extract(year FROM r.data_referencia)::integer) * 12
            + extract(month FROM p_hoje)::integer - extract(month FROM r.data_referencia)::integer)
              % (r.frequencia_valor * CASE WHEN r.frequencia_unidade = 'anual' THEN 12 ELSE 1 END)) = 0
          AND (r.data_referencia + make_interval(months =>
            (extract(year FROM p_hoje)::integer - extract(year FROM r.data_referencia)::integer) * 12
              + extract(month FROM p_hoje)::integer - extract(month FROM r.data_referencia)::integer))::date = p_hoje)
      ))
    )
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;

  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT u.user_id, 'unidade_prazo', p.rotulo || ' vence hoje — ' || u.nome_item || ' (' || u.identificacao || ')',
    'Data: ' || to_char(p.data, 'DD/MM/YYYY') || '.', u.aquario_id,
    'unidade:' || u.id::text || ':' || p.chave || ':' || p.data::text,
    jsonb_build_object('unidade_id', u.id)
  FROM public.itens_unidades u
  CROSS JOIN LATERAL (VALUES
    ('manutencao', 'Manutenção', u.proxima_manutencao),
    ('calibracao', 'Calibração', CASE WHEN u.instrumento THEN u.proxima_calibracao END),
    ('garantia', 'Garantia', u.garantia_ate)
  ) AS p(chave, rotulo, data)
  WHERE u.item_id IS NOT NULL AND u.status NOT IN ('descartado', 'desativado')
    AND p.data = p_hoje AND (p_tabela IS NULL OR (p_tabela = 'itens_unidades' AND u.id = p_id))
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;
END;
$$;

CREATE FUNCTION private.notificar_agendamento_alterado()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_local timestamp := clock_timestamp() AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  IF v_local::time >= time '00:02' THEN
    PERFORM private.processar_notificacoes_agendadas(v_local::date, TG_TABLE_NAME, NEW.id);
  END IF;
  RETURN NULL;
END;
$$;

CREATE TRIGGER rotinas_notificar_agendamento
AFTER INSERT OR UPDATE ON public.rotinas
FOR EACH ROW EXECUTE FUNCTION private.notificar_agendamento_alterado();
CREATE TRIGGER aquarios_notificar_agendamento
AFTER INSERT OR UPDATE OF proxima_tpa_prevista ON public.aquarios
FOR EACH ROW EXECUTE FUNCTION private.notificar_agendamento_alterado();
CREATE TRIGGER unidades_notificar_agendamento
AFTER INSERT OR UPDATE OF proxima_manutencao, proxima_calibracao, garantia_ate, instrumento, status, item_id
ON public.itens_unidades FOR EACH ROW EXECUTE FUNCTION private.notificar_agendamento_alterado();

CREATE FUNCTION private.expirar_notificacoes()
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$
  DELETE FROM public.notificacoes WHERE created_at <= now() - interval '7 days';
$$;

REVOKE ALL ON TABLE private.notificacoes_eventos, private.notificacoes_parametros_estado FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.registrar_evento_notificacao(), private.notificar_estoque_baixo(),
  private.parametros_fora_da_faixa(uuid), private.processar_notificacao_parametros(uuid), private.notificar_parametros(),
  private.processar_notificacoes_agendadas(date, text, uuid), private.notificar_agendamento_alterado(),
  private.expirar_notificacoes() FROM PUBLIC, anon, authenticated;

SELECT cron.schedule('controle-aquario-notificacoes-diarias', '2 3 * * *',
  $$SELECT private.processar_notificacoes_agendadas((clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date);$$);
SELECT cron.schedule('controle-aquario-expirar-notificacoes', '* * * * *',
  $$SELECT private.expirar_notificacoes();$$);
