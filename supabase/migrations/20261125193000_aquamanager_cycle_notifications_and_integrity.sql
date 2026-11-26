CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

ALTER TABLE public.aquarios
  DROP COLUMN IF EXISTS descricao_filtragem,
  DROP CONSTRAINT IF EXISTS aquarios_tipo_filtragem_check,
  ADD COLUMN IF NOT EXISTS custo_aquisicao numeric NOT NULL DEFAULT 0;

ALTER TABLE public.aquarios
  ADD CONSTRAINT aquarios_tipo_filtragem_check
  CHECK (tipo_filtragem IN ('Canister', 'Hang-On', 'Sump')),
  ADD CONSTRAINT aquarios_custo_aquisicao_check CHECK (custo_aquisicao >= 0);

ALTER TABLE public.itens
  ADD CONSTRAINT itens_dimensoes_consistencia_check
  CHECK (
    (tem_dimensao AND comprimento_cm IS NOT NULL AND largura_cm IS NOT NULL AND altura_cm IS NOT NULL)
    OR
    (NOT tem_dimensao AND comprimento_cm IS NULL AND largura_cm IS NULL AND altura_cm IS NULL)
  );

ALTER TABLE public.fauna
  DROP CONSTRAINT IF EXISTS fauna_categoria_fauna_check,
  DROP CONSTRAINT IF EXISTS fauna_tipo_entrada_check;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.fauna
    WHERE categoria_fauna NOT IN ('peixe', 'coral', 'invertebrado', 'planta', 'anfibio', 'reptil')
  ) THEN
    RAISE EXCEPTION 'Há categorias de fauna sem mapeamento para as opções atuais; migração cancelada para preservar os registros.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.fauna
    WHERE tipo_entrada NOT IN ('coleta_natureza', 'compra', 'doacao', 'nascimento', 'resgate_reabilitacao', 'troca')
      AND tipo_entrada <> 'doacao_recebida'
  ) THEN
    RAISE EXCEPTION 'Há tipos de entrada da fauna sem mapeamento para as opções atuais; migração cancelada para preservar os registros.';
  END IF;
END;
$$;

UPDATE public.fauna
SET tipo_entrada = 'doacao'
WHERE tipo_entrada = 'doacao_recebida';

ALTER TABLE public.fauna
  ALTER COLUMN aquario_id SET NOT NULL,
  ADD CONSTRAINT fauna_categoria_fauna_check
    CHECK (categoria_fauna IN ('peixe', 'coral', 'invertebrado', 'planta', 'anfibio', 'reptil')),
  ADD CONSTRAINT fauna_tipo_entrada_check
    CHECK (tipo_entrada IN ('coleta_natureza', 'compra', 'doacao', 'nascimento', 'resgate_reabilitacao', 'troca'));

ALTER TABLE public.fauna
  DROP CONSTRAINT fauna_aquario_id_fkey,
  ADD CONSTRAINT fauna_aquario_id_fkey
    FOREIGN KEY (aquario_id) REFERENCES public.aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.itens
  DROP CONSTRAINT itens_aquario_id_fkey,
  ADD CONSTRAINT itens_aquario_id_fkey
    FOREIGN KEY (aquario_id) REFERENCES public.aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.custos_manutencao
  DROP CONSTRAINT custos_manutencao_aquario_id_fkey,
  ADD CONSTRAINT custos_manutencao_aquario_id_fkey
    FOREIGN KEY (aquario_id) REFERENCES public.aquarios(id) ON DELETE CASCADE;

CREATE TABLE public.notificacoes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  tipo text NOT NULL,
  titulo text NOT NULL,
  mensagem text NOT NULL,
  aquario_id uuid REFERENCES public.aquarios(id) ON DELETE SET NULL,
  dedupe_key text NOT NULL,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz,
  CONSTRAINT notificacoes_tipo_check CHECK (tipo IN ('ciclagem_concluida')),
  CONSTRAINT notificacoes_metadata_check CHECK (jsonb_typeof(metadata) = 'object'),
  CONSTRAINT notificacoes_user_dedupe_key UNIQUE (user_id, dedupe_key)
);

CREATE INDEX notificacoes_unread_user_created_idx
  ON public.notificacoes (user_id, created_at DESC)
  WHERE read_at IS NULL;

ALTER TABLE public.notificacoes ENABLE ROW LEVEL SECURITY;

CREATE POLICY notificacoes_select_own
  ON public.notificacoes
  FOR SELECT
  TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());

