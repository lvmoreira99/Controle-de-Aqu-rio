-- A exclusão física é executada pela API do Storage, nunca por DELETE em storage.objects.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'exclusao_conta_dados') THEN
    PERFORM vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'exclusao_conta_dados');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'exclusao_conta_worker') THEN
    PERFORM vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'exclusao_conta_worker');
  END IF;
END;
$$;

CREATE TABLE private.exclusao_emails (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email_hash bytea NOT NULL,
  email_cifrado bytea,
  token_cifrado bytea,
  criado_em timestamptz NOT NULL DEFAULT now(),
  proxima_tentativa timestamptz NOT NULL DEFAULT now(),
  lease uuid,
  lease_ate timestamptz,
  finalizado boolean NOT NULL DEFAULT false
);
CREATE INDEX exclusao_emails_hash_data ON private.exclusao_emails (email_hash, criado_em DESC);
CREATE INDEX exclusao_emails_pendentes ON private.exclusao_emails (proxima_tentativa) WHERE NOT finalizado;
ALTER TABLE private.exclusao_emails ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.exclusao_emails FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE private.exclusao_confirmacoes (
  pedido_id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  email_hash bytea NOT NULL,
  token_hash bytea NOT NULL UNIQUE,
  expira_em timestamptz NOT NULL
);
CREATE INDEX exclusao_confirmacoes_usuario ON private.exclusao_confirmacoes (user_id);
ALTER TABLE private.exclusao_confirmacoes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.exclusao_confirmacoes FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE private.exclusao_trabalhos (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  criado_em timestamptz NOT NULL DEFAULT now(),
  proxima_tentativa timestamptz NOT NULL DEFAULT now(),
  lease uuid,
  lease_ate timestamptz,
  tentativas integer NOT NULL DEFAULT 0
);
ALTER TABLE private.exclusao_trabalhos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.exclusao_trabalhos FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private.exclusao_chave(p_nome text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_chave text;
BEGIN
  SELECT decrypted_secret INTO STRICT v_chave FROM vault.decrypted_secrets WHERE name = p_nome;
  RETURN v_chave;
END;
$$;
REVOKE ALL ON FUNCTION private.exclusao_chave(text) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private.exclusao_lock(p_user_id uuid)
RETURNS void LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('exclusao-conta:' || p_user_id::text, 0));
$$;
REVOKE ALL ON FUNCTION private.exclusao_lock(uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.profile_ok()
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN RETURN false; END IF;
  PERFORM private.exclusao_lock(v_user_id);
  IF EXISTS (SELECT 1 FROM private.exclusao_trabalhos WHERE user_id = v_user_id) THEN
    RAISE EXCEPTION 'A exclusão da sua conta está em andamento.';
  END IF;
  RETURN EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_user_id AND status_conta = 'ativo' AND cadastro_completo
  );
END;
$$;

CREATE FUNCTION public.ec_enfileirar_email(p_email text, p_token text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_chave text := private.exclusao_chave('exclusao_conta_dados');
  v_email text := pg_catalog.lower(pg_catalog.btrim(p_email));
  v_hash bytea;
BEGIN
  IF v_email IS NULL OR length(v_email) < 3 OR length(v_email) > 254
     OR p_token IS NULL OR p_token !~ '^[A-Za-z0-9_-]{43,128}$' THEN
    RAISE EXCEPTION 'Solicitação inválida';
  END IF;
  v_hash := extensions.hmac(v_email, v_chave, 'sha256');
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(encode(v_hash, 'hex'), 0));
  IF EXISTS (
    SELECT 1 FROM private.exclusao_emails
    WHERE email_hash = v_hash AND criado_em > now() - interval '15 minutes'
  ) THEN RETURN; END IF;
  IF (SELECT count(*) FROM private.exclusao_emails WHERE criado_em > now() - interval '1 hour') >= 120
     OR (SELECT count(*) FROM private.exclusao_emails WHERE criado_em > now() - interval '24 hours') >= 500 THEN
    RAISE EXCEPTION 'Limite de solicitações atingido';
  END IF;
  INSERT INTO private.exclusao_emails(email_hash, email_cifrado, token_cifrado)
  VALUES (
    v_hash,
    extensions.pgp_sym_encrypt(v_email, v_chave, 'cipher-algo=aes256'),
    extensions.pgp_sym_encrypt(p_token, v_chave, 'cipher-algo=aes256')
  );
END;
$$;

CREATE FUNCTION public.ec_obter_email()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_pedido private.exclusao_emails%ROWTYPE;
  v_chave text := private.exclusao_chave('exclusao_conta_dados');
  v_email text;
  v_token text;
  v_user_id uuid;
  v_contas integer;
  v_lease uuid := gen_random_uuid();
