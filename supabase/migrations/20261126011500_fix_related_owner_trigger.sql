CREATE OR REPLACE FUNCTION public.related_owner()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_owner uuid;
BEGIN
  IF TG_TABLE_NAME = 'itens_historico_compras' THEN
    SELECT user_id INTO v_owner FROM public.itens WHERE id = NEW.item_id;
    IF v_owner IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Item sem permissão';
    END IF;
  ELSE
    IF NEW.aquario_id IS NOT NULL THEN
      SELECT user_id INTO v_owner FROM public.aquarios WHERE id = NEW.aquario_id;
      IF v_owner IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION 'Aquário sem permissão';
      END IF;
    END IF;
  END IF;

  IF TG_TABLE_NAME = 'custos_manutencao' THEN
    IF NEW.cronograma_id IS NOT NULL THEN
      SELECT user_id INTO v_owner FROM public.cronogramas_manutencao WHERE id = NEW.cronograma_id;
      IF v_owner IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION 'Cronograma sem permissão';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
