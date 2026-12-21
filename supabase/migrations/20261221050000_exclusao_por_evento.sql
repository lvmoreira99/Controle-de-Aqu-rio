-- O pg_net só envia após o commit. Uma falha no disparo preserva a fila.
CREATE FUNCTION private.exclusao_disparar()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM net.http_post(
      url := 'https://dqtghqqnfcbajqqzdeof.supabase.co/functions/v1/exclusao-conta',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-exclusao-worker', private.exclusao_chave('exclusao_conta_worker')
      ),
      body := '{"acao":"processar"}'::jsonb,
      timeout_milliseconds := 55000
    );
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'Falha no disparo da exclusão de conta (SQLSTATE %)', SQLSTATE;
END;
$$;
REVOKE ALL ON FUNCTION private.exclusao_disparar() FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private.exclusao_avisar_email()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM private.exclusao_disparar();
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.exclusao_avisar_email() FROM PUBLIC, anon, authenticated, service_role;

-- Inclui os recibos de conclusão. Atualizar uma reserva não gera outro disparo.
CREATE TRIGGER exclusao_email_inserido AFTER INSERT ON private.exclusao_emails
FOR EACH ROW EXECUTE FUNCTION private.exclusao_avisar_email();

-- A área logada já processa diretamente, portanto só a confirmação pública precisa disparar.
CREATE OR REPLACE FUNCTION public.ec_confirmar(p_token text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_confirmacao private.exclusao_confirmacoes%ROWTYPE; v_user_id uuid;
BEGIN
  IF p_token IS NULL OR p_token !~ '^[A-Za-z0-9_-]{43,128}$' THEN RETURN false; END IF;
  SELECT user_id INTO v_user_id FROM private.exclusao_confirmacoes
  WHERE token_hash = extensions.digest(p_token, 'sha256') AND expira_em > now();
  IF v_user_id IS NULL THEN RETURN false; END IF;
  PERFORM private.exclusao_lock(v_user_id);
  SELECT * INTO v_confirmacao FROM private.exclusao_confirmacoes
  WHERE token_hash = extensions.digest(p_token, 'sha256') AND expira_em > now()
  FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM auth.users u
    WHERE u.id = v_confirmacao.user_id AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
      AND extensions.hmac(pg_catalog.lower(u.email), private.exclusao_chave('exclusao_conta_dados'), 'sha256') = v_confirmacao.email_hash
  ) THEN RETURN false; END IF;
  PERFORM private.exclusao_iniciar(v_confirmacao.user_id);
  PERFORM private.exclusao_disparar();
  RETURN true;
END;
$function$;

CREATE FUNCTION private.exclusao_recuperar()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_emails integer;
  v_trabalhos integer;
  v_nao_enviados integer;
BEGIN
  DELETE FROM private.exclusao_confirmacoes WHERE expira_em <= now();
  SELECT count(*) INTO v_nao_enviados FROM private.exclusao_emails
  WHERE NOT finalizado AND criado_em <= now() - interval '24 hours';
  IF v_nao_enviados > 0 THEN
    RAISE WARNING 'Solicitações de exclusão expiraram sem processamento: %', v_nao_enviados;
  END IF;
  DELETE FROM private.exclusao_emails WHERE criado_em <= now() - interval '24 hours';

  SELECT count(*) INTO v_emails FROM private.exclusao_emails
  WHERE NOT finalizado AND criado_em > now() - interval '23 hours'
    AND proxima_tentativa <= now() AND (lease_ate IS NULL OR lease_ate < now());
  SELECT count(*) INTO v_trabalhos FROM private.exclusao_trabalhos
  WHERE proxima_tentativa <= now() AND (lease_ate IS NULL OR lease_ate < now());

  -- Cada execução atende até três e-mails e uma conta. Limitar picos após indisponibilidade.
  FOR i IN 1..least(10, greatest((v_emails + 2) / 3, v_trabalhos)) LOOP
    PERFORM private.exclusao_disparar();
  END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION private.exclusao_recuperar() FROM PUBLIC, anon, authenticated, service_role;

SELECT cron.schedule('controle-aquario-exclusao-conta', '0 * * * *',
  'SELECT private.exclusao_recuperar();');
