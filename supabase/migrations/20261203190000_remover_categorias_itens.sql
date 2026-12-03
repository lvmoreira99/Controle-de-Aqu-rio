-- Remove a camada "categoria" do catálogo de itens: passa a ser grupo -> item.
-- Remove public.categorias_itens, catalogo_itens.categoria_id, itens.categoria_catalogo_id e itens.categoria_item.
-- A coluna itens.categoria (tipo do item) e itens.subcategoria_item (nome do item) são mantidas.

-- 1. Triggers que dependem das colunas removidas
DROP TRIGGER IF EXISTS itens_catalogo_sync ON public.itens;
DROP TRIGGER IF EXISTS itens_validar_catalogo ON public.itens;

-- 2. Itens de catálogo passam a ser únicos por grupo (falha, revertendo tudo, se houver nomes repetidos)
CREATE UNIQUE INDEX catalogo_itens_nome_grupo_unico
  ON public.catalogo_itens (user_id, grupo_id, lower(nome));
DROP INDEX public.catalogo_itens_nome_unico;

ALTER TABLE public.catalogo_itens
  DROP CONSTRAINT catalogo_itens_categoria_id_grupo_id_user_id_fkey,
  DROP COLUMN categoria_id;

ALTER TABLE public.itens
  DROP CONSTRAINT itens_categoria_catalogo_fk,
  DROP CONSTRAINT itens_categoria_item_check,
  DROP COLUMN categoria_catalogo_id,
  DROP COLUMN categoria_item;

DROP TABLE public.categorias_itens;

-- 3. RPCs de criação, renomeação e exclusão
DROP FUNCTION public.criar_catalogo_item(text, text, uuid, text, text, boolean);

