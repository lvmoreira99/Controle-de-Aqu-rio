-- Execute no editor SQL com permissão para criar usuários temporários.
-- Nenhum registro de teste é preservado.
BEGIN;

DO $test$
DECLARE
  u uuid := gen_random_uuid();
  item uuid;
  saldo numeric;
  rejected boolean := false;
BEGIN
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES (u, 'teste-' || u::text || '@example.invalid',
    jsonb_build_object('full_name', 'Teste', 'phone', '21999999999'));
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  INSERT INTO public.itens (user_id, subcategoria_item, categoria, natureza_estoque, quantidade_atual)
  VALUES (u, 'Teste estoque', 'consumivel', 'consumivel', 5)
  RETURNING id INTO item;

  BEGIN
    PERFORM public.dar_baixa_consumivel(item, 6);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Saldo insuficiente neste local ou lote.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected OR (SELECT quantidade_atual FROM public.itens WHERE id = item) <> 5 THEN
    RAISE EXCEPTION 'Baixa superior ao saldo não foi rejeitada';
  END IF;

  saldo := public.dar_baixa_consumivel(item, 2);
  IF saldo <> 3 THEN RAISE EXCEPTION 'Baixa parcial incorreta'; END IF;
  saldo := public.dar_baixa_consumivel(item, 3);
  IF saldo <> 0 THEN RAISE EXCEPTION 'Baixa total incorreta'; END IF;

  rejected := false;
  BEGIN
    PERFORM public.dar_baixa_consumivel(item, NULL);
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Informe uma quantidade positiva com até três casas decimais.' THEN RAISE; END IF;
    rejected := true;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Quantidade nula não foi rejeitada'; END IF;
END
$test$;

ROLLBACK;
