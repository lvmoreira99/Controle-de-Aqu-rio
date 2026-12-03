BEGIN;

DO $setup$
DECLARE u uuid := gen_random_uuid(); outro uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u, 'catalogos-' || u::text || '@example.invalid', jsonb_build_object('full_name', 'Teste Catálogos')),
    (outro, 'catalogos-' || outro::text || '@example.invalid', jsonb_build_object('full_name', 'Outro Catálogos'));
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('teste.catalogos_outro', outro::text, true);
END
$setup$;

SET LOCAL ROLE authenticated;

DO $test$
DECLARE
  grupo uuid;
  categoria uuid;
  outro uuid;
  rejeitado boolean := false;
BEGIN
  IF (SELECT count(*) FROM public.grupos_itens) <> 7
     OR (SELECT count(*) FROM public.marcas) <> 9 THEN
    RAISE EXCEPTION 'A conta nova não recebeu os grupos e marcas padrão.';
  END IF;

  grupo := public.criar_catalogo_item('grupo', 'Grupo teste', NULL, 'Categoria inicial', 'Item inicial', true);
  categoria := public.criar_catalogo_item('categoria', 'Categoria extra', grupo, NULL, 'Item extra', false);
  PERFORM public.criar_catalogo_item('item', 'Outro item', categoria, NULL, NULL, false);

  IF NOT EXISTS (
    SELECT 1 FROM public.grupos_itens g
    JOIN public.categorias_itens c ON c.grupo_id = g.id AND c.user_id = g.user_id
    JOIN public.catalogo_itens i ON i.categoria_id = c.id AND i.grupo_id = g.id AND i.user_id = g.user_id
    WHERE g.id = grupo AND i.nome = 'Item inicial'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.catalogo_itens WHERE categoria_id = categoria AND nome = 'Outro item'
  ) THEN
    RAISE EXCEPTION 'A hierarquia de catálogo não foi criada corretamente.';
  END IF;

  BEGIN
    PERFORM public.criar_catalogo_item('categoria', 'Categoria inválida', grupo, NULL, NULL, false);
  EXCEPTION WHEN OTHERS THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Categoria sem item não foi rejeitada.'; END IF;

  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.catalogos_outro'), true);
  IF EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = grupo) THEN
    RAISE EXCEPTION 'O isolamento entre usuários não foi aplicado.';
  END IF;
  SELECT id INTO outro FROM public.grupos_itens LIMIT 1;
  IF outro IS NULL THEN RAISE EXCEPTION 'A outra conta não recebeu seu catálogo inicial.'; END IF;
END
$test$;

ROLLBACK;
