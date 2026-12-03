BEGIN;

CREATE TABLE public.grupos_itens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  chave text NOT NULL,
  nome text NOT NULL,
  icone text NOT NULL DEFAULT 'fa-box',
  permite_validade boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),
  UNIQUE (user_id, chave),
  CHECK (length(btrim(nome)) BETWEEN 1 AND 100),
  CHECK (length(btrim(chave)) BETWEEN 1 AND 100)
);

CREATE TABLE public.categorias_itens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  grupo_id uuid NOT NULL,
  nome text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),
  UNIQUE (id, grupo_id, user_id),
  FOREIGN KEY (grupo_id, user_id) REFERENCES public.grupos_itens(id, user_id) ON DELETE CASCADE,
  CHECK (length(btrim(nome)) BETWEEN 1 AND 150)
);

CREATE UNIQUE INDEX categorias_itens_nome_unico
  ON public.categorias_itens (user_id, grupo_id, lower(nome));

CREATE TABLE public.catalogo_itens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  grupo_id uuid NOT NULL,
  categoria_id uuid NOT NULL,
  nome text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),
  FOREIGN KEY (categoria_id, grupo_id, user_id)
    REFERENCES public.categorias_itens(id, grupo_id, user_id) ON DELETE CASCADE,
  FOREIGN KEY (grupo_id, user_id) REFERENCES public.grupos_itens(id, user_id) ON DELETE CASCADE,
  CHECK (length(btrim(nome)) BETWEEN 1 AND 150)
);

CREATE UNIQUE INDEX catalogo_itens_nome_unico
  ON public.catalogo_itens (user_id, categoria_id, lower(nome));

CREATE TABLE public.marcas (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  nome text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),
  CHECK (length(btrim(nome)) BETWEEN 1 AND 150)
);
CREATE UNIQUE INDEX marcas_nome_unico ON public.marcas (user_id, lower(nome));

CREATE TABLE public.fornecedores (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  nome text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),
  CHECK (length(btrim(nome)) BETWEEN 1 AND 150)
);
CREATE UNIQUE INDEX fornecedores_nome_unico ON public.fornecedores (user_id, lower(nome));

ALTER TABLE public.itens
  ADD COLUMN grupo_catalogo_id uuid,
  ADD COLUMN categoria_catalogo_id uuid,
  ADD COLUMN item_catalogo_id uuid,
  ADD COLUMN marca_id uuid,
  ADD COLUMN fornecedor_id uuid;
ALTER TABLE public.itens_historico_compras ADD COLUMN fornecedor_id uuid;
ALTER TABLE public.itens_estoque_movimentos ADD COLUMN fornecedor_id uuid;
ALTER TABLE public.itens_unidades ADD COLUMN fornecedor_id uuid;
ALTER TABLE public.custos_manutencao ADD COLUMN fornecedor_id uuid;

ALTER TABLE public.itens
  ADD CONSTRAINT itens_grupo_catalogo_fk FOREIGN KEY (grupo_catalogo_id, user_id)
    REFERENCES public.grupos_itens(id, user_id) ON DELETE SET NULL (grupo_catalogo_id),
  ADD CONSTRAINT itens_categoria_catalogo_fk FOREIGN KEY (categoria_catalogo_id, user_id)
    REFERENCES public.categorias_itens(id, user_id) ON DELETE SET NULL (categoria_catalogo_id),
  ADD CONSTRAINT itens_catalogo_fk FOREIGN KEY (item_catalogo_id, user_id)
    REFERENCES public.catalogo_itens(id, user_id) ON DELETE SET NULL (item_catalogo_id),
  ADD CONSTRAINT itens_marca_fk FOREIGN KEY (marca_id, user_id)
    REFERENCES public.marcas(id, user_id) ON DELETE SET NULL (marca_id),
  ADD CONSTRAINT itens_fornecedor_fk FOREIGN KEY (fornecedor_id, user_id)
    REFERENCES public.fornecedores(id, user_id) ON DELETE SET NULL (fornecedor_id);

ALTER TABLE public.itens_historico_compras
  ADD CONSTRAINT compras_fornecedor_fk FOREIGN KEY (fornecedor_id, user_id)
    REFERENCES public.fornecedores(id, user_id) ON DELETE SET NULL (fornecedor_id);
ALTER TABLE public.itens_estoque_movimentos
  ADD CONSTRAINT movimentos_fornecedor_fk FOREIGN KEY (fornecedor_id, user_id)
    REFERENCES public.fornecedores(id, user_id) ON DELETE SET NULL (fornecedor_id);
