BEGIN;

LOCK TABLE public.itens, public.itens_historico_compras, public.itens_estoque_movimentos,
  public.itens_estoque_saldos, public.itens_estoque_lotes, public.itens_estoque_locais,
  public.itens_unidades, public.itens_unidades_eventos, public.catalogo_itens,
  public.aquarios IN ACCESS EXCLUSIVE MODE;

-- Não é possível reconstruir compras, validade de lotes ou patrimônio independente
-- a partir do registro original. Interromper antes de remover qualquer estrutura.
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM public.itens_historico_compras)
     OR EXISTS (SELECT 1 FROM public.itens_estoque_movimentos
       WHERE tipo = 'entrada' OR custo IS NOT NULL OR data_compra IS NOT NULL
          OR fornecedor IS NOT NULL OR fornecedor_id IS NOT NULL)
     OR EXISTS (SELECT 1 FROM public.itens_unidades)
     OR EXISTS (SELECT 1 FROM public.itens_unidades_eventos)
     OR EXISTS (SELECT 1 FROM public.itens_estoque_lotes) THEN
    RAISE EXCEPTION 'Há compras históricas, entradas, lotes ou patrimônio que exigem migração manual; nenhum dado foi removido.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.itens i
    LEFT JOIN public.catalogo_itens c ON c.id = i.item_catalogo_id AND c.user_id = i.user_id
    LEFT JOIN public.aquarios a ON a.id = i.aquario_id
    WHERE c.id IS NULL OR c.grupo_id IS DISTINCT FROM i.grupo_catalogo_id
       OR (i.aquario_id IS NOT NULL AND a.user_id IS DISTINCT FROM i.user_id)
       OR (c.usa_energia AND (i.quantidade_compra <> trunc(i.quantidade_compra)
                               OR i.quantidade_compra > 2147483647
                               OR (i.quantidade_compra = 0 AND i.aquario_id IS NOT NULL)))
  ) THEN
    RAISE EXCEPTION 'Há itens com catálogo, aquário ou quantidade energética incompatíveis; nenhum dado foi removido.';
  END IF;
END
$guard$;

DROP TRIGGER item_log ON public.itens;
DROP TRIGGER itens_inicializar_estoque ON public.itens;
DROP TRIGGER itens_notificar_estoque ON public.itens;
DROP TRIGGER itens_proteger_total_estoque ON public.itens;
DROP TRIGGER itens_validar_validade_compra ON public.itens;

ALTER TABLE public.itens ADD CONSTRAINT itens_id_user_id_key UNIQUE (id, user_id);
ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_id_user_id_key UNIQUE (id, user_id);
ALTER TABLE public.itens DROP CONSTRAINT itens_aquario_id_fkey;
ALTER TABLE public.itens ADD CONSTRAINT itens_aquario_owner_fk
  FOREIGN KEY (aquario_id, user_id) REFERENCES public.aquarios (id, user_id)
  ON DELETE SET NULL (aquario_id);

CREATE TABLE public.itens_energia_aquarios (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  item_id uuid NOT NULL,
  posicao integer NOT NULL CHECK (posicao > 0),
  aquario_id uuid,
  PRIMARY KEY (item_id, posicao),
  FOREIGN KEY (item_id, user_id) REFERENCES public.itens(id, user_id) ON DELETE CASCADE,
  FOREIGN KEY (aquario_id, user_id) REFERENCES public.aquarios(id, user_id)
    ON DELETE SET NULL (aquario_id)
);
CREATE INDEX itens_energia_aquarios_aquario_idx ON public.itens_energia_aquarios (aquario_id)
  WHERE aquario_id IS NOT NULL;
ALTER TABLE public.itens_energia_aquarios ENABLE ROW LEVEL SECURITY;
CREATE POLICY energia_select_own ON public.itens_energia_aquarios FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
REVOKE ALL ON public.itens_energia_aquarios FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.itens_energia_aquarios TO authenticated;
GRANT ALL ON public.itens_energia_aquarios TO service_role;
REVOKE INSERT, UPDATE, TRUNCATE, REFERENCES, TRIGGER ON public.itens FROM PUBLIC, anon, authenticated;

INSERT INTO public.itens_energia_aquarios (user_id, item_id, posicao, aquario_id)
SELECT i.user_id, i.id, n.posicao, i.aquario_id
FROM public.itens i
JOIN public.catalogo_itens c ON c.id = i.item_catalogo_id AND c.user_id = i.user_id
CROSS JOIN LATERAL generate_series(1, i.quantidade_compra::integer) n(posicao)
WHERE c.usa_energia;

