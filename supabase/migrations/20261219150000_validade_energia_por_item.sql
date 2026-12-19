BEGIN;

UPDATE public.catalogo_itens i
SET tem_validade = true
FROM public.grupos_itens g
WHERE g.id = i.grupo_id AND g.user_id = i.user_id AND g.permite_validade
  AND NOT i.tem_validade;

CREATE OR REPLACE FUNCTION private.inicializar_itens_padrao(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM private.catalogo_itens_padrao() p
    LEFT JOIN public.grandezas unidade ON unidade.sigla = p.sigla AND unidade.ativo
    WHERE unidade.id IS NULL) THEN
    RAISE EXCEPTION 'Grandeza do catálogo inexistente ou inativa.';
  END IF;
  INSERT INTO public.grupos_itens (user_id, chave, nome, icone)
  SELECT p_user_id, p.chave, p.grupo, p.icone FROM private.catalogo_itens_padrao() p
  GROUP BY p.chave, p.grupo, p.icone ON CONFLICT (user_id, chave) DO NOTHING;
  INSERT INTO public.catalogo_itens (user_id, grupo_id, nome, id_grandeza, tem_validade)
  SELECT p_user_id, g.id, p.item, unidade.id, p.validade FROM private.catalogo_itens_padrao() p
  JOIN public.grupos_itens g ON g.user_id = p_user_id AND g.chave = p.chave
  JOIN public.grandezas unidade ON unidade.sigla = p.sigla AND unidade.ativo
  ON CONFLICT (user_id, grupo_id, lower(nome)) DO UPDATE SET id_grandeza = EXCLUDED.id_grandeza;
END
$function$;