ALTER TABLE public.itens_unidades
  ADD CONSTRAINT unidades_fornecedor_fk FOREIGN KEY (fornecedor_id, user_id)
    REFERENCES public.fornecedores(id, user_id) ON DELETE SET NULL (fornecedor_id);
ALTER TABLE public.custos_manutencao
  ADD CONSTRAINT custos_fornecedor_fk FOREIGN KEY (fornecedor_id, user_id)
    REFERENCES public.fornecedores(id, user_id) ON DELETE SET NULL (fornecedor_id);

DO $rls$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['grupos_itens','categorias_itens','catalogo_itens','marcas','fornecedores'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()))', t || '_select_own', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok())', t || '_insert_own', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO authenticated USING (user_id = (SELECT auth.uid()) AND private.profile_ok()) WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok())', t || '_update_own', t);
  END LOOP;
END
$rls$;

GRANT SELECT, UPDATE ON public.grupos_itens, public.categorias_itens, public.catalogo_itens TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.marcas, public.fornecedores TO authenticated;
GRANT ALL ON public.grupos_itens, public.categorias_itens,
  public.catalogo_itens, public.marcas, public.fornecedores TO service_role;
REVOKE INSERT ON public.grupos_itens, public.categorias_itens, public.catalogo_itens FROM authenticated;

