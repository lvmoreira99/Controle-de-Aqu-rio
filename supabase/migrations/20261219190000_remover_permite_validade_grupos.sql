BEGIN;

ALTER TABLE public.grupos_itens DROP COLUMN permite_validade;

COMMIT;