BEGIN
  SELECT * INTO v_pedido FROM private.exclusao_emails
  WHERE NOT finalizado AND criado_em > now() - interval '23 hours'
    AND proxima_tentativa <= now() AND (lease_ate IS NULL OR lease_ate < now())
  ORDER BY criado_em FOR UPDATE SKIP LOCKED LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  UPDATE private.exclusao_emails SET lease = v_lease, lease_ate = now() + interval '5 minutes'
  WHERE id = v_pedido.id;
  v_email := extensions.pgp_sym_decrypt(v_pedido.email_cifrado, v_chave);
  v_token := extensions.pgp_sym_decrypt(v_pedido.token_cifrado, v_chave);
  SELECT count(*), min(id::text)::uuid INTO v_contas, v_user_id FROM auth.users
  WHERE pg_catalog.lower(email) = v_email AND email_confirmed_at IS NOT NULL AND deleted_at IS NULL;
  IF v_contas <> 1 OR EXISTS (SELECT 1 FROM private.exclusao_trabalhos WHERE user_id = v_user_id) THEN
    IF v_contas > 1 THEN RAISE WARNING 'Solicitação de exclusão com endereço ambíguo'; END IF;
    UPDATE private.exclusao_emails SET finalizado = true, email_cifrado = NULL, token_cifrado = NULL,
      lease = NULL, lease_ate = NULL WHERE id = v_pedido.id;
    RETURN jsonb_build_object('tipo', 'ignorado');
  END IF;
  INSERT INTO private.exclusao_confirmacoes(pedido_id, user_id, email_hash, token_hash, expira_em)
  VALUES (v_pedido.id, v_user_id, v_pedido.email_hash, extensions.digest(v_token, 'sha256'),
          v_pedido.criado_em + interval '24 hours')
  ON CONFLICT (pedido_id) DO NOTHING;
  RETURN jsonb_build_object('tipo', 'enviar', 'id', v_pedido.id, 'lease', v_lease,
                            'email', v_email, 'token', v_token);
END;
$$;