ALTER TABLE public.itens DISABLE TRIGGER owner_upd;
ALTER TABLE public.itens DISABLE TRIGGER related_owner;
UPDATE public.itens i SET aquario_id = NULL
FROM public.catalogo_itens c
WHERE c.id = i.item_catalogo_id AND c.user_id = i.user_id AND c.usa_energia AND i.aquario_id IS NOT NULL;
ALTER TABLE public.itens ENABLE TRIGGER owner_upd;
ALTER TABLE public.itens ENABLE TRIGGER related_owner;

CREATE FUNCTION private.validar_compra_energia()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE energetico boolean;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.quantidade_compra IS DISTINCT FROM OLD.quantidade_compra THEN
    RAISE EXCEPTION 'A quantidade original da compra não pode ser alterada.';
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.unidade_medida IS DISTINCT FROM OLD.unidade_medida THEN
    RAISE EXCEPTION 'A unidade original da compra não pode ser alterada.';
  END IF;
  SELECT usa_energia INTO energetico FROM public.catalogo_itens
    WHERE id = NEW.item_catalogo_id AND user_id = coalesce(NEW.user_id, auth.uid()) FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item do catálogo não encontrado.'; END IF;
  IF energetico AND (NEW.quantidade_compra <> trunc(NEW.quantidade_compra)
                     OR NEW.quantidade_compra > 2147483647) THEN
    RAISE EXCEPTION 'A quantidade de itens energéticos deve ser inteira.';
  END IF;
  IF energetico AND NEW.aquario_id IS NOT NULL THEN
    RAISE EXCEPTION 'Use as atribuições por unidade para itens energéticos.';
  END IF;
  RETURN NEW;
END
$function$;
CREATE TRIGGER itens_validar_compra_energia BEFORE INSERT OR UPDATE ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.validar_compra_energia();

CREATE FUNCTION private.sincronizar_compra_energia()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE energetico boolean;
BEGIN
  SELECT usa_energia INTO energetico FROM public.catalogo_itens
    WHERE id = NEW.item_catalogo_id AND user_id = NEW.user_id;
  IF TG_OP = 'INSERT' OR NEW.item_catalogo_id IS DISTINCT FROM OLD.item_catalogo_id THEN
    DELETE FROM public.itens_energia_aquarios WHERE item_id = NEW.id;
      IF energetico THEN
      INSERT INTO public.itens_energia_aquarios (user_id, item_id, posicao)
      SELECT NEW.user_id, NEW.id, n FROM generate_series(1, NEW.quantidade_compra::integer) n;
    END IF;
  END IF;
  RETURN NEW;
END
$function$;
CREATE TRIGGER itens_sincronizar_energia AFTER INSERT OR UPDATE OF item_catalogo_id ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.sincronizar_compra_energia();

CREATE FUNCTION private.proteger_energia_catalogo()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF NEW.usa_energia IS DISTINCT FROM OLD.usa_energia THEN
    PERFORM 1 FROM public.itens WHERE item_catalogo_id = OLD.id AND user_id = OLD.user_id FOR UPDATE;
    IF NEW.usa_energia AND EXISTS (
      SELECT 1 FROM public.itens i WHERE i.item_catalogo_id = OLD.id AND i.user_id = OLD.user_id
        AND (i.quantidade_compra <> trunc(i.quantidade_compra) OR i.quantidade_compra > 2147483647
          OR (i.quantidade_compra = 0 AND i.aquario_id IS NOT NULL))
    ) THEN
      RAISE EXCEPTION 'Não é possível ativar energia: há compra fracionária ou aquário vinculado a quantidade zero.';
    END IF;
    IF NOT NEW.usa_energia AND EXISTS (
      SELECT 1 FROM public.itens i WHERE i.item_catalogo_id = OLD.id AND i.user_id = OLD.user_id
        AND ((SELECT count(*) FROM public.itens_energia_aquarios a WHERE a.item_id = i.id) <> i.quantidade_compra
          OR (SELECT coalesce(max(posicao), 0) FROM public.itens_energia_aquarios a WHERE a.item_id = i.id) <> i.quantidade_compra
          OR (SELECT count(DISTINCT coalesce(a.aquario_id::text, ''))
              FROM public.itens_energia_aquarios a WHERE a.item_id = i.id) > 1)
    ) THEN
      RAISE EXCEPTION 'Não é possível desativar energia: há atribuições diferentes ou inconsistentes na mesma compra.';
    END IF;
  END IF;
  RETURN NEW;
