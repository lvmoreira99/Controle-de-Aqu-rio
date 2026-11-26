-- Classificação adicional sem alterar a natureza ou os dados legados dos itens.
ALTER TABLE public.itens
  ADD COLUMN grupo_item text,
  ADD COLUMN categoria_item text,
  ADD COLUMN subcategoria_item text,
  ADD COLUMN marca text,
  ADD COLUMN modelo text,
  ADD COLUMN sku text,
  ADD CONSTRAINT itens_grupo_item_check CHECK (grupo_item IS NULL OR length(btrim(grupo_item)) BETWEEN 1 AND 100),
  ADD CONSTRAINT itens_categoria_item_check CHECK (categoria_item IS NULL OR length(btrim(categoria_item)) BETWEEN 1 AND 150),
  ADD CONSTRAINT itens_subcategoria_item_check CHECK (subcategoria_item IS NULL OR length(btrim(subcategoria_item)) BETWEEN 1 AND 150),
  ADD CONSTRAINT itens_marca_check CHECK (marca IS NULL OR length(btrim(marca)) BETWEEN 1 AND 150),
  ADD CONSTRAINT itens_modelo_check CHECK (modelo IS NULL OR length(btrim(modelo)) BETWEEN 1 AND 150),
  ADD CONSTRAINT itens_sku_check CHECK (sku IS NULL OR length(btrim(sku)) BETWEEN 1 AND 150);
