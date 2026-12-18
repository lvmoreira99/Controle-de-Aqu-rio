BEGIN;

LOCK TABLE public.profiles, public.grupos_itens, public.catalogo_itens, public.itens
  IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.grandezas IN SHARE MODE;

ALTER TABLE public.catalogo_itens
  ADD COLUMN id_grandeza bigint REFERENCES public.grandezas(id);

CREATE FUNCTION private.catalogo_itens_padrao()
RETURNS TABLE (chave text, grupo text, icone text, validade boolean, item text, sigla text)
LANGUAGE sql IMMUTABLE SET search_path = ''
AS $function$
  SELECT g->>'key', g->>'name', g->>'icon', (g->>'validity')::boolean,
         i->>0, i->>1
  FROM jsonb_array_elements($catalogo$[{"key":"alimentacao","name":"Alimentação","icon":"fa-fish","validity":true,"items":[["Artêmia","G"],["Enquitréias","G"],["Fitoplâncton","ML"],["Nori","PCT"],["Ração Flocos","G"],["Ração Grãos","G"]]},{"key":"equipamentos","name":"Equipamentos","icon":"fa-plug","validity":false,"items":[["Aquecedor","UN"],["Bomba de recalque","UN"],["Bomba dosadora","UN"],["Chiller","UN"],["Cilindro de CO₂","UN"],["Compressor de ar","UN"],["Controlador","UN"],["Cooler","UN"],["Difusor","UN"],["Filtro canister","UN"],["Filtro hang-on","UN"],["Filtro sump","UN"],["Filtro UV","UN"],["Gerador de ozônio","UN"],["Lâmpada","UN"],["Oxigenador","UN"],["Reator de biopellets","UN"],["Reator de cálcio","UN"],["Reator de fosfato","UN"],["Sensor de nível","UN"],["Skimmer","UN"],["Solenoide","UN"],["Termostato","UN"],["Timer","UN"],["Válvula reguladora","UN"],["Ventoinha","UN"],["Wave maker","UN"]]},{"key":"ferramentas_manutencao","name":"Ferramentas e manutenção","icon":"fa-screwdriver-wrench","validity":false,"items":[["Baldes","UN"],["Bombas de transferência","UN"],["Durepoxi aquático","G"],["Escovas","UN"],["Espátulas para substrato","UN"],["Limpador magnético","UN"],["Mangueiras de nível","M"],["Pinças","UN"],["Redes","UN"],["Sifão","UN"],["Silicone","TB"],["Tesoura","UN"]]},{"key":"midias_filtrantes","name":"Filtrantes","icon":"fa-filter","validity":false,"items":[["Bioballs","L"],["Carvão ativado","G"],["Cerâmicas porosas","KG"],["Esponjas filtrantes","UN"],["K1","L"],["Matrix","ML"],["Perlon","M"],["Purigen","ML"],["Siporax","L"],["Vidro sinterizado","L"],["Zeólita","G"]]},{"key":"hardscape_substratos","name":"Hardscape e substratos","icon":"fa-mountain","validity":false,"items":[["Aquasolo","KG"],["Aragonita","KG"],["Areia de duna","KG"],["Areia de quartzo","KG"],["Areia fina","KG"],["Areia para filtro de piscina","KG"],["Galho de Aroeira","UN"],["Basalto","KG"],["Cápsulas fertilizantes","UN"],["Cascalho de coral moído","KG"],["Cascalho de rio","KG"],["Catappa","PCT"],["Dolomita","KG"],["Dragon Stone","KG"],["Driftwood","UN"],["Enfeites de resina","UN"],["Folhas de amendoeira","PCT"],["Fundos e pôsteres","M"],["Húmus tratado","KG"],["Laterita","KG"],["Raízes","UN"],["Plantas artificiais","UN"],["Red Moor","UN"],["Rocha base marinha","KG"],["Rocha viva","KG"],["Root Tabs","UN"],["Samoa Pink","KG"],["Sansibar","KG"],["Seiryu","KG"],["Seixos rolados","KG"],["Tocas de cerâmica","UN"]]},{"key":"quimicos_suplementos","name":"Químicos e condicionadores","icon":"fa-flask","validity":true,"items":[["Acelerador biológico","ML"],["Anti-Alga","ML"],["Aminoácidos","ML"],["Anticloro","ML"],["Antiparasitários","ML"],["Azul de metileno","ML"],["Bactérias nitrificantes","ML"],["Buffers","G"],["Cálcio","ML"],["Carbono líquido","ML"],["Clarificante","ML"],["Condicionador","ML"],["Estrôncio","ML"],["Ferro","ML"],["Fertilizantes NPK","ML"],["Fontes de carbono","ML"],["Antifungo","ML"],["Magnésio","ML"],["Melafix","ML"],["Regulador de PH","ML"],["Reserva alcalina","G"],["Sal grosso sem iodo","KG"]]},{"key":"testes_medicao","name":"Testes e medição","icon":"fa-vial","validity":true,"items":[["Amônia","UN"],["Cálcio","UN"],["Cloro","UN"],["Densidade","UN"],["Densímetros","UN"],["Ferro","UN"],["Fosfato","UN"],["GH","UN"],["Indicadores de CO₂ (Drop Checker)","UN"],["KH","UN"],["Magnésio","UN"],["Medidores de condutividade","UN"],["Medidores de pH","UN"],["Medidores de TDS","UN"],["Nitrato","UN"],["Nitrito","UN"],["pH","UN"],["Potássio","UN"],["Refratômetros","UN"],["Reserva alcalina","UN"],["Salinidade","UN"],["Silicato","UN"],["Termômetros de vidro","UN"],["Termômetros digitais","UN"]]}]$catalogo$::jsonb) AS grupos(g)
  CROSS JOIN LATERAL jsonb_array_elements(g->'items') AS itens(i)