END
$function$;
CREATE TRIGGER catalogo_proteger_energia BEFORE UPDATE OF usa_energia ON public.catalogo_itens
  FOR EACH ROW EXECUTE FUNCTION private.proteger_energia_catalogo();

CREATE FUNCTION private.migrar_energia_catalogo()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF NEW.usa_energia IS NOT DISTINCT FROM OLD.usa_energia THEN RETURN NEW; END IF;
  IF NEW.usa_energia THEN
    INSERT INTO public.itens_energia_aquarios (user_id, item_id, posicao, aquario_id)
    SELECT i.user_id, i.id, n.posicao, i.aquario_id
    FROM public.itens i
    CROSS JOIN LATERAL generate_series(1, i.quantidade_compra::integer) n(posicao)
    WHERE i.item_catalogo_id = NEW.id AND i.user_id = NEW.user_id;
    UPDATE public.itens SET aquario_id = NULL
      WHERE item_catalogo_id = NEW.id AND user_id = NEW.user_id AND aquario_id IS NOT NULL;
  ELSE
    UPDATE public.itens i SET aquario_id = (
      SELECT a.aquario_id FROM public.itens_energia_aquarios a
      WHERE a.item_id = i.id ORDER BY a.posicao LIMIT 1
    ) WHERE i.item_catalogo_id = NEW.id AND i.user_id = NEW.user_id;
    DELETE FROM public.itens_energia_aquarios a USING public.itens i
      WHERE a.item_id = i.id AND i.item_catalogo_id = NEW.id AND i.user_id = NEW.user_id;
  END IF;
  RETURN NEW;
END
$function$;
CREATE TRIGGER catalogo_migrar_energia AFTER UPDATE OF usa_energia ON public.catalogo_itens
  FOR EACH ROW EXECUTE FUNCTION private.migrar_energia_catalogo();

REVOKE ALL ON FUNCTION private.validar_compra_energia(), private.sincronizar_compra_energia(),
  private.proteger_energia_catalogo(), private.migrar_energia_catalogo() FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.salvar_item_compra(p_dados jsonb, p_aquarios uuid[])
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  uid uuid := auth.uid();
  registro public.itens%ROWTYPE;
  antigo public.itens%ROWTYPE;
  energetico boolean; antigo_energetico boolean;
  v_item_id uuid;
  v_unidade text;
  v_aquario_original uuid;
  v_total bigint; v_ultima_posicao integer; v_aquarios_distintos bigint;
