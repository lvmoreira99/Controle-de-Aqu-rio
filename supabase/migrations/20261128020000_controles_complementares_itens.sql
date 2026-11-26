ALTER TABLE public.itens
  ADD COLUMN controles_item text[] NOT NULL DEFAULT '{}',
  ADD CONSTRAINT itens_controles_validos CHECK (
    controles_item <@ ARRAY[
      'patrimonio', 'unidade', 'volume', 'peso', 'validade', 'ferramenta', 'instrumento'
    ]::text[]
    AND array_position(controles_item, NULL) IS NULL
  );
