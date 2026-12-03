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
  outro uuid;
  rejeitado boolean := false;
BEGIN
  IF (SELECT count(*) FROM public.grupos_itens) <> 7
     OR (SELECT count(*) FROM public.marcas) <> 9 THEN
    RAISE EXCEPTION 'A conta nova não recebeu os grupos e marcas padrão.';
  END IF;

  grupo := public.criar_catalogo_item('grupo', 'Grupo teste', NULL, 'Item inicial', true);
  PERFORM public.criar_catalogo_item('item', 'Outro item', grupo, NULL, false);

  IF (SELECT count(*) FROM public.catalogo_itens i
      WHERE i.grupo_id = grupo AND i.nome IN ('Item inicial', 'Outro item')) <> 2 THEN
    RAISE EXCEPTION 'A hierarquia de catálogo não foi criada corretamente.';
  END IF;

  BEGIN
    PERFORM public.criar_catalogo_item('grupo', 'Grupo inválido', NULL, NULL, false);
  EXCEPTION WHEN OTHERS THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Grupo sem item não foi rejeitado.'; END IF;

  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.catalogos_outro'), true);
  IF EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = grupo) THEN
    RAISE EXCEPTION 'O isolamento entre usuários não foi aplicado.';
  END IF;
  SELECT id INTO outro FROM public.grupos_itens LIMIT 1;
  IF outro IS NULL THEN RAISE EXCEPTION 'A outra conta não recebeu seu catálogo inicial.'; END IF;
END
$test$;

ROLLBACK;
