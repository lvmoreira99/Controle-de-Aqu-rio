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
  item uuid;
  unidade bigint;
  outra_unidade bigint;
  outro uuid;
  rejeitado boolean := false;
BEGIN
  IF (SELECT count(*) FROM public.grupos_itens) <> 7
     OR (SELECT count(*) FROM public.marcas) <> 9 THEN
    RAISE EXCEPTION 'A conta nova não recebeu os grupos e marcas padrão.';
  END IF;

  SELECT id INTO unidade FROM public.grandezas WHERE sigla = 'UN' AND ativo;
  SELECT id INTO outra_unidade FROM public.grandezas WHERE sigla = 'KG' AND ativo;
  IF unidade IS NULL OR outra_unidade IS NULL THEN RAISE EXCEPTION 'Grandezas indisponíveis.'; END IF;
  grupo := public.criar_grupo_catalogo_com_grandeza('Grupo teste', 'Item inicial', true, unidade);
  item := public.salvar_item_catalogo_com_grandeza(NULL, grupo, 'Outro item', unidade);
  PERFORM public.salvar_item_catalogo_com_grandeza(item, grupo, 'Item editado', outra_unidade);

  IF (SELECT count(*) FROM public.catalogo_itens i
      WHERE i.grupo_id = grupo AND ((i.nome = 'Item inicial' AND i.id_grandeza = unidade)
        OR (i.nome = 'Item editado' AND i.id_grandeza = outra_unidade))) <> 2 THEN
    RAISE EXCEPTION 'A hierarquia de catálogo não foi criada corretamente.';
  END IF;

  BEGIN
    PERFORM public.criar_grupo_catalogo_com_grandeza('Grupo inválido', NULL, false, unidade);
  EXCEPTION WHEN OTHERS THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Grupo sem item não foi rejeitado.'; END IF;

  rejeitado := false;
  BEGIN
    PERFORM public.salvar_item_catalogo_com_grandeza(NULL, grupo, 'Sem unidade', NULL);
  EXCEPTION WHEN raise_exception THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'Item sem unidade não foi rejeitado.'; END IF;

  PERFORM set_config('request.jwt.claim.sub', current_setting('teste.catalogos_outro'), true);
  IF EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = grupo) THEN
    RAISE EXCEPTION 'O isolamento entre usuários não foi aplicado.';
  END IF;
  SELECT id INTO outro FROM public.grupos_itens LIMIT 1;
  IF outro IS NULL THEN RAISE EXCEPTION 'A outra conta não recebeu seu catálogo inicial.'; END IF;
  rejeitado := false;
  BEGIN
    PERFORM public.salvar_item_catalogo_com_grandeza(item, grupo, 'Alteração indevida', unidade);
  EXCEPTION WHEN raise_exception THEN
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'A edição de item de outro usuário foi aceita.'; END IF;
END
$test$;

ROLLBACK;