CREATE FUNCTION public.criar_catalogo_item(
  p_tipo text, p_nome text, p_pai_id uuid DEFAULT NULL,
  p_item text DEFAULT NULL, p_permite_validade boolean DEFAULT false
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
  v_grupo_id uuid;
  novo uuid;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;

  IF p_tipo = 'grupo' THEN
    IF length(btrim(coalesce(p_item, ''))) NOT BETWEEN 1 AND 150 THEN
      RAISE EXCEPTION 'Informe ao menos um item para o grupo.';
    END IF;
    INSERT INTO public.grupos_itens (user_id, chave, nome, permite_validade)
    VALUES (uid, 'personalizado_' || replace(gen_random_uuid()::text, '-', ''), btrim(p_nome), coalesce(p_permite_validade, false))
    RETURNING id INTO v_grupo_id;
    INSERT INTO public.catalogo_itens (user_id, grupo_id, nome)
    VALUES (uid, v_grupo_id, btrim(p_item));
    RETURN v_grupo_id;
  ELSIF p_tipo = 'item' THEN
    IF p_pai_id IS NULL THEN RAISE EXCEPTION 'Selecione um grupo.'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = p_pai_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Grupo não encontrado.';
    END IF;
    INSERT INTO public.catalogo_itens (user_id, grupo_id, nome)
    VALUES (uid, p_pai_id, btrim(p_nome)) RETURNING id INTO novo;
    RETURN novo;
  ELSE
    RAISE EXCEPTION 'Tipo de catálogo inválido.';
  END IF;
END
$$;
REVOKE ALL ON FUNCTION public.criar_catalogo_item(text,text,uuid,text,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.criar_catalogo_item(text,text,uuid,text,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.renomear_catalogo_item(p_tipo text, p_id uuid, p_nome text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome,''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;
  IF p_tipo='grupo' THEN
    UPDATE public.grupos_itens SET nome=btrim(p_nome) WHERE id=p_id AND user_id=auth.uid();
  ELSIF p_tipo='item' THEN
    UPDATE public.catalogo_itens SET nome=btrim(p_nome) WHERE id=p_id AND user_id=auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Registro não encontrado.'; END IF;
    UPDATE public.itens SET subcategoria_item=btrim(p_nome)
      WHERE item_catalogo_id=p_id AND user_id=auth.uid();
  ELSE
    RAISE EXCEPTION 'Tipo de catálogo inválido.';
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'Registro não encontrado.'; END IF;
END
$$;

CREATE OR REPLACE FUNCTION public.excluir_catalogo_item(p_tipo text, p_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
  v_pai uuid;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;

  IF p_tipo = 'grupo' THEN
    IF NOT EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Registro não encontrado.';
    END IF;
    IF EXISTS (SELECT 1 FROM public.itens WHERE grupo_catalogo_id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Este grupo está em uso por itens cadastrados e não pode ser excluído.';
    END IF;
    DELETE FROM public.grupos_itens WHERE id = p_id AND user_id = uid;
  ELSIF p_tipo = 'item' THEN
    SELECT grupo_id INTO v_pai FROM public.catalogo_itens WHERE id = p_id AND user_id = uid;
    IF NOT FOUND THEN RAISE EXCEPTION 'Registro não encontrado.'; END IF;
    IF EXISTS (SELECT 1 FROM public.itens WHERE item_catalogo_id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Este item está em uso por itens cadastrados e não pode ser excluído.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.catalogo_itens WHERE grupo_id = v_pai AND user_id = uid AND id <> p_id) THEN
      RAISE EXCEPTION 'O grupo precisa ter ao menos um item. Exclua o grupo ou crie outro item antes.';
    END IF;
    DELETE FROM public.catalogo_itens WHERE id = p_id AND user_id = uid;
  ELSIF p_tipo = 'marca' THEN
    IF NOT EXISTS (SELECT 1 FROM public.marcas WHERE id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Registro não encontrado.';
    END IF;
    IF EXISTS (SELECT 1 FROM public.itens WHERE marca_id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Esta marca está em uso por itens cadastrados e não pode ser excluída.';
    END IF;
    DELETE FROM public.marcas WHERE id = p_id AND user_id = uid;
  ELSIF p_tipo = 'fornecedor' THEN
    IF NOT EXISTS (SELECT 1 FROM public.fornecedores WHERE id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Registro não encontrado.';
    END IF;
    IF EXISTS (SELECT 1 FROM public.itens WHERE fornecedor_id = p_id AND user_id = uid)
       OR EXISTS (SELECT 1 FROM public.itens_historico_compras WHERE fornecedor_id = p_id AND user_id = uid)
       OR EXISTS (SELECT 1 FROM public.itens_estoque_movimentos WHERE fornecedor_id = p_id AND user_id = uid)
       OR EXISTS (SELECT 1 FROM public.itens_unidades WHERE fornecedor_id = p_id AND user_id = uid)
       OR EXISTS (SELECT 1 FROM public.custos_manutencao WHERE fornecedor_id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Este fornecedor está em uso em registros cadastrados e não pode ser excluído.';
    END IF;
    DELETE FROM public.fornecedores WHERE id = p_id AND user_id = uid;
  ELSE
    RAISE EXCEPTION 'Tipo de catálogo inválido.';
  END IF;
END
$$;

-- 4. Triggers de sincronização e validação sem categoria
CREATE OR REPLACE FUNCTION private.sincronizar_referencias_catalogo()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE uid uuid := coalesce(NEW.user_id, auth.uid());
BEGIN
  IF TG_TABLE_NAME = 'itens' THEN
    IF NEW.grupo_catalogo_id IS NULL AND NEW.grupo_item IS NOT NULL THEN
      SELECT id INTO NEW.grupo_catalogo_id FROM public.grupos_itens
      WHERE user_id = uid AND chave = NEW.grupo_item LIMIT 1;
    END IF;
    IF NEW.item_catalogo_id IS NULL AND NEW.grupo_catalogo_id IS NOT NULL AND NEW.subcategoria_item IS NOT NULL THEN
      SELECT id INTO NEW.item_catalogo_id FROM public.catalogo_itens
      WHERE user_id = uid AND grupo_id = NEW.grupo_catalogo_id AND lower(nome) = lower(btrim(NEW.subcategoria_item)) LIMIT 1;
    END IF;
    IF NEW.marca_id IS NULL AND nullif(btrim(NEW.marca), '') IS NOT NULL THEN
      SELECT id INTO NEW.marca_id FROM public.marcas
      WHERE user_id = uid AND lower(nome) = lower(btrim(NEW.marca)) LIMIT 1;
    END IF;
    IF NEW.fornecedor_id IS NULL AND nullif(btrim(NEW.local_compra_vendedor), '') IS NOT NULL THEN
      SELECT id INTO NEW.fornecedor_id FROM public.fornecedores
      WHERE user_id = uid AND lower(nome) = lower(btrim(NEW.local_compra_vendedor)) LIMIT 1;
    END IF;
    IF NEW.grupo_catalogo_id IS NOT NULL THEN
      SELECT chave INTO NEW.grupo_item FROM public.grupos_itens
      WHERE id = NEW.grupo_catalogo_id AND user_id = uid;
    END IF;
    IF NEW.item_catalogo_id IS NOT NULL THEN
      SELECT nome INTO NEW.subcategoria_item FROM public.catalogo_itens
      WHERE id = NEW.item_catalogo_id AND user_id = uid;
    END IF;
  ELSIF TG_TABLE_NAME = 'itens_historico_compras' THEN
    IF NEW.fornecedor_id IS NULL AND nullif(btrim(NEW.local_compra_vendedor), '') IS NOT NULL THEN
      SELECT id INTO NEW.fornecedor_id FROM public.fornecedores
      WHERE user_id = uid AND lower(nome) = lower(btrim(NEW.local_compra_vendedor)) LIMIT 1;
    END IF;
  ELSIF TG_TABLE_NAME = 'itens_estoque_movimentos' THEN
    IF NEW.fornecedor_id IS NULL AND nullif(btrim(NEW.fornecedor), '') IS NOT NULL THEN
      SELECT id INTO NEW.fornecedor_id FROM public.fornecedores
      WHERE user_id = uid AND lower(nome) = lower(btrim(NEW.fornecedor)) LIMIT 1;
    END IF;
  ELSIF TG_TABLE_NAME = 'itens_unidades' THEN
    IF NEW.fornecedor_id IS NULL AND nullif(btrim(NEW.fornecedor), '') IS NOT NULL THEN
      SELECT id INTO NEW.fornecedor_id FROM public.fornecedores
      WHERE user_id = uid AND lower(nome) = lower(btrim(NEW.fornecedor)) LIMIT 1;
    END IF;
  ELSIF TG_TABLE_NAME = 'custos_manutencao' THEN
    IF NEW.fornecedor_id IS NULL AND nullif(btrim(NEW.local_compra_vendedor), '') IS NOT NULL THEN
      SELECT id INTO NEW.fornecedor_id FROM public.fornecedores
      WHERE user_id = uid AND lower(nome) = lower(btrim(NEW.local_compra_vendedor)) LIMIT 1;
    END IF;
  END IF;
  RETURN NEW;
END
$$;

CREATE OR REPLACE FUNCTION private.validar_referencias_item_catalogo()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE uid uuid := coalesce(NEW.user_id,auth.uid());
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'Autenticação obrigatória.'; END IF;
  IF NEW.grupo_catalogo_id IS NULL OR NEW.item_catalogo_id IS NULL THEN
    RAISE EXCEPTION 'Selecione um grupo e um item do catálogo.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.catalogo_itens i
    JOIN public.grupos_itens g ON g.id=i.grupo_id AND g.user_id=i.user_id
    WHERE i.id=NEW.item_catalogo_id AND i.user_id=uid AND g.id=NEW.grupo_catalogo_id
  ) THEN RAISE EXCEPTION 'A combinação de grupo e item é inválida.'; END IF;
  IF NEW.marca_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.marcas WHERE id=NEW.marca_id AND user_id=uid
  ) THEN RAISE EXCEPTION 'Marca não encontrada.'; END IF;
  IF NEW.data_validade IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.grupos_itens WHERE id=NEW.grupo_catalogo_id AND user_id=uid AND permite_validade
  ) THEN RAISE EXCEPTION 'Este grupo não permite controle de validade.'; END IF;
  RETURN NEW;
END
$$;

CREATE TRIGGER itens_catalogo_sync BEFORE INSERT OR UPDATE OF grupo_item, subcategoria_item, marca, local_compra_vendedor,
  grupo_catalogo_id, item_catalogo_id, marca_id, fornecedor_id ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.sincronizar_referencias_catalogo();
CREATE TRIGGER itens_validar_catalogo BEFORE INSERT OR UPDATE OF grupo_catalogo_id, item_catalogo_id, marca_id, data_validade ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.validar_referencias_item_catalogo();

-- 5. Seed dos novos usuários: grupo -> item
CREATE OR REPLACE FUNCTION private.inicializar_catalogos_usuario(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  catalogo jsonb := '[
    {"key":"equipamentos","name":"Equipamentos","icon":"fa-plug","validity":false,"items":["Filtro sump","Filtro canister","Filtro hang-on","Skimmer","Filtro UV","Reator de cálcio","Reator de fosfato","Reator de biopellets","Gerador de ozônio","Bomba de recalque","Wave maker","Compressor de ar","Oxigenador","Termostato","Aquecedor","Chiller","Cooler","Ventoinha","Controlador de temperatura","Luminária LED","Lâmpada tubular","Timer","Controlador de fotoperíodo","Controlador","Sensor de nível","Repositor automático de água doce","Bomba dosadora","Cilindro de CO₂","Válvula reguladora","Solenoide","Difusor","Acessório de injeção"]},
    {"key":"hardscape_substratos","name":"Hardscape e substratos","icon":"fa-mountain","validity":false,"items":["Areia de quartzo","Areia de duna","Areia fina","Areia para filtro de piscina","Cascalho de rio","Basalto","Seixos rolados","Aragonita","Dolomita","Cascalho de coral moído","Samoa Pink","Solos férteis industrializados","Amazônia","Aquasolo","Húmus tratado","Laterita","Cápsulas fertilizantes","Root Tabs","Aroeira","Red Moor","Driftwood","Outras raízes","Dragon Stone","Seiryu","Sansibar","Rocha viva","Rocha base marinha","Folhas de amendoeira","Catappa","Outras folhas secas","Enfeites de resina","Plantas artificiais","Fundos e pôsteres","Tocas de cerâmica"]},
    {"key":"midias_filtrantes","name":"Filtrantes","icon":"fa-filter","validity":false,"items":["Perlon","Lã acrílica","Esponjas filtrantes","Meias filtrantes (filter bags)","Cerâmicas porosas","Vidro sinterizado","Siporax","Matrix","K1","Bioballs","Carvão ativado","Purigen","Resinas removedoras de fosfato e silicato","Zeólita"]},
    {"key":"testes_medicao","name":"Testes e medição","icon":"fa-vial","validity":true,"items":["pH","Amônia","Nitrito","Nitrato","Cloro","Ferro","Fosfato","Potássio","GH","KH","Indicadores de CO₂ (Drop Checker)","Salinidade","Densidade","Reserva alcalina","Cálcio","Magnésio","Silicato","Termômetros de vidro","Termômetros digitais","Densímetros","Refratômetros","Medidores de TDS","Medidores de condutividade","Medidores de pH"]},
    {"key":"quimicos_suplementos","name":"Químicos e condicionadores","icon":"fa-flask","validity":true,"items":["Anticloro","Condicionadores","Clarificantes","Algicidas","Aceleradores biológicos","Bactérias nitrificantes","Fontes de carbono","Sal sintético marinho","Sais para ciclídeos","Sais para kinguios","Buffers","Reguladores de pH/KH","Carbono líquido","Fertilizantes NPK","Ferro","Micronutrientes","Cálcio","Magnésio","Reserva alcalina","Iodo","Estrôncio","Aminoácidos","Bactericidas","Fungicidas","Antiparasitários","Azul de metileno","Labcon Ictio","Melafix","Sal grosso sem iodo"]},
    {"key":"alimentacao","name":"Alimentação","icon":"fa-fish","validity":true,"items":["Flocos","Grânulos","Pellets flutuantes","Pellets de fundo","Pastilhas para cascudos","Pastilhas para coridoras","Nori","Reef Roids","Rações em pó","Fitoplâncton","Zooplâncton","Artêmia salina","Enquitréias","Náuplios","Bloodworms","Patês congelados","Outros alimentos congelados"]},
    {"key":"ferramentas_manutencao","name":"Ferramentas e manutenção","icon":"fa-screwdriver-wrench","validity":false,"items":["Limpador magnético","Raspador de lâmina","Escovas para mangueiras","Escovas para bombas","Sifões","Baldes","Galões","Mangueiras de nível","Bombas de transferência","Redes","Puçás","Pinças retas","Pinças curvas","Tesouras","Espátulas para substrato","Cola de cianoacrilato em gel","Durepoxi aquático","Materiais de fixação","Silicone"]}
  ]'::jsonb;
  grupo jsonb;
  v_grupo_id uuid;
  item_nome text;
  marca_nome text;
BEGIN
  FOR grupo IN SELECT value FROM jsonb_array_elements(catalogo) LOOP
    INSERT INTO public.grupos_itens (user_id,chave,nome,icone,permite_validade)
    VALUES (p_user_id,grupo->>'key',grupo->>'name',grupo->>'icon',(grupo->>'validity')::boolean)
    ON CONFLICT (user_id,chave) DO NOTHING;
    SELECT id INTO v_grupo_id FROM public.grupos_itens WHERE user_id=p_user_id AND chave=grupo->>'key';
    FOR item_nome IN SELECT jsonb_array_elements_text(grupo->'items') LOOP
      INSERT INTO public.catalogo_itens (user_id,grupo_id,nome)
      VALUES (p_user_id,v_grupo_id,item_nome)
      ON CONFLICT DO NOTHING;
    END LOOP;
  END LOOP;
  FOREACH marca_nome IN ARRAY ARRAY['Sunsun','OceanTech','Poytara','Labcon','Seachem','Jeneca','Tetra','Tropical','Nutrico'] LOOP
    INSERT INTO public.marcas(user_id,nome) VALUES (p_user_id,marca_nome) ON CONFLICT DO NOTHING;
  END LOOP;
END
$$;
