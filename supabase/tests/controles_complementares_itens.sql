-- Os usuários e itens de teste são revertidos ao final.
BEGIN;
DO $setup$
DECLARE u uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'teste-' || u::text || '@example.invalid',
    jsonb_build_object('full_name', 'Teste Controle', 'phone', '21999999999'));
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END
$setup$;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE
  id_item uuid;
  recusou boolean;
BEGIN
  INSERT INTO public.itens (subcategoria_item, categoria, natureza_estoque, controles_item)
  VALUES ('Cilindro', 'equipamento', 'fixo', ARRAY['patrimonio', 'peso'])
  RETURNING id INTO id_item;
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = id_item AND controles_item = ARRAY['patrimonio', 'peso']) THEN
    RAISE EXCEPTION 'Controles complementares não foram gravados';
  END IF;
  recusou := false;
  BEGIN
    UPDATE public.itens SET controles_item = ARRAY['invalido'] WHERE id = id_item;
  EXCEPTION WHEN check_violation THEN recusou := true;
  END;
  IF NOT recusou THEN RAISE EXCEPTION 'Controle inválido aceito'; END IF;
  recusou := false;
  BEGIN
    UPDATE public.itens SET controles_item = ARRAY['peso', NULL] WHERE id = id_item;
  EXCEPTION WHEN check_violation THEN recusou := true;
  END;
  IF NOT recusou THEN RAISE EXCEPTION 'Controle nulo aceito'; END IF;
END
$test$;
RESET ROLE;
ROLLBACK;
