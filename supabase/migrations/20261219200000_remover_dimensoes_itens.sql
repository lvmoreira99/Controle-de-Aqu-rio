BEGIN;

ALTER TABLE public.itens
  DROP CONSTRAINT itens_dimensoes_consistencia_check,
  DROP COLUMN tem_dimensao,
  DROP COLUMN comprimento_cm,
  DROP COLUMN largura_cm,
  DROP COLUMN altura_cm,
  DROP COLUMN especificacao_tecnica;

COMMIT;
