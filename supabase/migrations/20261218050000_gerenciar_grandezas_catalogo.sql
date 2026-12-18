BEGIN;

CREATE POLICY grandezas_leitura_autenticada ON public.grandezas
  FOR SELECT TO authenticated USING (true);

CREATE FUNCTION public.salvar_item_catalogo_com_grandeza(
  p_id uuid, p_grupo_id uuid, p_nome text, p_id_grandeza bigint
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  item_atual public.catalogo_itens%ROWTYPE;
  novo uuid;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;
  IF p_id IS NOT NULL THEN
    SELECT * INTO item_atual FROM public.catalogo_itens WHERE id = p_id AND user_id = uid FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado.'; END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = p_grupo_id AND user_id = uid) THEN
    RAISE EXCEPTION 'Grupo não encontrado.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.grandezas WHERE id = p_id_grandeza
      AND (ativo OR (p_id IS NOT NULL AND id = item_atual.id_grandeza))
  ) THEN RAISE EXCEPTION 'Selecione uma unidade de medida válida.'; END IF;

  IF p_id IS NULL THEN
    INSERT INTO public.catalogo_itens (user_id, grupo_id, nome, id_grandeza)
    VALUES (uid, p_grupo_id, btrim(p_nome), p_id_grandeza) RETURNING id INTO novo;
    RETURN novo;
  END IF;
  UPDATE public.catalogo_itens SET nome = btrim(p_nome), id_grandeza = p_id_grandeza
    WHERE id = p_id AND user_id = uid;
  UPDATE public.itens SET subcategoria_item = btrim(p_nome)
    WHERE item_catalogo_id = p_id AND user_id = uid;
  RETURN p_id;
END
$function$;

CREATE FUNCTION public.criar_grupo_catalogo_com_grandeza(
  p_nome text, p_item text, p_permite_validade boolean, p_id_grandeza bigint
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  grupo uuid;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;
  IF length(btrim(coalesce(p_item, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe ao menos um item para o grupo.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.grandezas WHERE id = p_id_grandeza AND ativo) THEN
    RAISE EXCEPTION 'Selecione uma unidade de medida válida.';
  END IF;
  INSERT INTO public.grupos_itens (user_id, chave, nome, permite_validade)
  VALUES (uid, 'personalizado_' || replace(gen_random_uuid()::text, '-', ''), btrim(p_nome), coalesce(p_permite_validade, false))
  RETURNING id INTO grupo;
  INSERT INTO public.catalogo_itens (user_id, grupo_id, nome, id_grandeza)
  VALUES (uid, grupo, btrim(p_item), p_id_grandeza);
  RETURN grupo;
END
$function$;

REVOKE ALL ON FUNCTION public.salvar_item_catalogo_com_grandeza(uuid, uuid, text, bigint) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.criar_grupo_catalogo_com_grandeza(text, text, boolean, bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.salvar_item_catalogo_com_grandeza(uuid, uuid, text, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.criar_grupo_catalogo_com_grandeza(text, text, boolean, bigint) TO authenticated;

COMMIT;