$function$;
REVOKE ALL ON FUNCTION private.catalogo_itens_padrao() FROM PUBLIC, anon, authenticated;

DO $validacao$
BEGIN
  IF (SELECT count(*) FROM private.catalogo_itens_padrao()) <> 133
     OR EXISTS (
       SELECT 1 FROM private.catalogo_itens_padrao() p
       LEFT JOIN public.grandezas g ON g.sigla = p.sigla AND g.ativo
       WHERE g.id IS NULL
     )
     OR EXISTS (
       SELECT 1 FROM private.catalogo_itens_padrao()
       GROUP BY chave, lower(item) HAVING count(*) > 1
     ) THEN
    RAISE EXCEPTION 'Catálogo inválido ou grandeza inexistente, inativa ou incompatível.';
  END IF;
END
$validacao$;

CREATE FUNCTION private.inicializar_itens_padrao(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF EXISTS (
    SELECT 1 FROM private.catalogo_itens_padrao() p
    LEFT JOIN public.grandezas unidade ON unidade.sigla = p.sigla AND unidade.ativo
    WHERE unidade.id IS NULL
  ) THEN
    RAISE EXCEPTION 'Grandeza do catálogo inexistente ou inativa.';
  END IF;

  INSERT INTO public.grupos_itens (user_id, chave, nome, icone, permite_validade)
  SELECT p_user_id, p.chave, p.grupo, p.icone, p.validade
  FROM private.catalogo_itens_padrao() p
  GROUP BY p.chave, p.grupo, p.icone, p.validade
  ON CONFLICT (user_id, chave) DO NOTHING;

  INSERT INTO public.catalogo_itens (user_id, grupo_id, nome, id_grandeza)
  SELECT p_user_id, g.id, p.item, unidade.id
  FROM private.catalogo_itens_padrao() p
  JOIN public.grupos_itens g ON g.user_id = p_user_id AND g.chave = p.chave
  JOIN public.grandezas unidade ON unidade.sigla = p.sigla AND unidade.ativo
  ON CONFLICT (user_id, grupo_id, lower(nome))
  DO UPDATE SET id_grandeza = EXCLUDED.id_grandeza;
END
$function$;
REVOKE ALL ON FUNCTION private.inicializar_itens_padrao(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.inicializar_catalogos_usuario(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  marca_nome text;
BEGIN
  PERFORM private.inicializar_itens_padrao(p_user_id);
  FOREACH marca_nome IN ARRAY ARRAY['Sunsun','OceanTech','Poytara','Labcon','Seachem','Jeneca','Tetra','Tropical','Nutrico'] LOOP
    INSERT INTO public.marcas(user_id,nome) VALUES (p_user_id,marca_nome) ON CONFLICT DO NOTHING;
  END LOOP;
END
$function$;

DO $atualizacao$
DECLARE
  usuario record;
BEGIN
  FOR usuario IN SELECT id FROM public.profiles LOOP
    PERFORM private.inicializar_itens_padrao(usuario.id);
  END LOOP;
END
$atualizacao$;

DELETE FROM public.catalogo_itens c
WHERE c.id_grandeza IS NULL
  AND NOT EXISTS (
    SELECT 1 FROM public.itens i
    WHERE i.user_id = c.user_id AND (
      i.item_catalogo_id = c.id OR (
        i.item_catalogo_id IS NULL
        AND lower(btrim(i.subcategoria_item)) = lower(btrim(c.nome))
        AND EXISTS (
          SELECT 1 FROM public.grupos_itens g
          WHERE g.id = c.grupo_id AND g.user_id = c.user_id
            AND (i.grupo_catalogo_id = g.id OR (i.grupo_catalogo_id IS NULL AND i.grupo_item = g.chave))
        )
      )
    )
  );

DO $verificacao$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.profiles u
    CROSS JOIN private.catalogo_itens_padrao() p
    WHERE NOT EXISTS (
      SELECT 1 FROM public.grupos_itens g
      JOIN public.catalogo_itens c ON c.grupo_id = g.id AND c.user_id = g.user_id
      JOIN public.grandezas unidade ON unidade.id = c.id_grandeza AND unidade.sigla = p.sigla
      WHERE g.user_id = u.id AND g.chave = p.chave
        AND lower(c.nome) = lower(p.item)
    )
  ) THEN
    RAISE EXCEPTION 'Falha ao conferir o catálogo de itens e grandezas.';
  END IF;
END
$verificacao$;

COMMIT;
