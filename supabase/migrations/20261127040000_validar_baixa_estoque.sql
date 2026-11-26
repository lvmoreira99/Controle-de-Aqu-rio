CREATE OR REPLACE FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric)
RETURNS numeric
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  saldo numeric;
BEGIN
  IF p_quantidade_usada IS NULL OR p_quantidade_usada <= 0 THEN
    RAISE EXCEPTION 'Quantidade inválida';
  END IF;

  UPDATE public.itens
  SET quantidade_atual = quantidade_atual - p_quantidade_usada
  WHERE id = p_item_id AND user_id = auth.uid()
    AND natureza_estoque = 'consumivel'
    AND quantidade_atual >= p_quantidade_usada
  RETURNING quantidade_atual INTO saldo;

  IF NOT FOUND THEN
    IF EXISTS (
      SELECT 1 FROM public.itens
      WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel'
    ) THEN
      RAISE EXCEPTION 'Saldo insuficiente para esta baixa';
    END IF;
    RAISE EXCEPTION 'Item não encontrado';
  END IF;
  RETURN saldo;
END
$function$;
