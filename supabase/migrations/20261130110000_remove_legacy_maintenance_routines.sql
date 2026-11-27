BEGIN;

LOCK TABLE public.cronogramas_manutencao, public.custos_manutencao IN ACCESS EXCLUSIVE MODE;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.cronogramas_manutencao) THEN
    RAISE EXCEPTION 'A remoção foi interrompida: cronogramas_manutencao contém registros.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.custos_manutencao
    WHERE cronograma_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'A remoção foi interrompida: há despesas vinculadas a cronogramas antigos.';
  END IF;
END;
$$;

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

  RETURN NEW;
END;
$$;

DROP FUNCTION IF EXISTS public.concluir_cronograma_manutencao(uuid, date, numeric);

ALTER TABLE public.custos_manutencao
  DROP CONSTRAINT IF EXISTS custos_manutencao_cronograma_id_fkey;
DROP INDEX IF EXISTS public.custos_manutencao_cronograma_id_idx;
ALTER TABLE public.custos_manutencao
  DROP COLUMN IF EXISTS cronograma_id;

DROP TABLE public.cronogramas_manutencao;

COMMIT;