CREATE OR REPLACE FUNCTION public.criar_grupo_catalogo_com_grandeza(
  p_nome text, p_item text, p_permite_validade boolean, p_id_grandeza bigint
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE uid uuid := auth.uid(); grupo uuid;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;
  IF length(btrim(coalesce(p_item, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe ao menos um item para o grupo.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.grandezas WHERE id = p_id_grandeza AND ativo) THEN
    RAISE EXCEPTION 'Selecione uma unidade de medida válida.';
  END IF;
  INSERT INTO public.grupos_itens (user_id, chave, nome)
  VALUES (uid, 'personalizado_' || replace(gen_random_uuid()::text, '-', ''), btrim(p_nome))
  RETURNING id INTO grupo;
  INSERT INTO public.catalogo_itens (user_id, grupo_id, nome, id_grandeza, tem_validade)
  VALUES (uid, grupo, btrim(p_item), p_id_grandeza, coalesce(p_permite_validade, false));
  RETURN grupo;
END
$function$;

CREATE OR REPLACE FUNCTION public.criar_catalogo_item(
  p_tipo text, p_nome text, p_pai_id uuid DEFAULT NULL, p_item text DEFAULT NULL,
  p_permite_validade boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE uid uuid := auth.uid(); v_grupo_id uuid; novo uuid;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;
  IF p_tipo = 'grupo' THEN
    IF length(btrim(coalesce(p_item, ''))) NOT BETWEEN 1 AND 150 THEN
      RAISE EXCEPTION 'Informe ao menos um item para o grupo.';
    END IF;
    INSERT INTO public.grupos_itens (user_id, chave, nome)
    VALUES (uid, 'personalizado_' || replace(gen_random_uuid()::text, '-', ''), btrim(p_nome))
    RETURNING id INTO v_grupo_id;
    INSERT INTO public.catalogo_itens (user_id, grupo_id, nome, tem_validade)
    VALUES (uid, v_grupo_id, btrim(p_item), coalesce(p_permite_validade, false));
    RETURN v_grupo_id;
  ELSIF p_tipo = 'item' THEN
    IF p_pai_id IS NULL THEN RAISE EXCEPTION 'Selecione um grupo.'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = p_pai_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Grupo não encontrado.';
    END IF;
    INSERT INTO public.catalogo_itens (user_id, grupo_id, nome)
    VALUES (uid, p_pai_id, btrim(p_nome)) RETURNING id INTO novo;
    RETURN novo;
  END IF;
  RAISE EXCEPTION 'Tipo de catálogo inválido.';
END
$function$;

DROP FUNCTION public.salvar_item_catalogo_com_grandeza(uuid, uuid, text, bigint);
CREATE FUNCTION public.salvar_item_catalogo_com_grandeza(
  p_id uuid, p_grupo_id uuid, p_nome text, p_id_grandeza bigint,
  p_tem_validade boolean, p_usa_energia boolean
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE uid uuid := auth.uid(); item_atual public.catalogo_itens%ROWTYPE; novo uuid;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;
  IF p_tem_validade IS NULL OR p_usa_energia IS NULL THEN RAISE EXCEPTION 'Informe as opções do item.'; END IF;
  IF p_id IS NOT NULL THEN
    SELECT * INTO item_atual FROM public.catalogo_itens WHERE id = p_id AND user_id = uid FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado.'; END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = p_grupo_id AND user_id = uid) THEN
    RAISE EXCEPTION 'Grupo não encontrado.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.grandezas WHERE id = p_id_grandeza
    AND (ativo OR (p_id IS NOT NULL AND id = item_atual.id_grandeza))) THEN
    RAISE EXCEPTION 'Selecione uma unidade de medida válida.';
  END IF;
  IF p_id IS NULL THEN
    INSERT INTO public.catalogo_itens (user_id, grupo_id, nome, id_grandeza, tem_validade, usa_energia)
    VALUES (uid, p_grupo_id, btrim(p_nome), p_id_grandeza, p_tem_validade, p_usa_energia)
    RETURNING id INTO novo;
    RETURN novo;
  END IF;
  UPDATE public.catalogo_itens SET nome = btrim(p_nome), id_grandeza = p_id_grandeza,
    tem_validade = p_tem_validade, usa_energia = p_usa_energia WHERE id = p_id AND user_id = uid;
  UPDATE public.itens SET subcategoria_item = btrim(p_nome) WHERE item_catalogo_id = p_id AND user_id = uid;
  RETURN p_id;
END
$function$;
REVOKE ALL ON FUNCTION public.salvar_item_catalogo_com_grandeza(uuid, uuid, text, bigint, boolean, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.salvar_item_catalogo_com_grandeza(uuid, uuid, text, bigint, boolean, boolean) TO authenticated;

CREATE OR REPLACE FUNCTION private.validar_referencias_item_catalogo()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE uid uuid := coalesce(NEW.user_id, auth.uid());
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'Autenticação obrigatória.'; END IF;
  IF NEW.grupo_catalogo_id IS NULL OR NEW.item_catalogo_id IS NULL THEN
    RAISE EXCEPTION 'Selecione um grupo e um item do catálogo.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.catalogo_itens i
    JOIN public.grupos_itens g ON g.id = i.grupo_id AND g.user_id = i.user_id
    WHERE i.id = NEW.item_catalogo_id AND i.user_id = uid AND g.id = NEW.grupo_catalogo_id
  ) THEN RAISE EXCEPTION 'A combinação de grupo e item é inválida.'; END IF;
  IF NEW.marca_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.marcas WHERE id = NEW.marca_id AND user_id = uid
  ) THEN RAISE EXCEPTION 'Marca não encontrada.'; END IF;
  IF NEW.data_validade IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.catalogo_itens WHERE id = NEW.item_catalogo_id AND user_id = uid AND tem_validade
  ) THEN
    IF TG_OP = 'INSERT' THEN RAISE EXCEPTION 'Este item não permite controle de validade.'; END IF;
    IF NEW.item_catalogo_id IS DISTINCT FROM OLD.item_catalogo_id
      OR NEW.data_validade IS DISTINCT FROM OLD.data_validade THEN
      RAISE EXCEPTION 'Este item não permite controle de validade.';
    END IF;
  END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.processar_validade_itens()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date; total integer;
BEGIN
  WITH saldos_validade AS (
    SELECT i.id AS item_id, i.user_id, i.aquario_id, i.subcategoria_item, i.marca, i.unidade_medida,
      i.data_validade AS validade, NULL::uuid AS lote_id, sum(s.quantidade) AS quantidade
    FROM public.itens i
    JOIN public.catalogo_itens c ON c.id = i.item_catalogo_id AND c.user_id = i.user_id AND c.tem_validade
    JOIN public.itens_estoque_saldos s ON s.item_id = i.id AND s.user_id = i.user_id
    WHERE i.natureza_estoque = 'consumivel' AND i.status <> 'descartado'
      AND i.data_validade IN (hoje, hoje + 5) AND s.lote_id IS NULL
    GROUP BY i.id HAVING sum(s.quantidade) > 0
    UNION ALL
    SELECT i.id, i.user_id, i.aquario_id, i.subcategoria_item, i.marca, i.unidade_medida, l.validade, l.id, sum(s.quantidade)
    FROM public.itens i
    JOIN public.catalogo_itens c ON c.id = i.item_catalogo_id AND c.user_id = i.user_id AND c.tem_validade
    JOIN public.itens_estoque_lotes l ON l.item_id = i.id AND l.user_id = i.user_id
    JOIN public.itens_estoque_saldos s ON s.item_id = i.id AND s.lote_id = l.id AND s.user_id = i.user_id
    WHERE i.natureza_estoque = 'consumivel' AND i.status <> 'descartado' AND l.validade IN (hoje, hoje + 5)
    GROUP BY i.id, l.id HAVING sum(s.quantidade) > 0
  )
  INSERT INTO public.notificacoes(user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT user_id,
    CASE WHEN validade = hoje THEN 'item_validade_hoje' ELSE 'item_validade_proxima' END,
    CASE WHEN validade = hoje THEN 'Vence hoje — ' ELSE 'Próximo do vencimento — ' END || subcategoria_item,
    format('%s%s vence em %s. Saldo disponível: %s %s.', subcategoria_item,
      CASE WHEN nullif(btrim(marca), '') IS NULL THEN '' ELSE ' · ' || marca END,
      to_char(validade, 'DD/MM/YYYY'), quantidade, unidade_medida),
    aquario_id,
    'validade:' || coalesce(lote_id::text, 'item:' || item_id::text) || ':' || validade::text || ':' ||
      CASE WHEN validade = hoje THEN 'hoje' ELSE '5dias' END,
    jsonb_build_object('item_id', item_id, 'lote_id', lote_id, 'validade', validade)
  FROM saldos_validade ON CONFLICT (user_id, dedupe_key) DO NOTHING;
  GET DIAGNOSTICS total = ROW_COUNT;
  RETURN total;
END
$function$;

COMMIT;