BEGIN
  IF uid IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF jsonb_typeof(p_dados) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Dados da compra inválidos.'; END IF;
  v_item_id := nullif(p_dados->>'id', '')::uuid;
  IF v_item_id IS NOT NULL THEN
    SELECT * INTO antigo FROM public.itens WHERE id = v_item_id AND user_id = uid FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Compra não encontrada.'; END IF;
    registro := jsonb_populate_record(antigo, p_dados);
    registro.quantidade_compra := antigo.quantidade_compra;
  ELSE
    registro := jsonb_populate_record(NULL::public.itens, p_dados);
    registro.quantidade_compra := coalesce(registro.quantidade_compra, 1);
    registro.data_compra := coalesce(registro.data_compra, current_date);
    registro.custo_unitario := coalesce(registro.custo_unitario, 0);
    registro.custo_aquisicao := coalesce(registro.custo_aquisicao, 0);
    registro.potencia_watts := coalesce(registro.potencia_watts, 0);
    registro.horas_uso_dia := coalesce(registro.horas_uso_dia, 0);
  END IF;
  SELECT c.usa_energia, g.sigla INTO energetico, v_unidade FROM public.catalogo_itens c
    JOIN public.grandezas g ON g.id = c.id_grandeza
    WHERE c.id = registro.item_catalogo_id AND c.user_id = uid
      AND c.grupo_id = registro.grupo_catalogo_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Selecione um grupo e item do catálogo válidos.'; END IF;
  IF v_item_id IS NULL THEN
    IF p_dados ? 'unidade_medida' AND registro.unidade_medida IS DISTINCT FROM v_unidade THEN
      RAISE EXCEPTION 'A unidade da compra deve corresponder à unidade do catálogo.';
    END IF;
    registro.unidade_medida := v_unidade;
  ELSE
    IF registro.item_catalogo_id IS DISTINCT FROM antigo.item_catalogo_id
       AND lower(antigo.unidade_medida) IS DISTINCT FROM lower(v_unidade) THEN
      RAISE EXCEPTION 'Não é possível trocar o item: a unidade da compra difere da unidade do novo catálogo.';
    END IF;
    registro.unidade_medida := antigo.unidade_medida;
  END IF;
  IF registro.quantidade_compra IS NULL OR registro.quantidade_compra < 0
     OR (v_item_id IS NULL AND registro.quantidade_compra = 0) THEN
    RAISE EXCEPTION 'Quantidade da compra inválida.';
  END IF;
  IF v_item_id IS NOT NULL AND registro.item_catalogo_id IS DISTINCT FROM antigo.item_catalogo_id
     AND NOT energetico THEN
    SELECT c.usa_energia INTO antigo_energetico FROM public.catalogo_itens c
      WHERE c.id = antigo.item_catalogo_id AND c.user_id = uid FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Item original do catálogo não encontrado.'; END IF;
    IF antigo_energetico THEN
      SELECT count(*), coalesce(max(a.posicao), 0), count(DISTINCT coalesce(a.aquario_id::text, ''))
      INTO v_total, v_ultima_posicao, v_aquarios_distintos
      FROM public.itens_energia_aquarios a WHERE a.item_id = v_item_id AND a.user_id = uid;
      IF v_total <> antigo.quantidade_compra OR v_ultima_posicao <> antigo.quantidade_compra
         OR v_aquarios_distintos > 1 THEN
        RAISE EXCEPTION 'Não é possível trocar o item: há atribuições de aquário diferentes ou inconsistentes.';
      END IF;
      IF v_total > 0 THEN
        SELECT a.aquario_id INTO v_aquario_original FROM public.itens_energia_aquarios a
          WHERE a.item_id = v_item_id AND a.user_id = uid ORDER BY a.posicao LIMIT 1;
        IF p_dados ? 'aquario_id' AND registro.aquario_id IS DISTINCT FROM v_aquario_original THEN
          RAISE EXCEPTION 'Preserve o aquário das unidades ao trocar o item; altere o vínculo depois.';
        END IF;
        registro.aquario_id := v_aquario_original;
      END IF;
    END IF;
  END IF;
  IF energetico THEN
    IF v_item_id IS NULL AND p_dados ? 'quantidade_compra'
       AND (p_dados->>'quantidade_compra')::numeric <> trunc((p_dados->>'quantidade_compra')::numeric) THEN
      RAISE EXCEPTION 'A quantidade de itens energéticos deve ser inteira.';
    END IF;
    IF registro.quantidade_compra <> trunc(registro.quantidade_compra)
       OR registro.quantidade_compra > 2147483647 THEN
      RAISE EXCEPTION 'A quantidade de itens energéticos deve ser inteira.';
    END IF;
    IF p_aquarios IS NULL OR cardinality(p_aquarios) <> registro.quantidade_compra
       OR (cardinality(p_aquarios) > 0 AND array_ndims(p_aquarios) <> 1) THEN
      RAISE EXCEPTION 'Informe um aquário opcional para cada unidade energética.';
    END IF;
    IF EXISTS (SELECT 1 FROM unnest(p_aquarios) a(id)
      WHERE a.id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.aquarios q WHERE q.id = a.id AND q.user_id = uid
      )) THEN RAISE EXCEPTION 'Aquário sem permissão.'; END IF;
    registro.aquario_id := NULL;
  ELSIF p_aquarios IS NOT NULL THEN
    RAISE EXCEPTION 'Itens sem energia não aceitam atribuições por unidade.';
  END IF;
  IF v_item_id IS NULL THEN
    INSERT INTO public.itens (user_id, aquario_id, grupo_catalogo_id, item_catalogo_id,
      marca_id, marca, modelo, fornecedor_id, local_compra_vendedor, data_compra,
      quantidade_compra, unidade_medida, custo_unitario, custo_aquisicao, data_validade, potencia_watts,
      horas_uso_dia, observacoes, foto_url, storage_path, grupo_item, subcategoria_item)
    VALUES (uid, registro.aquario_id, registro.grupo_catalogo_id, registro.item_catalogo_id,
      registro.marca_id, registro.marca, registro.modelo, registro.fornecedor_id,
      registro.local_compra_vendedor, registro.data_compra, registro.quantidade_compra, registro.unidade_medida,
      registro.custo_unitario, registro.custo_aquisicao, registro.data_validade,
      registro.potencia_watts, registro.horas_uso_dia, registro.observacoes,
      registro.foto_url, registro.storage_path, registro.grupo_item, registro.subcategoria_item)
    RETURNING id INTO v_item_id;
  ELSE
    UPDATE public.itens SET aquario_id = registro.aquario_id, grupo_catalogo_id = registro.grupo_catalogo_id,
      item_catalogo_id = registro.item_catalogo_id, marca_id = registro.marca_id,
      marca = registro.marca, modelo = registro.modelo, fornecedor_id = registro.fornecedor_id,
      local_compra_vendedor = registro.local_compra_vendedor, data_compra = registro.data_compra,
      custo_unitario = registro.custo_unitario, custo_aquisicao = registro.custo_aquisicao,
      data_validade = registro.data_validade, potencia_watts = registro.potencia_watts,
      horas_uso_dia = registro.horas_uso_dia, observacoes = registro.observacoes,
      foto_url = registro.foto_url, storage_path = registro.storage_path
    WHERE id = v_item_id AND user_id = uid;
  END IF;
  IF energetico THEN
    DELETE FROM public.itens_energia_aquarios WHERE item_id = v_item_id AND user_id = uid;
    INSERT INTO public.itens_energia_aquarios (user_id, item_id, posicao, aquario_id)
      SELECT uid, v_item_id, ord::integer, aquario
      FROM unnest(p_aquarios) WITH ORDINALITY AS a(aquario, ord);
  END IF;
  RETURN v_item_id;