CREATE FUNCTION public.ec_resultado_email(p_id uuid, p_lease uuid, p_sucesso boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  UPDATE private.exclusao_emails
  SET finalizado = p_sucesso,
      email_cifrado = CASE WHEN p_sucesso THEN NULL ELSE email_cifrado END,
      token_cifrado = CASE WHEN p_sucesso THEN NULL ELSE token_cifrado END,
      lease = NULL, lease_ate = NULL,
      proxima_tentativa = now() + interval '5 minutes'
  WHERE id = p_id AND lease = p_lease AND lease_ate > now() AND NOT finalizado;
  IF NOT FOUND THEN RAISE EXCEPTION 'Reserva de envio inválida'; END IF;
END;
$$;

CREATE FUNCTION private.exclusao_iniciar(p_user_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM private.exclusao_lock(p_user_id);
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user_id AND deleted_at IS NULL) THEN
    RAISE EXCEPTION 'Conta indisponível';
  END IF;
  INSERT INTO private.exclusao_trabalhos(user_id) VALUES (p_user_id) ON CONFLICT DO NOTHING;
  DELETE FROM private.exclusao_confirmacoes WHERE user_id = p_user_id;
  DELETE FROM private.exclusao_emails
  WHERE email_hash = (
    SELECT extensions.hmac(pg_catalog.lower(email), private.exclusao_chave('exclusao_conta_dados'), 'sha256')
    FROM auth.users WHERE id = p_user_id
  );
END;
$$;
REVOKE ALL ON FUNCTION private.exclusao_iniciar(uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.ec_iniciar(p_user_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM private.exclusao_iniciar(p_user_id);
END;
$$;

CREATE FUNCTION public.ec_confirmar(p_token text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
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
  RETURN true;
END;
$$;

CREATE FUNCTION public.ec_obter_trabalho(p_user_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_trabalho private.exclusao_trabalhos%ROWTYPE; v_lease uuid := gen_random_uuid();
BEGIN
  SELECT * INTO v_trabalho FROM private.exclusao_trabalhos
  WHERE (p_user_id IS NULL OR user_id = p_user_id)
    AND proxima_tentativa <= now() AND (lease_ate IS NULL OR lease_ate < now())
  ORDER BY criado_em FOR UPDATE SKIP LOCKED LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  UPDATE private.exclusao_trabalhos
  SET lease = v_lease, lease_ate = now() + interval '5 minutes', tentativas = tentativas + 1
  WHERE user_id = v_trabalho.user_id;
  RETURN jsonb_build_object('user_id', v_trabalho.user_id, 'lease', v_lease);
END;
$$;

CREATE FUNCTION private.exclusao_verificar_lease(p_user_id uuid, p_lease uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM private.exclusao_trabalhos
    WHERE user_id = p_user_id AND lease = p_lease AND lease_ate > now()
  ) THEN RAISE EXCEPTION 'Reserva de exclusão inválida'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION private.exclusao_verificar_lease(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.ec_listar_arquivos(p_user_id uuid, p_lease uuid)
RETURNS TABLE(nome text) LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM private.exclusao_verificar_lease(p_user_id, p_lease);
  IF EXISTS (
    SELECT 1 FROM storage.objects o
    WHERE (o.owner_id = p_user_id::text OR pg_catalog.split_part(o.name, '/', 1) = p_user_id::text)
      AND (o.bucket_id IS DISTINCT FROM 'aquamanager-media'
        OR o.owner_id IS DISTINCT FROM p_user_id::text
        OR o.name NOT LIKE p_user_id::text || '/%')
  ) THEN RAISE EXCEPTION 'Arquivo com propriedade ou caminho inconsistente'; END IF;
  RETURN QUERY SELECT o.name FROM storage.objects o
  WHERE o.bucket_id = 'aquamanager-media' AND o.owner_id = p_user_id::text
    AND o.name LIKE p_user_id::text || '/%'
  ORDER BY o.name LIMIT 100;
END;
$$;

CREATE FUNCTION public.ec_finalizar(p_user_id uuid, p_lease uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM private.exclusao_lock(p_user_id);
  PERFORM private.exclusao_verificar_lease(p_user_id, p_lease);
  IF EXISTS (
    SELECT 1 FROM storage.objects o
    WHERE o.owner_id = p_user_id::text OR pg_catalog.split_part(o.name, '/', 1) = p_user_id::text
  ) THEN RAISE EXCEPTION 'Existem arquivos pendentes'; END IF;
  IF EXISTS (
    SELECT 1 FROM storage.s3_multipart_uploads u
    WHERE u.owner_id = p_user_id::text OR pg_catalog.split_part(u.key, '/', 1) = p_user_id::text
  ) OR EXISTS (
    SELECT 1 FROM storage.s3_multipart_uploads_parts p
    WHERE p.owner_id = p_user_id::text OR pg_catalog.split_part(p.key, '/', 1) = p_user_id::text
  ) THEN RAISE EXCEPTION 'Existem envios de arquivos pendentes'; END IF;
  IF EXISTS (
    SELECT 1 FROM storage.buckets b WHERE b.owner_id = p_user_id::text OR b.owner = p_user_id
  ) THEN RAISE EXCEPTION 'Existe um bucket de propriedade da conta'; END IF;
  DELETE FROM private.exclusao_emails
  WHERE email_hash = (
    SELECT extensions.hmac(pg_catalog.lower(email), private.exclusao_chave('exclusao_conta_dados'), 'sha256')
    FROM auth.users WHERE id = p_user_id
  );
  DELETE FROM auth.refresh_tokens WHERE user_id = p_user_id::text;
  DELETE FROM auth.flow_state WHERE user_id = p_user_id OR linking_target_id = p_user_id;
  DELETE FROM auth.scim_users WHERE user_id = p_user_id;
  DELETE FROM auth.users WHERE id = p_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Conta indisponível'; END IF;
END;
$$;

CREATE FUNCTION public.ec_falhar(p_user_id uuid, p_lease uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  UPDATE private.exclusao_trabalhos SET lease = NULL, lease_ate = NULL,
    proxima_tentativa = now() + interval '5 minutes'
  WHERE user_id = p_user_id AND lease = p_lease AND lease_ate > now();
  IF NOT FOUND THEN RAISE EXCEPTION 'Reserva de exclusão inválida'; END IF;
END;
$$;

CREATE FUNCTION public.ec_validar_worker(p_chave text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p_chave IS NOT NULL AND p_chave = private.exclusao_chave('exclusao_conta_worker');
$$;

REVOKE ALL ON FUNCTION public.ec_enfileirar_email(text, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_obter_email() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_resultado_email(uuid, uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_iniciar(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_confirmar(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_obter_trabalho(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_listar_arquivos(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_finalizar(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_falhar(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.ec_validar_worker(text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ec_enfileirar_email(text, text), public.ec_obter_email(),
  public.ec_resultado_email(uuid, uuid, boolean), public.ec_iniciar(uuid), public.ec_confirmar(text),
  public.ec_obter_trabalho(uuid), public.ec_listar_arquivos(uuid, uuid), public.ec_finalizar(uuid, uuid),
  public.ec_falhar(uuid, uuid), public.ec_validar_worker(text) TO service_role;

CREATE OR REPLACE FUNCTION public.excluir_minha_conta()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Atualize o aplicativo antes de solicitar a exclusão da conta.';
END;
$$;

SELECT cron.schedule(
  'controle-aquario-exclusao-conta', '* * * * *',
  $cron$
    SELECT net.http_post(
      url := 'https://dqtghqqnfcbajqqzdeof.supabase.co/functions/v1/exclusao-conta',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-exclusao-worker', private.exclusao_chave('exclusao_conta_worker')
      ),
      body := '{"acao":"processar"}'::jsonb,
      timeout_milliseconds := 55000
    );
    DELETE FROM private.exclusao_confirmacoes WHERE expira_em < now();
    DO $limpeza$
    DECLARE v_nao_enviados integer;
    BEGIN
      SELECT count(*) INTO v_nao_enviados FROM private.exclusao_emails
      WHERE NOT finalizado AND criado_em < now() - interval '24 hours';
      IF v_nao_enviados > 0 THEN
        RAISE WARNING 'Solicitações de exclusão expiraram sem processamento: %', v_nao_enviados;
      END IF;
      DELETE FROM private.exclusao_emails WHERE criado_em < now() - interval '24 hours';
    END
    $limpeza$;
  $cron$
);