CREATE POLICY notificacoes_update_own
  ON public.notificacoes
  FOR UPDATE
  TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok())
  WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok());

CREATE POLICY notificacoes_delete_own
  ON public.notificacoes
  FOR DELETE
  TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());

CREATE TABLE public.push_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  endpoint text NOT NULL UNIQUE,
  p256dh text NOT NULL,
  auth_key text NOT NULL,
  expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT push_subscriptions_endpoint_check CHECK (length(btrim(endpoint)) > 0),
  CONSTRAINT push_subscriptions_keys_check CHECK (length(btrim(p256dh)) > 0 AND length(btrim(auth_key)) > 0)
);

CREATE INDEX push_subscriptions_user_id_idx ON public.push_subscriptions (user_id);
ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;

CREATE POLICY push_subscriptions_select_own
  ON public.push_subscriptions
  FOR SELECT
  TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());

CREATE POLICY push_subscriptions_insert_own
  ON public.push_subscriptions
  FOR INSERT
  TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok());

CREATE POLICY push_subscriptions_update_own
  ON public.push_subscriptions
  FOR UPDATE
  TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok())
  WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok());

CREATE POLICY push_subscriptions_delete_own
  ON public.push_subscriptions
  FOR DELETE
  TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());

CREATE OR REPLACE FUNCTION private.apply_aquario_cycle_rule()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'em_ciclagem' THEN
    IF NEW.data_montagem <=
      ((clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date
        - (CASE WHEN NEW.categoria_agua = 'doce' THEN 45 ELSE 60 END)) THEN
      NEW.status := 'ativo';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS aquarios_apply_cycle_rule ON public.aquarios;
CREATE TRIGGER aquarios_apply_cycle_rule
  BEFORE INSERT OR UPDATE OF data_montagem, categoria_agua, status
  ON public.aquarios
  FOR EACH ROW
  EXECUTE FUNCTION private.apply_aquario_cycle_rule();

CREATE OR REPLACE FUNCTION public.processar_ciclagem_aquarios()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_data_local date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_total integer;
BEGIN
  WITH concluidos AS (
    UPDATE public.aquarios
    SET status = 'ativo'
    WHERE status = 'em_ciclagem'
      AND data_montagem <= v_data_local - (CASE WHEN categoria_agua = 'doce' THEN 45 ELSE 60 END)
    RETURNING user_id, id, nome, data_montagem
  )
  INSERT INTO public.notificacoes (
    user_id,
    tipo,
    titulo,
    mensagem,
    aquario_id,
    dedupe_key,
    metadata
  )
  SELECT
    user_id,
    'ciclagem_concluida',
    'Ciclagem concluída',
    format(
      'O aquário %s, iniciado em %s, concluiu o período mínimo de ciclagem e agora está ativo.',
      nome,
      to_char(data_montagem, 'DD/MM/YYYY')
    ),
    id,
    'ciclagem:' || id::text || ':' || data_montagem::text,
    jsonb_build_object('aquario_id', id, 'nome', nome, 'data_montagem', data_montagem)
  FROM concluidos
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;

  GET DIAGNOSTICS v_total = ROW_COUNT;
  RETURN v_total;
END;
$$;

REVOKE ALL ON FUNCTION public.processar_ciclagem_aquarios() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.dispatch_push_notificacao()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_subscriptions jsonb;
  v_webhook_secret text;
BEGIN
  SELECT jsonb_agg(
    jsonb_build_object(
      'endpoint', endpoint,
      'expirationTime', CASE WHEN expires_at IS NULL THEN NULL ELSE (extract(epoch FROM expires_at) * 1000)::bigint END,
      'keys', jsonb_build_object('p256dh', p256dh, 'auth', auth_key)
    )
    ORDER BY created_at DESC
  )
  INTO v_subscriptions
  FROM (
    SELECT endpoint, expires_at, p256dh, auth_key, created_at
    FROM public.push_subscriptions
    WHERE user_id = NEW.user_id
      AND (expires_at IS NULL OR expires_at > now())
    ORDER BY created_at DESC
    LIMIT 20
  ) subscriptions;

  IF v_subscriptions IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT decrypted_secret
  INTO v_webhook_secret
  FROM vault.decrypted_secrets
  WHERE name = 'aquamanager_push_webhook_secret';

  IF v_webhook_secret IS NULL THEN
    RAISE WARNING 'Notificação persistente criada, mas o envio push está desativado: segredo webhook não configurado.';
    RETURN NEW;
  END IF;

  PERFORM net.http_post(
    url := 'https://dqtghqqnfcbajqqzdeof.supabase.co/functions/v1/dispatch-push',
    body := jsonb_build_object(
      'title', NEW.titulo,
      'message', NEW.mensagem,
      'url', '/#aquarios',
      'subscriptions', v_subscriptions
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-aquamanager-webhook-secret', v_webhook_secret
    ),
    timeout_milliseconds := 5000
  );

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.dispatch_push_notificacao() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS notificacoes_dispatch_push ON public.notificacoes;
CREATE TRIGGER notificacoes_dispatch_push
  AFTER INSERT ON public.notificacoes
  FOR EACH ROW
  WHEN (NEW.tipo = 'ciclagem_concluida')
  EXECUTE FUNCTION private.dispatch_push_notificacao();

CREATE OR REPLACE FUNCTION public.excluir_aquario(
  p_aquario_id uuid,
  p_destino_id uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Autenticação obrigatória.';
  END IF;

  PERFORM 1
  FROM public.aquarios
  WHERE id = p_aquario_id
    AND user_id = v_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Aquário não encontrado ou sem permissão.';
  END IF;

  IF p_destino_id IS NOT NULL THEN
    IF p_destino_id = p_aquario_id OR NOT EXISTS (
      SELECT 1
      FROM public.aquarios
      WHERE id = p_destino_id
        AND user_id = v_user_id
    ) THEN
      RAISE EXCEPTION 'Aquário de destino inválido.';
    END IF;

    UPDATE public.fauna
    SET aquario_id = p_destino_id
    WHERE aquario_id = p_aquario_id
      AND user_id = v_user_id;

    UPDATE public.itens
    SET aquario_id = p_destino_id
    WHERE aquario_id = p_aquario_id
      AND user_id = v_user_id;
  END IF;

  DELETE FROM public.aquarios
  WHERE id = p_aquario_id
    AND user_id = v_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.excluir_aquario(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.excluir_aquario(uuid, uuid) TO authenticated;

DROP POLICY IF EXISTS own_delete ON public.aquarios;

CREATE INDEX aquario_galeria_user_id_idx ON public.aquario_galeria (user_id);
CREATE INDEX aquario_galeria_aquario_id_idx ON public.aquario_galeria (aquario_id);
CREATE INDEX aquarios_user_id_idx ON public.aquarios (user_id);
CREATE INDEX cronogramas_manutencao_user_id_idx ON public.cronogramas_manutencao (user_id);
CREATE INDEX cronogramas_manutencao_aquario_id_idx ON public.cronogramas_manutencao (aquario_id);
CREATE INDEX custos_manutencao_user_id_idx ON public.custos_manutencao (user_id);
CREATE INDEX custos_manutencao_aquario_id_idx ON public.custos_manutencao (aquario_id);
CREATE INDEX custos_manutencao_cronograma_id_idx ON public.custos_manutencao (cronograma_id);
CREATE INDEX faixas_ideais_parametros_user_id_idx ON public.faixas_ideais_parametros (user_id);
CREATE INDEX fauna_user_id_idx ON public.fauna (user_id);
CREATE INDEX fauna_aquario_id_idx ON public.fauna (aquario_id);
CREATE INDEX fauna_movimentacoes_log_user_id_idx ON public.fauna_movimentacoes_log (user_id);
CREATE INDEX fauna_movimentacoes_log_fauna_id_idx ON public.fauna_movimentacoes_log (fauna_id);
CREATE INDEX itens_user_id_idx ON public.itens (user_id);
CREATE INDEX itens_aquario_id_idx ON public.itens (aquario_id);
CREATE INDEX itens_historico_compras_user_id_idx ON public.itens_historico_compras (user_id);
CREATE INDEX itens_historico_compras_item_id_idx ON public.itens_historico_compras (item_id);
CREATE INDEX itens_movimentacoes_log_user_id_idx ON public.itens_movimentacoes_log (user_id);
CREATE INDEX itens_movimentacoes_log_item_id_idx ON public.itens_movimentacoes_log (item_id);
CREATE INDEX parametros_agua_user_id_idx ON public.parametros_agua (user_id);
CREATE INDEX parametros_agua_aquario_id_idx ON public.parametros_agua (aquario_id);

SELECT cron.unschedule(jobid)
FROM cron.job
WHERE jobname = 'aquamanager-complete-cycling-daily';

SELECT cron.schedule(
  'aquamanager-complete-cycling-daily',
  '0 3 * * *',
  'SELECT public.processar_ciclagem_aquarios();'
);