CREATE OR REPLACE FUNCTION public.criar_catalogo_item(
  p_tipo text, p_nome text, p_pai_id uuid DEFAULT NULL,
  p_categoria text DEFAULT NULL, p_item text DEFAULT NULL,
  p_permite_validade boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  v_grupo_id uuid;
  v_categoria_id uuid;
  novo uuid;
  chave text;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome, ''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;

  IF p_tipo = 'grupo' THEN
    IF length(btrim(coalesce(p_categoria, ''))) NOT BETWEEN 1 AND 150
       OR length(btrim(coalesce(p_item, ''))) NOT BETWEEN 1 AND 150 THEN
      RAISE EXCEPTION 'Informe ao menos uma categoria e um item para o grupo.';
    END IF;
    chave := 'personalizado_' || replace(gen_random_uuid()::text, '-', '');
    INSERT INTO public.grupos_itens (user_id, chave, nome, permite_validade)
    VALUES (uid, chave, btrim(p_nome), coalesce(p_permite_validade, false))
    RETURNING id INTO v_grupo_id;
    INSERT INTO public.categorias_itens (user_id, grupo_id, nome)
    VALUES (uid, v_grupo_id, btrim(p_categoria)) RETURNING id INTO v_categoria_id;
    INSERT INTO public.catalogo_itens (user_id, grupo_id, categoria_id, nome)
    VALUES (uid, v_grupo_id, v_categoria_id, btrim(p_item));
    RETURN v_grupo_id;
  ELSIF p_tipo = 'categoria' THEN
    IF p_pai_id IS NULL OR length(btrim(coalesce(p_item, ''))) NOT BETWEEN 1 AND 150 THEN
      RAISE EXCEPTION 'Selecione um grupo e informe ao menos um item para a categoria.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.grupos_itens WHERE id = p_pai_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Grupo não encontrado.';
    END IF;
    INSERT INTO public.categorias_itens (user_id, grupo_id, nome)
    VALUES (uid, p_pai_id, btrim(p_nome)) RETURNING id INTO v_categoria_id;
    INSERT INTO public.catalogo_itens (user_id, grupo_id, categoria_id, nome)
    VALUES (uid, p_pai_id, v_categoria_id, btrim(p_item));
    RETURN v_categoria_id;
  ELSIF p_tipo = 'item' THEN
    IF p_pai_id IS NULL THEN RAISE EXCEPTION 'Selecione uma categoria.'; END IF;
    SELECT c.id, c.grupo_id INTO v_categoria_id, v_grupo_id
    FROM public.categorias_itens c
    WHERE c.id = p_pai_id AND c.user_id = uid;
    IF NOT FOUND THEN RAISE EXCEPTION 'Categoria não encontrada.'; END IF;
    INSERT INTO public.catalogo_itens (user_id, grupo_id, categoria_id, nome)
    VALUES (uid, v_grupo_id, v_categoria_id, btrim(p_nome)) RETURNING id INTO novo;
    RETURN novo;
  ELSE
    RAISE EXCEPTION 'Tipo de catálogo inválido.';
  END IF;
END
$function$;
REVOKE ALL ON FUNCTION public.criar_catalogo_item(text,text,uuid,text,text,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.criar_catalogo_item(text,text,uuid,text,text,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.renomear_catalogo_item(p_tipo text, p_id uuid, p_nome text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF length(btrim(coalesce(p_nome,''))) NOT BETWEEN 1 AND 150 THEN RAISE EXCEPTION 'Informe um nome válido.'; END IF;
  IF p_tipo='grupo' THEN
    UPDATE public.grupos_itens SET nome=btrim(p_nome) WHERE id=p_id AND user_id=auth.uid();
  ELSIF p_tipo='categoria' THEN
    UPDATE public.categorias_itens SET nome=btrim(p_nome) WHERE id=p_id AND user_id=auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Registro não encontrado.'; END IF;
    UPDATE public.itens SET categoria_item=btrim(p_nome)
      WHERE categoria_catalogo_id=p_id AND user_id=auth.uid();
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
$function$;
REVOKE ALL ON FUNCTION public.renomear_catalogo_item(text,uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.renomear_catalogo_item(text,uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION private.atribuir_proprietario_catalogo()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
BEGIN
  IF TG_OP='INSERT' THEN
    IF auth.uid() IS NOT NULL THEN
      NEW.user_id:=auth.uid();
    ELSIF NEW.user_id IS NULL THEN
      RAISE EXCEPTION 'Informe o proprietário do catálogo.';
    END IF;
  ELSIF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    RAISE EXCEPTION 'Proprietário imutável.';
  END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.atribuir_proprietario_catalogo() FROM PUBLIC, anon, authenticated;

DO $owner_triggers$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['grupos_itens','categorias_itens','catalogo_itens','marcas','fornecedores'] LOOP
    EXECUTE format('CREATE TRIGGER owner_ins BEFORE INSERT ON public.%I FOR EACH ROW EXECUTE FUNCTION private.atribuir_proprietario_catalogo()',t);
    EXECUTE format('CREATE TRIGGER owner_upd BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.atribuir_proprietario_catalogo()',t);
  END LOOP;
END
$owner_triggers$;

CREATE OR REPLACE FUNCTION private.sincronizar_referencias_catalogo()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE uid uuid := coalesce(NEW.user_id, auth.uid());
BEGIN
  IF TG_TABLE_NAME = 'itens' THEN
    IF NEW.grupo_catalogo_id IS NULL AND NEW.grupo_item IS NOT NULL THEN
      SELECT id INTO NEW.grupo_catalogo_id FROM public.grupos_itens
      WHERE user_id = uid AND chave = NEW.grupo_item LIMIT 1;
    END IF;
    IF NEW.categoria_catalogo_id IS NULL AND NEW.grupo_catalogo_id IS NOT NULL AND NEW.categoria_item IS NOT NULL THEN
      SELECT id INTO NEW.categoria_catalogo_id FROM public.categorias_itens
      WHERE user_id = uid AND grupo_id = NEW.grupo_catalogo_id AND lower(nome) = lower(btrim(NEW.categoria_item)) LIMIT 1;
    END IF;
    IF NEW.item_catalogo_id IS NULL AND NEW.categoria_catalogo_id IS NOT NULL AND NEW.subcategoria_item IS NOT NULL THEN
      SELECT id INTO NEW.item_catalogo_id FROM public.catalogo_itens
      WHERE user_id = uid AND categoria_id = NEW.categoria_catalogo_id AND lower(nome) = lower(btrim(NEW.subcategoria_item)) LIMIT 1;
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
    IF NEW.categoria_catalogo_id IS NOT NULL THEN
      SELECT nome INTO NEW.categoria_item FROM public.categorias_itens
      WHERE id = NEW.categoria_catalogo_id AND user_id = uid;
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
$function$;
REVOKE ALL ON FUNCTION private.sincronizar_referencias_catalogo() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.propagate_catalog_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF TG_TABLE_NAME='marcas' THEN
    UPDATE public.itens SET marca=NEW.nome WHERE marca_id=NEW.id AND user_id=NEW.user_id;
  ELSE
    UPDATE public.itens SET local_compra_vendedor=NEW.nome WHERE fornecedor_id=NEW.id AND user_id=NEW.user_id;
    UPDATE public.itens_historico_compras SET local_compra_vendedor=NEW.nome
      WHERE fornecedor_id=NEW.id AND user_id=NEW.user_id;
    UPDATE public.itens_estoque_movimentos SET fornecedor=NEW.nome
      WHERE fornecedor_id=NEW.id AND user_id=NEW.user_id;
    UPDATE public.itens_unidades SET fornecedor=NEW.nome
      WHERE fornecedor_id=NEW.id AND user_id=NEW.user_id;
    UPDATE public.custos_manutencao SET local_compra_vendedor=NEW.nome
      WHERE fornecedor_id=NEW.id AND user_id=NEW.user_id;
  END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.propagate_catalog_name() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER marcas_nome_sync AFTER UPDATE OF nome ON public.marcas
  FOR EACH ROW EXECUTE FUNCTION private.propagate_catalog_name();
CREATE TRIGGER fornecedores_nome_sync AFTER UPDATE OF nome ON public.fornecedores
  FOR EACH ROW EXECUTE FUNCTION private.propagate_catalog_name();

CREATE TRIGGER itens_catalogo_sync BEFORE INSERT OR UPDATE OF grupo_item,categoria_item,subcategoria_item,marca,
  local_compra_vendedor,grupo_catalogo_id,categoria_catalogo_id,item_catalogo_id,marca_id,fornecedor_id ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.sincronizar_referencias_catalogo();
CREATE TRIGGER compras_fornecedor_sync BEFORE INSERT OR UPDATE OF local_compra_vendedor,fornecedor_id
  ON public.itens_historico_compras FOR EACH ROW EXECUTE FUNCTION private.sincronizar_referencias_catalogo();
CREATE TRIGGER movimentos_fornecedor_sync BEFORE INSERT OR UPDATE OF fornecedor,fornecedor_id
  ON public.itens_estoque_movimentos FOR EACH ROW EXECUTE FUNCTION private.sincronizar_referencias_catalogo();
CREATE TRIGGER unidades_fornecedor_sync BEFORE INSERT OR UPDATE OF fornecedor,fornecedor_id
  ON public.itens_unidades FOR EACH ROW EXECUTE FUNCTION private.sincronizar_referencias_catalogo();
CREATE TRIGGER custos_fornecedor_sync BEFORE INSERT OR UPDATE OF local_compra_vendedor,fornecedor_id
  ON public.custos_manutencao FOR EACH ROW EXECUTE FUNCTION private.sincronizar_referencias_catalogo();

CREATE OR REPLACE FUNCTION private.inicializar_catalogos_usuario(p_user_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  catalogo jsonb := '[
    {"key":"equipamentos","name":"Equipamentos","icon":"fa-plug","validity":false,"categories":[
      {"name":"Filtragem e tratamento","items":["Filtro sump","Filtro canister","Filtro hang-on","Skimmer","Filtro UV","Reator de cálcio","Reator de fosfato","Reator de biopellets","Gerador de ozônio"]},
      {"name":"Circulação e oxigenação","items":["Bomba de recalque","Wave maker","Compressor de ar","Oxigenador"]},
      {"name":"Controle térmico","items":["Termostato","Aquecedor","Chiller","Cooler","Ventoinha","Controlador de temperatura"]},
      {"name":"Iluminação","items":["Luminária LED","Lâmpada tubular","Timer","Controlador de fotoperíodo"]},
      {"name":"Automação","items":["Controlador","Sensor de nível","Repositor automático de água doce","Bomba dosadora"]},
      {"name":"Sistemas de CO₂","items":["Cilindro de CO₂","Válvula reguladora","Solenoide","Difusor","Acessório de injeção"]}]},
    {"key":"hardscape_substratos","name":"Hardscape e substratos","icon":"fa-mountain","validity":false,"categories":[
      {"name":"Substratos inertes","items":["Areia de quartzo","Areia de duna","Areia fina","Areia para filtro de piscina","Cascalho de rio","Basalto","Seixos rolados"]},
      {"name":"Substratos tamponadores","items":["Aragonita","Dolomita","Cascalho de coral moído","Samoa Pink"]},
      {"name":"Substratos férteis","items":["Solos férteis industrializados","Amazônia","Aquasolo","Húmus tratado","Laterita"]},
      {"name":"Complementos de substrato","items":["Cápsulas fertilizantes","Root Tabs"]},
      {"name":"Troncos e raízes","items":["Aroeira","Red Moor","Driftwood","Outras raízes"]},
      {"name":"Rochas naturais","items":["Dragon Stone","Seiryu","Sansibar","Rocha viva","Rocha base marinha"]},
      {"name":"Elementos naturais complementares","items":["Folhas de amendoeira","Catappa","Outras folhas secas"]},
      {"name":"Decoração artificial","items":["Enfeites de resina","Plantas artificiais","Fundos e pôsteres","Tocas de cerâmica"]}]},
    {"key":"midias_filtrantes","name":"Filtrantes","icon":"fa-filter","validity":false,"categories":[
      {"name":"Mecânicas","items":["Perlon","Lã acrílica","Esponjas filtrantes","Meias filtrantes (filter bags)"]},
      {"name":"Biológicas","items":["Cerâmicas porosas","Vidro sinterizado","Siporax","Matrix","K1","Bioballs"]},
      {"name":"Químicas","items":["Carvão ativado","Purigen","Resinas removedoras de fosfato e silicato","Zeólita"]}]},
    {"key":"testes_medicao","name":"Testes e medição","icon":"fa-vial","validity":true,"categories":[
      {"name":"Testes básicos","items":["pH","Amônia","Nitrito","Nitrato","Cloro"]},
      {"name":"Testes para plantados","items":["Ferro","Fosfato","Potássio","GH","KH","Indicadores de CO₂ (Drop Checker)"]},
      {"name":"Testes para marinhos","items":["Salinidade","Densidade","Reserva alcalina","Cálcio","Magnésio","Silicato"]},
      {"name":"Instrumentos","items":["Termômetros de vidro","Termômetros digitais","Densímetros","Refratômetros","Medidores de TDS","Medidores de condutividade","Medidores de pH"]}]},
    {"key":"quimicos_suplementos","name":"Químicos e condicionadores","icon":"fa-flask","validity":true,"categories":[
      {"name":"Tratamento de água","items":["Anticloro","Condicionadores","Clarificantes","Algicidas"]},
      {"name":"Biologia","items":["Aceleradores biológicos","Bactérias nitrificantes","Fontes de carbono"]},
      {"name":"Sais e tamponadores","items":["Sal sintético marinho","Sais para ciclídeos","Sais para kinguios","Buffers","Reguladores de pH/KH"]},
      {"name":"Fertilizantes para plantados","items":["Carbono líquido","Fertilizantes NPK","Ferro","Micronutrientes"]},
      {"name":"Suplementos marinhos","items":["Cálcio","Magnésio","Reserva alcalina","Iodo","Estrôncio","Aminoácidos"]},
      {"name":"Farmácia e quarentena","items":["Bactericidas","Fungicidas","Antiparasitários","Azul de metileno","Labcon Ictio","Melafix","Sal grosso sem iodo"]}]},
    {"key":"alimentacao","name":"Alimentação","icon":"fa-fish","validity":true,"categories":[
      {"name":"Rações secas","items":["Flocos","Grânulos","Pellets flutuantes","Pellets de fundo","Pastilhas para cascudos","Pastilhas para coridoras","Nori"]},
      {"name":"Alimentação de corais","items":["Reef Roids","Rações em pó","Fitoplâncton","Zooplâncton"]},
      {"name":"Alimentos vivos","items":["Artêmia salina","Enquitréias","Náuplios"]},
      {"name":"Alimentos congelados","items":["Bloodworms","Patês congelados","Outros alimentos congelados"]}]},
    {"key":"ferramentas_manutencao","name":"Ferramentas e manutenção","icon":"fa-screwdriver-wrench","validity":false,"categories":[
      {"name":"Limpeza","items":["Limpador magnético","Raspador de lâmina","Escovas para mangueiras","Escovas para bombas"]},
      {"name":"Troca parcial de água","items":["Sifões","Baldes","Galões","Mangueiras de nível","Bombas de transferência"]},
      {"name":"Manuseio e poda","items":["Redes","Puçás","Pinças retas","Pinças curvas","Tesouras","Espátulas para substrato"]},
      {"name":"Fixação e montagem","items":["Cola de cianoacrilato em gel","Durepoxi aquático","Materiais de fixação","Silicone"]}]}
  ]'::jsonb;
  grupo jsonb;
  categoria jsonb;
  v_grupo_id uuid;
  v_categoria_id uuid;
  item_nome text;
  marca_nome text;
BEGIN
  FOR grupo IN SELECT value FROM jsonb_array_elements(catalogo) LOOP
    INSERT INTO public.grupos_itens (user_id,chave,nome,icone,permite_validade)
    VALUES (p_user_id,grupo->>'key',grupo->>'name',grupo->>'icon',(grupo->>'validity')::boolean)
    ON CONFLICT (user_id,chave) DO NOTHING;
    SELECT id INTO v_grupo_id FROM public.grupos_itens WHERE user_id=p_user_id AND chave=grupo->>'key';
    FOR categoria IN SELECT value FROM jsonb_array_elements(grupo->'categories') LOOP
      INSERT INTO public.categorias_itens (user_id,grupo_id,nome)
      VALUES (p_user_id,v_grupo_id,categoria->>'name')
      ON CONFLICT DO NOTHING;
      SELECT c.id INTO v_categoria_id FROM public.categorias_itens c
      WHERE c.user_id=p_user_id AND c.grupo_id=v_grupo_id AND lower(c.nome)=lower(categoria->>'name') LIMIT 1;
      FOR item_nome IN SELECT jsonb_array_elements_text(categoria->'items') LOOP
        INSERT INTO public.catalogo_itens (user_id,grupo_id,categoria_id,nome)
        VALUES (p_user_id,v_grupo_id,v_categoria_id,item_nome)
        ON CONFLICT DO NOTHING;
      END LOOP;
    END LOOP;
  END LOOP;
  FOREACH marca_nome IN ARRAY ARRAY['Sunsun','OceanTech','Poytara','Labcon','Seachem','Jeneca','Tetra','Tropical','Nutrico'] LOOP
    INSERT INTO public.marcas(user_id,nome) VALUES (p_user_id,marca_nome) ON CONFLICT DO NOTHING;
  END LOOP;
END
$function$;
REVOKE ALL ON FUNCTION private.inicializar_catalogos_usuario(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.profiles(id,nome,email,telefone)
  VALUES (NEW.id,coalesce(NEW.raw_user_meta_data->>'full_name',NEW.raw_user_meta_data->>'name',''),
    coalesce(NEW.email,''),NEW.raw_user_meta_data->>'phone');
  INSERT INTO public.user_settings(user_id) VALUES (NEW.id);
  PERFORM private.inicializar_catalogos_usuario(NEW.id);
  RETURN NEW;
END
$function$;

DO $seed$
DECLARE
  u record;
  gr record;
  g_id uuid;
  c_id uuid;
  item_nome text;
  valor text;
BEGIN
  -- Backfill administrativo: evita validações dependentes de auth.uid() nos triggers
  SET LOCAL session_replication_role = replica;
  FOR u IN SELECT id FROM public.profiles WHERE status_conta='ativo' LOOP
    PERFORM private.inicializar_catalogos_usuario(u.id);

    FOR gr IN
      SELECT DISTINCT grupo_item AS chave FROM public.itens
      WHERE user_id=u.id AND nullif(btrim(grupo_item),'') IS NOT NULL
    LOOP
      INSERT INTO public.grupos_itens(user_id,chave,nome,icone,permite_validade)
      VALUES (u.id,gr.chave,
        CASE gr.chave WHEN 'equipamentos' THEN 'Equipamentos' WHEN 'hardscape_substratos' THEN 'Hardscape e substratos'
          WHEN 'midias_filtrantes' THEN 'Filtrantes' WHEN 'testes_medicao' THEN 'Testes e medição'
          WHEN 'quimicos_suplementos' THEN 'Químicos e condicionadores' WHEN 'alimentacao' THEN 'Alimentação'
          WHEN 'ferramentas_manutencao' THEN 'Ferramentas e manutenção' ELSE gr.chave END,
        'fa-box',gr.chave IN ('testes_medicao','quimicos_suplementos','alimentacao'))
      ON CONFLICT (user_id,chave) DO NOTHING;
    END LOOP;

    FOR gr IN
      SELECT DISTINCT grupo_item AS chave, categoria_item AS categoria
      FROM public.itens WHERE user_id=u.id
        AND nullif(btrim(grupo_item),'') IS NOT NULL AND nullif(btrim(categoria_item),'') IS NOT NULL
    LOOP
      SELECT id INTO g_id FROM public.grupos_itens WHERE user_id=u.id AND chave=gr.chave;
      INSERT INTO public.categorias_itens(user_id,grupo_id,nome)
      VALUES (u.id,g_id,btrim(gr.categoria)) ON CONFLICT DO NOTHING;
      SELECT id INTO c_id FROM public.categorias_itens
      WHERE user_id=u.id AND grupo_id=g_id AND lower(nome)=lower(btrim(gr.categoria)) LIMIT 1;
      FOR item_nome IN SELECT DISTINCT btrim(subcategoria_item) FROM public.itens
        WHERE user_id=u.id AND grupo_item=gr.chave AND lower(btrim(categoria_item))=lower(btrim(gr.categoria))
      LOOP
        INSERT INTO public.catalogo_itens(user_id,grupo_id,categoria_id,nome)
        VALUES (u.id,g_id,c_id,item_nome) ON CONFLICT DO NOTHING;
      END LOOP;
    END LOOP;

    FOR valor IN
      SELECT DISTINCT btrim(marca) FROM public.itens WHERE user_id=u.id AND nullif(btrim(marca),'') IS NOT NULL
      UNION SELECT DISTINCT btrim(local_compra_vendedor) FROM public.itens WHERE user_id=u.id AND nullif(btrim(local_compra_vendedor),'') IS NOT NULL
      UNION SELECT DISTINCT btrim(local_compra_vendedor) FROM public.itens_historico_compras WHERE user_id=u.id AND nullif(btrim(local_compra_vendedor),'') IS NOT NULL
      UNION SELECT DISTINCT btrim(fornecedor) FROM public.itens_estoque_movimentos WHERE user_id=u.id AND nullif(btrim(fornecedor),'') IS NOT NULL
      UNION SELECT DISTINCT btrim(fornecedor) FROM public.itens_unidades WHERE user_id=u.id AND nullif(btrim(fornecedor),'') IS NOT NULL
      UNION SELECT DISTINCT btrim(local_compra_vendedor) FROM public.custos_manutencao WHERE user_id=u.id AND nullif(btrim(local_compra_vendedor),'') IS NOT NULL
    LOOP
      INSERT INTO public.fornecedores(user_id,nome) VALUES (u.id,valor) ON CONFLICT DO NOTHING;
    END LOOP;

    INSERT INTO public.marcas(user_id,nome)
      SELECT DISTINCT u.id,btrim(marca) FROM public.itens
      WHERE user_id=u.id AND nullif(btrim(marca),'') IS NOT NULL ON CONFLICT DO NOTHING;

    UPDATE public.itens i SET grupo_catalogo_id=g.id,categoria_catalogo_id=c.id,item_catalogo_id=ci.id
    FROM public.grupos_itens g,public.categorias_itens c,public.catalogo_itens ci
    WHERE i.user_id=u.id AND g.user_id=u.id AND g.chave=i.grupo_item
      AND c.user_id=u.id AND c.grupo_id=g.id AND lower(c.nome)=lower(btrim(i.categoria_item))
      AND ci.user_id=u.id AND ci.categoria_id=c.id AND lower(ci.nome)=lower(btrim(i.subcategoria_item));
    UPDATE public.itens i SET marca_id=m.id FROM public.marcas m
      WHERE i.user_id=u.id AND m.user_id=u.id AND lower(m.nome)=lower(btrim(i.marca));
    UPDATE public.itens i SET fornecedor_id=f.id FROM public.fornecedores f
      WHERE i.user_id=u.id AND f.user_id=u.id AND lower(f.nome)=lower(btrim(i.local_compra_vendedor));

    UPDATE public.itens_historico_compras h SET fornecedor_id=f.id
      FROM public.fornecedores f WHERE h.user_id=u.id AND f.user_id=u.id
        AND lower(f.nome)=lower(btrim(h.local_compra_vendedor));
    UPDATE public.itens_estoque_movimentos h SET fornecedor_id=f.id
      FROM public.fornecedores f WHERE h.user_id=u.id AND f.user_id=u.id
        AND lower(f.nome)=lower(btrim(h.fornecedor));
    UPDATE public.itens_unidades h SET fornecedor_id=f.id
      FROM public.fornecedores f WHERE h.user_id=u.id AND f.user_id=u.id
        AND lower(f.nome)=lower(btrim(h.fornecedor));
    UPDATE public.custos_manutencao h SET fornecedor_id=f.id
      FROM public.fornecedores f WHERE h.user_id=u.id AND f.user_id=u.id
        AND lower(f.nome)=lower(btrim(h.local_compra_vendedor));
  END LOOP;
  SET LOCAL session_replication_role = origin;
END
$seed$;

ALTER TABLE public.itens DROP CONSTRAINT itens_validade_consumivel_check;
CREATE OR REPLACE FUNCTION private.validar_referencias_item_catalogo()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE uid uuid := coalesce(NEW.user_id,auth.uid());
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'Autenticação obrigatória.'; END IF;
  IF NEW.grupo_catalogo_id IS NULL OR NEW.categoria_catalogo_id IS NULL OR NEW.item_catalogo_id IS NULL THEN
    RAISE EXCEPTION 'Selecione um grupo, uma categoria e um item do catálogo.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.catalogo_itens i
    JOIN public.categorias_itens c ON c.id=i.categoria_id AND c.grupo_id=i.grupo_id AND c.user_id=i.user_id
    JOIN public.grupos_itens g ON g.id=i.grupo_id AND g.user_id=i.user_id
    WHERE i.id=NEW.item_catalogo_id AND i.user_id=uid
      AND c.id=NEW.categoria_catalogo_id AND g.id=NEW.grupo_catalogo_id
  ) THEN RAISE EXCEPTION 'A combinação de grupo, categoria e item é inválida.'; END IF;
  IF NEW.marca_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.marcas WHERE id=NEW.marca_id AND user_id=uid
  ) THEN RAISE EXCEPTION 'Marca não encontrada.'; END IF;
  IF NEW.data_validade IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.grupos_itens WHERE id=NEW.grupo_catalogo_id AND user_id=uid AND permite_validade
  ) THEN RAISE EXCEPTION 'Este grupo não permite controle de validade.'; END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.validar_referencias_item_catalogo() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_validar_catalogo BEFORE INSERT OR UPDATE OF grupo_catalogo_id,categoria_catalogo_id,
  item_catalogo_id,marca_id,data_validade ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.validar_referencias_item_catalogo();

CREATE OR REPLACE FUNCTION public.processar_validade_itens()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date; total integer;
BEGIN
  WITH saldos_validade AS (
    SELECT i.id AS item_id,i.user_id,i.aquario_id,i.subcategoria_item,i.marca,i.unidade_medida,
      i.data_validade AS validade,NULL::uuid AS lote_id,sum(s.quantidade) AS quantidade
    FROM public.itens i
    JOIN public.grupos_itens g ON g.id=i.grupo_catalogo_id AND g.user_id=i.user_id AND g.permite_validade
    JOIN public.itens_estoque_saldos s ON s.item_id=i.id AND s.user_id=i.user_id
    WHERE i.natureza_estoque='consumivel' AND i.status<>'descartado'
      AND i.data_validade IN (hoje,hoje+5) AND s.lote_id IS NULL
    GROUP BY i.id HAVING sum(s.quantidade)>0
    UNION ALL
    SELECT i.id,i.user_id,i.aquario_id,i.subcategoria_item,i.marca,i.unidade_medida,l.validade,l.id,sum(s.quantidade)
    FROM public.itens i
    JOIN public.grupos_itens g ON g.id=i.grupo_catalogo_id AND g.user_id=i.user_id AND g.permite_validade
    JOIN public.itens_estoque_lotes l ON l.item_id=i.id AND l.user_id=i.user_id
    JOIN public.itens_estoque_saldos s ON s.item_id=i.id AND s.lote_id=l.id AND s.user_id=i.user_id
    WHERE i.natureza_estoque='consumivel' AND i.status<>'descartado' AND l.validade IN (hoje,hoje+5)
    GROUP BY i.id,l.id HAVING sum(s.quantidade)>0
  )
  INSERT INTO public.notificacoes(user_id,tipo,titulo,mensagem,aquario_id,dedupe_key,metadata)
  SELECT user_id,
    CASE WHEN validade=hoje THEN 'item_validade_hoje' ELSE 'item_validade_proxima' END,
    CASE WHEN validade=hoje THEN 'Vence hoje — ' ELSE 'Próximo do vencimento — ' END || subcategoria_item,
    format('%s%s vence em %s. Saldo disponível: %s %s.',subcategoria_item,
      CASE WHEN nullif(btrim(marca),'') IS NULL THEN '' ELSE ' · '||marca END,
      to_char(validade,'DD/MM/YYYY'),quantidade,unidade_medida),
    aquario_id,
    'validade:'||coalesce(lote_id::text,'item:'||item_id::text)||':'||validade::text||':'||
      CASE WHEN validade=hoje THEN 'hoje' ELSE '5dias' END,
    jsonb_build_object('item_id',item_id,'lote_id',lote_id,'validade',validade)
  FROM saldos_validade ON CONFLICT (user_id,dedupe_key) DO NOTHING;
  GET DIAGNOSTICS total=ROW_COUNT;
  RETURN total;
END
$function$;
REVOKE ALL ON FUNCTION public.processar_validade_itens() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.processar_validade_itens() TO service_role;

COMMIT;