END
$function$;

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
  ELSIF TG_TABLE_NAME = 'custos_manutencao' THEN
    IF NEW.fornecedor_id IS NULL AND nullif(btrim(NEW.local_compra_vendedor), '') IS NOT NULL THEN
      SELECT id INTO NEW.fornecedor_id FROM public.fornecedores
      WHERE user_id = uid AND lower(nome) = lower(btrim(NEW.local_compra_vendedor)) LIMIT 1;
    END IF;
  END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION private.propagate_catalog_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF TG_TABLE_NAME = 'marcas' THEN
    UPDATE public.itens SET marca = NEW.nome WHERE marca_id = NEW.id AND user_id = NEW.user_id;
  ELSE
    UPDATE public.itens SET local_compra_vendedor = NEW.nome WHERE fornecedor_id = NEW.id AND user_id = NEW.user_id;
    UPDATE public.custos_manutencao SET local_compra_vendedor = NEW.nome
      WHERE fornecedor_id = NEW.id AND user_id = NEW.user_id;
  END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.excluir_catalogo_item(p_tipo text, p_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE uid uuid := auth.uid(); v_pai uuid;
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
       OR EXISTS (SELECT 1 FROM public.custos_manutencao WHERE fornecedor_id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Este fornecedor está em uso em registros cadastrados e não pode ser excluído.';
    END IF;
    DELETE FROM public.fornecedores WHERE id = p_id AND user_id = uid;
  ELSE
    RAISE EXCEPTION 'Tipo de catálogo inválido.';
  END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.excluir_aquario(p_aquario_id uuid, p_destino_id uuid DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  u uuid := private.fauna_usuario(); s record; origem text; destino text;
BEGIN
  SELECT nome INTO origem FROM public.aquarios WHERE id = p_aquario_id AND user_id = u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Aquário não encontrado ou sem permissão.'; END IF;
  IF p_destino_id IS NOT NULL THEN
    IF p_destino_id = p_aquario_id THEN RAISE EXCEPTION 'Aquário de destino inválido.'; END IF;
    SELECT nome INTO destino FROM public.aquarios WHERE id = p_destino_id AND user_id = u FOR KEY SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Aquário de destino inválido.'; END IF;
  END IF;
  FOR s IN SELECT grupo_id, quantidade FROM public.fauna_saldos
    WHERE aquario_id = p_aquario_id AND user_id = u AND quantidade > 0 ORDER BY grupo_id
  LOOP
    PERFORM 1 FROM public.fauna_grupos WHERE id = s.grupo_id AND user_id = u FOR UPDATE;
    SELECT quantidade INTO s.quantidade FROM public.fauna_saldos
      WHERE grupo_id = s.grupo_id AND aquario_id = p_aquario_id AND user_id = u;
    IF s.quantidade > 0 THEN
      IF p_destino_id IS NOT NULL THEN
        INSERT INTO public.fauna_saldos (grupo_id, user_id, aquario_id, quantidade)
        VALUES (s.grupo_id, u, p_destino_id, s.quantidade)
        ON CONFLICT (grupo_id, aquario_id) DO UPDATE SET quantidade = public.fauna_saldos.quantidade + EXCLUDED.quantidade;
      END IF;
      UPDATE public.fauna_entradas SET movimentada = true WHERE grupo_id = s.grupo_id AND user_id = u;
      INSERT INTO public.fauna_movimentos (grupo_id, user_id, tipo, quantidade, aquario_origem_id, aquario_destino_id,
        origem_nome, destino_nome, status, motivo, data_movimento)
      VALUES (s.grupo_id, u, CASE WHEN p_destino_id IS NULL THEN 'baixa' ELSE 'transferencia' END,
        s.quantidade, p_aquario_id, p_destino_id, origem, destino,
        CASE WHEN p_destino_id IS NULL THEN 'excluido' ELSE NULL END, 'Exclusão de aquário', current_date);
    END IF;
  END LOOP;
  IF p_destino_id IS NOT NULL THEN
    UPDATE public.fauna SET aquario_id = p_destino_id WHERE aquario_id = p_aquario_id AND user_id = u;
  END IF;
  UPDATE public.itens SET aquario_id = p_destino_id WHERE aquario_id = p_aquario_id AND user_id = u;
  UPDATE public.itens_energia_aquarios SET aquario_id = p_destino_id
    WHERE aquario_id = p_aquario_id AND user_id = u;
  DELETE FROM public.aquarios WHERE id = p_aquario_id AND user_id = u;
END
$function$;

CREATE OR REPLACE FUNCTION private.processar_notificacoes_agendadas(p_hoje date, p_tabela text DEFAULT NULL, p_id uuid DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT a.user_id, 'rotina_prevista', 'Fazer hoje — TPA',
    a.nome || ' · ' || to_char(p_hoje, 'DD/MM/YYYY'), a.id,
    'tpa:' || a.id::text || ':' || p_hoje::text, jsonb_build_object('date', p_hoje)
  FROM public.aquarios a
  WHERE a.proxima_tpa_prevista = p_hoje
    AND (p_tabela IS NULL OR (p_tabela = 'aquarios' AND a.id = p_id))
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;

  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT r.user_id, 'rotina_prevista', 'Fazer hoje — ' || r.titulo,
    'Tarefa ' || CASE WHEN r.tipo_rotina = 'recorrente' THEN 'recorrente' ELSE 'pontual' END
      || ' · ' || to_char(p_hoje, 'DD/MM/YYYY'), r.aquario_id,
    'rotina:' || r.id::text || ':' || p_hoje::text, jsonb_build_object('date', p_hoje, 'rotina_id', r.id)
  FROM public.rotinas r
  WHERE r.status = 'pendente' AND r.tipo_rotina IN ('pontual', 'recorrente')
    AND (p_tabela IS NULL OR (p_tabela = 'rotinas' AND r.id = p_id))
    AND r.data_referencia <= p_hoje AND (r.data_fim IS NULL OR r.data_fim >= p_hoje)
    AND NOT EXISTS (SELECT 1 FROM public.rotinas_historico_execucoes h
      WHERE h.rotina_id = r.id AND h.data_prevista = p_hoje)
    AND ((r.tipo_rotina = 'pontual' AND r.data_referencia = p_hoje)
      OR (r.tipo_rotina = 'recorrente' AND (
        (r.frequencia_unidade IN ('diaria', 'semanal')
          AND (p_hoje - r.data_referencia) % (r.frequencia_valor *
            CASE WHEN r.frequencia_unidade = 'semanal' THEN 7 ELSE 1 END) = 0)
        OR (r.frequencia_unidade IN ('mensal', 'anual')
          AND (((extract(year FROM p_hoje)::integer - extract(year FROM r.data_referencia)::integer) * 12
            + extract(month FROM p_hoje)::integer - extract(month FROM r.data_referencia)::integer)
              % (r.frequencia_valor * CASE WHEN r.frequencia_unidade = 'anual' THEN 12 ELSE 1 END)) = 0
          AND (r.data_referencia + make_interval(months =>
            (extract(year FROM p_hoje)::integer - extract(year FROM r.data_referencia)::integer) * 12
              + extract(month FROM p_hoje)::integer - extract(month FROM r.data_referencia)::integer))::date = p_hoje)
      )))
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;
END
$function$;

DROP TABLE public.itens_estoque_movimentos;
DROP TABLE public.itens_estoque_saldos;
DROP TABLE public.itens_historico_compras;
DROP TABLE public.itens_unidades_eventos;
DROP TABLE public.itens_unidades;
DROP TABLE public.itens_estoque_lotes;
DROP TABLE public.itens_estoque_locais;
DROP TABLE public.itens_movimentacoes_log;

CREATE OR REPLACE FUNCTION public.related_owner()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
DECLARE v_owner uuid;
BEGIN
  IF NEW.aquario_id IS NOT NULL THEN
    SELECT user_id INTO v_owner FROM public.aquarios WHERE id = NEW.aquario_id;
    IF v_owner IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Aquário sem permissão';
    END IF;
  END IF;
  RETURN NEW;
END
$function$;

ALTER TABLE public.itens
  DROP COLUMN categoria,
  DROP COLUMN natureza_estoque,
  DROP COLUMN quantidade_atual,
  DROP COLUMN quantidade_minima_alerta,
  DROP COLUMN status,
  DROP COLUMN controles_item;

DROP FUNCTION public.dar_baixa_consumivel(uuid, numeric);
DROP FUNCTION public.criar_local_estoque(text, uuid);
DROP FUNCTION public.mover_estoque_item(uuid, text, numeric, uuid, uuid, uuid, numeric, date, text, text, boolean);
DROP FUNCTION public.registrar_entrada_estoque(uuid, numeric, numeric, date, text, text, uuid, boolean, text, date, date, date);
DROP FUNCTION public.registrar_reposicao_item(uuid, numeric, numeric, date, text, text);
DROP FUNCTION public.registrar_evento_unidade(uuid, text, date, date, numeric, text);
DROP FUNCTION public.item_log_fn();
DROP FUNCTION private.inicializar_estoque_item();
DROP FUNCTION private.integrar_unidade_patrimonial();
DROP FUNCTION private.notificar_estoque_baixo();
DROP FUNCTION private.preparar_local_unidade();
DROP FUNCTION private.proteger_total_estoque();
DROP FUNCTION private.registrar_movimento_saldo_estoque();
DROP FUNCTION private.registrar_saldo_item();
DROP FUNCTION private.sincronizar_total_estoque();
DROP FUNCTION private.validar_evento_unidade();
DROP FUNCTION private.validar_local_estoque();
DROP FUNCTION private.validar_saldo_estoque();
DROP FUNCTION private.validar_unidade_item();
DROP FUNCTION private.validar_validade_compra();

REVOKE ALL ON FUNCTION public.salvar_item_compra(jsonb, uuid[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.salvar_item_compra(jsonb, uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.processar_validade_itens()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date; total integer;
BEGIN
  INSERT INTO public.notificacoes(user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT i.user_id,
    CASE WHEN i.data_validade = hoje THEN 'item_validade_hoje' ELSE 'item_validade_proxima' END,
    CASE WHEN i.data_validade = hoje THEN 'Vence hoje — ' ELSE 'Próximo do vencimento — ' END || i.subcategoria_item,
    format('%s%s vence em %s. Quantidade comprada: %s %s.', i.subcategoria_item,
      CASE WHEN nullif(btrim(i.marca), '') IS NULL THEN '' ELSE ' · ' || i.marca END,
      to_char(i.data_validade, 'DD/MM/YYYY'), i.quantidade_compra, i.unidade_medida),
    i.aquario_id,
    'validade:item:' || i.id::text || ':' || i.data_validade::text || ':' ||
      CASE WHEN i.data_validade = hoje THEN 'hoje' ELSE '5dias' END,
    jsonb_build_object('item_id', i.id, 'lote_id', NULL, 'validade', i.data_validade)
  FROM public.itens i
  JOIN public.catalogo_itens c ON c.id = i.item_catalogo_id AND c.user_id = i.user_id AND c.tem_validade
  WHERE i.quantidade_compra > 0 AND i.data_validade IN (hoje, hoje + 5)
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;
  GET DIAGNOSTICS total = ROW_COUNT;
  RETURN total;
END
$function$;

COMMIT;
