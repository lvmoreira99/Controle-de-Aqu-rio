-- O recibo só fica visível ao worker depois do commit da exclusão.
ALTER TABLE private.exclusao_emails ADD COLUMN conclusao boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.ec_finalizar(p_user_id uuid, p_lease uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_destino text;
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
  DELETE FROM auth.users WHERE id = p_user_id
  RETURNING CASE WHEN email_confirmed_at IS NOT NULL THEN email END INTO v_destino;
  IF NOT FOUND THEN RAISE EXCEPTION 'Conta indisponível'; END IF;
  IF nullif(btrim(v_destino), '') IS NOT NULL THEN
    -- O identificador aleatório evita vincular o recibo a um cadastro futuro.
    INSERT INTO private.exclusao_emails(email_hash, email_cifrado, conclusao)
    VALUES (extensions.gen_random_bytes(32),
      extensions.pgp_sym_encrypt(v_destino, private.exclusao_chave('exclusao_conta_dados'), 'cipher-algo=aes256'),
      true);
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.ec_obter_email()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  IF v_pedido.conclusao THEN
    RETURN jsonb_build_object('tipo', 'conclusao', 'id', v_pedido.id, 'lease', v_lease, 'email', v_email);
  END IF;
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
$function$;
