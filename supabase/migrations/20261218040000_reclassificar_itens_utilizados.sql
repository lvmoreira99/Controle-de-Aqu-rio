BEGIN;

LOCK TABLE public.grupos_itens, public.catalogo_itens, public.itens
  IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.grandezas IN SHARE MODE;

CREATE TEMP TABLE reclassificacao_mapeamentos (
  grupo_origem text, item_origem text, grupo_destino text, item_destino text, sigla text
) ON COMMIT DROP;

INSERT INTO reclassificacao_mapeamentos VALUES
  ('alimentacao', 'Pellets de fundo', 'alimentacao', 'Ração Grãos', 'G'),
  ('hardscape_substratos', 'Outras raízes', 'hardscape_substratos', 'Raízes', 'UN'),
  ('quimicos_suplementos', 'Aceleradores biológicos', 'quimicos_suplementos', 'Acelerador biológico', 'ML'),
  ('quimicos_suplementos', 'Condicionadores', 'quimicos_suplementos', 'Condicionador', 'ML'),
  ('quimicos_suplementos', 'Labcon Ictio', 'testes_medicao', 'Cálcio', 'UN');

CREATE TEMP TABLE reclassificacao_catalogos ON COMMIT DROP AS
SELECT origem.id AS origem_id, origem.user_id, destino.id AS destino_id,
       grupo_destino.id AS grupo_destino_id, unidade.id AS unidade_id
FROM reclassificacao_mapeamentos m
JOIN public.grupos_itens grupo_origem ON grupo_origem.chave = m.grupo_origem
JOIN public.catalogo_itens origem ON origem.grupo_id = grupo_origem.id
  AND origem.user_id = grupo_origem.user_id AND origem.nome = m.item_origem
  AND origem.id_grandeza IS NULL
LEFT JOIN public.grupos_itens grupo_destino ON grupo_destino.user_id = origem.user_id
  AND grupo_destino.chave = m.grupo_destino
LEFT JOIN public.catalogo_itens destino ON destino.user_id = origem.user_id
  AND destino.grupo_id = grupo_destino.id AND destino.nome = m.item_destino
LEFT JOIN public.grandezas unidade ON unidade.id = destino.id_grandeza AND unidade.sigla = m.sigla;

DO $validacao$
BEGIN
  IF EXISTS (
    SELECT 1 FROM reclassificacao_catalogos c
    WHERE c.destino_id IS NULL OR c.grupo_destino_id IS NULL OR c.unidade_id IS NULL
  ) THEN
    RAISE EXCEPTION 'Destino ou grandeza da reclassificação não encontrado.';
  END IF;
END
$validacao$;

CREATE TEMP TABLE reclassificacao_itens ON COMMIT DROP AS
SELECT i.id, i.user_id, c.origem_id, c.destino_id, c.grupo_destino_id,
       to_jsonb(i) - ARRAY['grupo_catalogo_id', 'item_catalogo_id', 'grupo_item', 'subcategoria_item'] AS dados_preservados
FROM public.itens i
JOIN reclassificacao_catalogos c ON c.origem_id = i.item_catalogo_id AND c.user_id = i.user_id;

DO $atualizacao$
DECLARE
  item record;
  sub_anterior text := current_setting('request.jwt.claim.sub', true);
BEGIN
  FOR item IN SELECT * FROM reclassificacao_itens LOOP
    PERFORM set_config('request.jwt.claim.sub', item.user_id::text, true);
    UPDATE public.itens
    SET grupo_catalogo_id = item.grupo_destino_id, item_catalogo_id = item.destino_id
    WHERE id = item.id AND user_id = item.user_id AND item_catalogo_id = item.origem_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Registro de estoque não encontrado para reclassificação.';
    END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', coalesce(sub_anterior, ''), true);
END
$atualizacao$;

DO $verificacao$
BEGIN
  IF EXISTS (
    SELECT 1 FROM reclassificacao_itens antes
    LEFT JOIN public.itens depois ON depois.id = antes.id AND depois.user_id = antes.user_id
    WHERE depois.id IS NULL OR depois.item_catalogo_id IS DISTINCT FROM antes.destino_id
      OR depois.grupo_catalogo_id IS DISTINCT FROM antes.grupo_destino_id
      OR (to_jsonb(depois) - ARRAY['grupo_catalogo_id', 'item_catalogo_id', 'grupo_item', 'subcategoria_item'])
         IS DISTINCT FROM antes.dados_preservados
  ) THEN
    RAISE EXCEPTION 'Falha ao preservar os dados dos itens reclassificados.';
  END IF;
END
$verificacao$;

DELETE FROM public.catalogo_itens origem
USING reclassificacao_catalogos c
WHERE origem.id = c.origem_id AND origem.user_id = c.user_id
  AND NOT EXISTS (
    SELECT 1 FROM public.itens i
    JOIN public.grupos_itens g ON g.id = origem.grupo_id AND g.user_id = origem.user_id
    WHERE i.user_id = origem.user_id AND (
      i.item_catalogo_id = origem.id OR (
        i.item_catalogo_id IS NULL AND lower(btrim(i.subcategoria_item)) = lower(btrim(origem.nome))
        AND (i.grupo_catalogo_id = g.id OR (i.grupo_catalogo_id IS NULL AND i.grupo_item = g.chave))
      )
    )
  );

COMMIT;
