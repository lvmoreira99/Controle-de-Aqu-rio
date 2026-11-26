CREATE TABLE public.itens_estoque_locais (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  nome text NOT NULL CHECK (length(btrim(nome)) BETWEEN 1 AND 120),
  aquario_id uuid REFERENCES public.aquarios(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, nome)
);

CREATE TABLE public.itens_estoque_lotes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  item_id uuid NOT NULL REFERENCES public.itens(id) ON DELETE CASCADE,
  codigo text,
  data_fabricacao date,
  data_abertura date,
  validade date,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (data_fabricacao IS NULL OR data_abertura IS NULL OR data_abertura >= data_fabricacao),
  CHECK (data_fabricacao IS NULL OR validade IS NULL OR validade >= data_fabricacao),
  CHECK (data_abertura IS NULL OR validade IS NULL OR validade >= data_abertura)
);

CREATE TABLE public.itens_estoque_saldos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  item_id uuid NOT NULL REFERENCES public.itens(id) ON DELETE CASCADE,
  local_id uuid NOT NULL REFERENCES public.itens_estoque_locais(id) ON DELETE CASCADE,
  lote_id uuid REFERENCES public.itens_estoque_lotes(id) ON DELETE CASCADE,
  unidade_id uuid REFERENCES public.itens_unidades(id) ON DELETE CASCADE,
  quantidade numeric(14,3) NOT NULL DEFAULT 0 CHECK (quantidade >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT (lote_id IS NOT NULL AND unidade_id IS NOT NULL)),
  CHECK (unidade_id IS NULL OR quantidade IN (0, 1))
);

CREATE UNIQUE INDEX itens_saldo_generico_unique ON public.itens_estoque_saldos (item_id, local_id)
  WHERE lote_id IS NULL AND unidade_id IS NULL;
CREATE UNIQUE INDEX itens_saldo_lote_unique ON public.itens_estoque_saldos (item_id, local_id, lote_id)
  WHERE lote_id IS NOT NULL;
CREATE UNIQUE INDEX itens_saldo_unidade_unique ON public.itens_estoque_saldos (item_id, unidade_id)
  WHERE unidade_id IS NOT NULL;
CREATE INDEX itens_saldo_user_item_idx ON public.itens_estoque_saldos (user_id, item_id);
CREATE INDEX itens_lote_validade_idx ON public.itens_estoque_lotes (user_id, validade);

ALTER TABLE public.itens_unidades ADD COLUMN local_id uuid;
ALTER TABLE public.itens_estoque_movimentos
  ADD COLUMN local_origem_id uuid REFERENCES public.itens_estoque_locais(id) ON DELETE SET NULL,
  ADD COLUMN local_destino_id uuid REFERENCES public.itens_estoque_locais(id) ON DELETE SET NULL,
  ADD COLUMN lote_id uuid REFERENCES public.itens_estoque_lotes(id) ON DELETE SET NULL,
  ADD COLUMN unidade_id uuid REFERENCES public.itens_unidades(id) ON DELETE SET NULL,
  ADD COLUMN operacao_id uuid;
ALTER TABLE public.itens_estoque_movimentos DROP CONSTRAINT itens_estoque_movimentos_tipo_check;
ALTER TABLE public.itens_estoque_movimentos ADD CONSTRAINT itens_estoque_movimentos_tipo_check
  CHECK (tipo IN (
    'saldo_inicial', 'entrada', 'consumo', 'ajuste_positivo', 'ajuste_negativo',
    'perda', 'descarte', 'transferencia', 'devolucao', 'patrimonio_entrada', 'patrimonio_saida'
  ));
DROP TRIGGER IF EXISTS itens_registrar_saldo ON public.itens;
ALTER TABLE public.itens
  ALTER COLUMN quantidade_atual TYPE numeric(14,3),
  ALTER COLUMN quantidade_minima_alerta TYPE numeric(14,3);
ALTER TABLE public.itens_estoque_movimentos
  ALTER COLUMN quantidade TYPE numeric(14,3),
  ALTER COLUMN saldo_anterior TYPE numeric(14,3),
  ALTER COLUMN saldo_posterior TYPE numeric(14,3);

INSERT INTO public.itens_estoque_locais (user_id, nome)
SELECT DISTINCT user_id, 'Estoque principal' FROM public.itens
ON CONFLICT (user_id, nome) DO NOTHING;

INSERT INTO public.itens_estoque_locais (user_id, nome)
SELECT DISTINCT unidades.user_id, coalesce(nullif(btrim(unidades.localizacao), ''), 'Estoque principal')
FROM public.itens_unidades AS unidades
ON CONFLICT (user_id, nome) DO NOTHING;

UPDATE public.itens_unidades AS unidades
SET local_id = locais.id
FROM public.itens_estoque_locais AS locais
WHERE locais.user_id = unidades.user_id
  AND locais.nome = coalesce(nullif(btrim(unidades.localizacao), ''), 'Estoque principal');

ALTER TABLE public.itens_unidades
  ADD CONSTRAINT itens_unidades_local_id_fkey FOREIGN KEY (local_id)
    REFERENCES public.itens_estoque_locais(id) ON DELETE CASCADE;
CREATE INDEX itens_unidades_local_idx ON public.itens_unidades (local_id);

INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, quantidade)
SELECT itens.user_id, itens.id, locais.id, itens.quantidade_atual
FROM public.itens
JOIN public.itens_estoque_locais AS locais
  ON locais.user_id = itens.user_id AND locais.nome = 'Estoque principal'
WHERE itens.quantidade_atual > 0;

UPDATE public.itens_estoque_movimentos AS movimentos
SET local_destino_id = locais.id
FROM public.itens_estoque_locais AS locais
WHERE movimentos.item_id IS NOT NULL
  AND movimentos.tipo IN ('saldo_inicial', 'entrada', 'ajuste_positivo')
  AND locais.user_id = movimentos.user_id
  AND locais.nome = 'Estoque principal';

UPDATE public.itens_estoque_movimentos AS movimentos
SET local_origem_id = locais.id
FROM public.itens_estoque_locais AS locais
WHERE movimentos.item_id IS NOT NULL
  AND movimentos.tipo IN ('consumo', 'ajuste_negativo', 'perda', 'descarte', 'patrimonio_saida')
  AND locais.user_id = movimentos.user_id
  AND locais.nome = 'Estoque principal';

DO $integrar_unidades$
DECLARE
  unidade record;
  v_local_id uuid;
  saldo_generico public.itens_estoque_saldos%ROWTYPE;
  descontar numeric;
BEGIN
  FOR unidade IN
    SELECT unidades.*, itens.nome AS nome_atual
    FROM public.itens_unidades AS unidades
    JOIN public.itens AS itens ON itens.id = unidades.item_id AND itens.user_id = unidades.user_id
    ORDER BY unidades.created_at, unidades.id
  LOOP
    v_local_id := unidade.local_id;
    SELECT * INTO saldo_generico FROM public.itens_estoque_saldos
    WHERE item_id = unidade.item_id AND itens_estoque_saldos.local_id = v_local_id
      AND lote_id IS NULL AND unidade_id IS NULL
    FOR UPDATE;
    descontar := CASE WHEN unidade.status = 'descartado' THEN 0
      ELSE least(coalesce(saldo_generico.quantidade, 0), 1) END;
    IF saldo_generico.id IS NOT NULL AND descontar > 0 THEN
      UPDATE public.itens_estoque_saldos SET quantidade = quantidade - descontar WHERE id = saldo_generico.id;
    END IF;
    INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, unidade_id, quantidade)
    VALUES (unidade.user_id, unidade.item_id, v_local_id, unidade.id, CASE WHEN unidade.status = 'descartado' THEN 0 ELSE 1 END);
    IF unidade.status <> 'descartado' AND descontar > 0 THEN
      INSERT INTO public.itens_estoque_movimentos
        (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
         local_origem_id, unidade_id, observacoes)
      VALUES (unidade.user_id, unidade.item_id, unidade.nome_atual, 'patrimonio_saida', descontar,
        'un', saldo_generico.quantidade, saldo_generico.quantidade - descontar,
        v_local_id, unidade.id, 'Saldo genérico convertido em unidade patrimonial.');
    END IF;
    IF unidade.status <> 'descartado' THEN
      INSERT INTO public.itens_estoque_movimentos
        (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
         local_destino_id, unidade_id, observacoes)
      VALUES (unidade.user_id, unidade.item_id, unidade.nome_atual, 'patrimonio_entrada', 1,
        'un', greatest(0, coalesce(saldo_generico.quantidade, 0) - descontar),
        greatest(0, coalesce(saldo_generico.quantidade, 0) - descontar) + 1,
        v_local_id, unidade.id, 'Unidade patrimonial integrada ao saldo.');
    END IF;
  END LOOP;
END
$integrar_unidades$;

CREATE OR REPLACE FUNCTION private.validar_local_estoque()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
BEGIN
  IF NEW.aquario_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.aquarios
    WHERE id = NEW.aquario_id AND user_id = NEW.user_id
  ) THEN RAISE EXCEPTION 'Aquário sem permissão'; END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.validar_local_estoque() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_local_validar BEFORE INSERT OR UPDATE ON public.itens_estoque_locais
  FOR EACH ROW EXECUTE FUNCTION private.validar_local_estoque();
CREATE TRIGGER itens_local_owner_insert BEFORE INSERT ON public.itens_estoque_locais
  FOR EACH ROW EXECUTE FUNCTION public.owner_insert();
CREATE TRIGGER itens_local_owner_update BEFORE UPDATE ON public.itens_estoque_locais
  FOR EACH ROW EXECUTE FUNCTION public.owner_update();

CREATE OR REPLACE FUNCTION private.validar_saldo_estoque()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = NEW.item_id AND user_id = NEW.user_id)
      OR NOT EXISTS (SELECT 1 FROM public.itens_estoque_locais WHERE id = NEW.local_id AND user_id = NEW.user_id) THEN
    RAISE EXCEPTION 'Item ou local sem permissão';
  END IF;
  IF NEW.lote_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.itens_estoque_lotes
    WHERE id = NEW.lote_id AND item_id = NEW.item_id AND user_id = NEW.user_id
  ) THEN RAISE EXCEPTION 'Lote sem permissão'; END IF;
  IF NEW.unidade_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.itens_unidades
    WHERE id = NEW.unidade_id AND item_id = NEW.item_id AND user_id = NEW.user_id
  ) THEN RAISE EXCEPTION 'Unidade patrimonial sem permissão'; END IF;
  NEW.updated_at := clock_timestamp();
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.validar_saldo_estoque() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_saldo_validar BEFORE INSERT OR UPDATE ON public.itens_estoque_saldos
  FOR EACH ROW EXECUTE FUNCTION private.validar_saldo_estoque();

CREATE OR REPLACE FUNCTION private.registrar_movimento_saldo_estoque()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  contexto jsonb;
  saldo public.itens_estoque_saldos%ROWTYPE;
  antes numeric;
  depois numeric;
  mudanca numeric;
  item_nome text;
  item_unidade text;
BEGIN
  contexto := nullif(current_setting('aquario.estoque_contexto', true), '')::jsonb;
  IF contexto IS NULL THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RAISE EXCEPTION 'Movimente o estoque usando uma operação autorizada.';
  END IF;
  IF TG_OP = 'DELETE' THEN
    saldo := OLD;
  ELSE
    saldo := NEW;
  END IF;
  IF (contexto->>'item_id')::uuid IS DISTINCT FROM saldo.item_id THEN
    RAISE EXCEPTION 'Contexto de movimentação inválido.';
  END IF;
  antes := CASE WHEN TG_OP = 'INSERT' THEN 0 ELSE OLD.quantidade END;
  depois := CASE WHEN TG_OP = 'DELETE' THEN 0 ELSE NEW.quantidade END;
  mudanca := depois - antes;
  IF contexto->>'tipo' = 'transferencia' AND mudanca > 0 THEN
    RETURN NEW;
  END IF;
  IF mudanca = 0 THEN
    IF TG_OP = 'UPDATE' AND OLD.local_id IS DISTINCT FROM NEW.local_id AND OLD.quantidade > 0 THEN
      SELECT nome, unidade_medida INTO item_nome, item_unidade
      FROM public.itens WHERE id = saldo.item_id;
      INSERT INTO public.itens_estoque_movimentos
        (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
         observacoes, local_origem_id, local_destino_id, lote_id, unidade_id, operacao_id)
      VALUES (
        saldo.user_id, saldo.item_id, item_nome, 'transferencia', OLD.quantidade,
        item_unidade, OLD.quantidade, NEW.quantidade, contexto->>'observacoes',
        OLD.local_id, NEW.local_id, NEW.lote_id, NEW.unidade_id,
        coalesce(nullif(contexto->>'operacao_id', '')::uuid, gen_random_uuid())
      );
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;
  SELECT nome, unidade_medida INTO item_nome, item_unidade
  FROM public.itens WHERE id = saldo.item_id;
  INSERT INTO public.itens_estoque_movimentos
    (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
     custo, data_compra, fornecedor, observacoes, local_origem_id, local_destino_id, lote_id, unidade_id, operacao_id)
  VALUES (
    saldo.user_id, saldo.item_id, item_nome, contexto->>'tipo', abs(mudanca), item_unidade, antes, depois,
    nullif(contexto->>'custo', '')::numeric, nullif(contexto->>'data', '')::date,
    contexto->>'fornecedor', contexto->>'observacoes',
    nullif(contexto->>'local_origem_id', '')::uuid,
    nullif(contexto->>'local_destino_id', '')::uuid,
    saldo.lote_id, saldo.unidade_id,
    coalesce(nullif(contexto->>'operacao_id', '')::uuid, gen_random_uuid())
  );
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.registrar_movimento_saldo_estoque() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_saldo_registrar_movimento AFTER INSERT OR UPDATE OR DELETE
  ON public.itens_estoque_saldos FOR EACH ROW EXECUTE FUNCTION private.registrar_movimento_saldo_estoque();

CREATE OR REPLACE FUNCTION private.sincronizar_total_estoque()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_item_id uuid;
  total numeric;
  contexto_anterior text := current_setting('aquario.sincronizar_estoque', true);
BEGIN
  v_item_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.item_id ELSE NEW.item_id END;
  IF NOT EXISTS (SELECT 1 FROM public.itens WHERE id = v_item_id) THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;
  SELECT coalesce(sum(quantidade), 0) INTO total
  FROM public.itens_estoque_saldos WHERE itens_estoque_saldos.item_id = v_item_id;
  PERFORM set_config('aquario.sincronizar_estoque', v_item_id::text, true);
  UPDATE public.itens SET quantidade_atual = total WHERE id = v_item_id;
  PERFORM set_config('aquario.sincronizar_estoque', coalesce(contexto_anterior, ''), true);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.sincronizar_total_estoque() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_saldo_sincronizar AFTER INSERT OR UPDATE OR DELETE
  ON public.itens_estoque_saldos FOR EACH ROW EXECUTE FUNCTION private.sincronizar_total_estoque();

CREATE OR REPLACE FUNCTION private.proteger_total_estoque()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
BEGIN
  IF NEW.unidade_medida IS DISTINCT FROM OLD.unidade_medida AND OLD.quantidade_atual <> 0 THEN
    RAISE EXCEPTION 'Não é possível alterar a unidade enquanto houver saldo. Registre a saída antes de mudar a unidade.';
  END IF;
  IF NEW.quantidade_atual IS DISTINCT FROM OLD.quantidade_atual
      AND current_setting('aquario.sincronizar_estoque', true) IS DISTINCT FROM NEW.id::text THEN
    RAISE EXCEPTION 'Altere o saldo usando os formulários de movimentação do estoque.';
  END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.proteger_total_estoque() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_proteger_total_estoque BEFORE UPDATE OF quantidade_atual, unidade_medida ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.proteger_total_estoque();

CREATE OR REPLACE FUNCTION private.preparar_local_unidade()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  novo_local uuid;
  dono uuid;
BEGIN
  dono := coalesce(NEW.user_id, auth.uid());
  IF TG_OP = 'UPDATE' AND NEW.local_id IS NULL THEN NEW.local_id := OLD.local_id; END IF;
  NEW.user_id := dono;
  IF NEW.local_id IS NULL THEN
    SELECT id INTO novo_local FROM public.itens_estoque_locais
    WHERE user_id = dono AND nome = coalesce(nullif(btrim(NEW.localizacao), ''), 'Estoque principal');
    IF novo_local IS NULL THEN
      INSERT INTO public.itens_estoque_locais (user_id, nome)
      VALUES (dono, coalesce(nullif(btrim(NEW.localizacao), ''), 'Estoque principal'))
      ON CONFLICT (user_id, nome) DO UPDATE SET nome = excluded.nome
      RETURNING id INTO novo_local;
    END IF;
    NEW.local_id := novo_local;
  END IF;
  SELECT nome INTO NEW.localizacao FROM public.itens_estoque_locais
  WHERE id = NEW.local_id AND user_id = NEW.user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Local de estoque sem permissão.'; END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.preparar_local_unidade() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_unidade_preparar_local BEFORE INSERT OR UPDATE OF local_id, localizacao
  ON public.itens_unidades FOR EACH ROW EXECUTE FUNCTION private.preparar_local_unidade();
ALTER TABLE public.itens_unidades ALTER COLUMN local_id SET NOT NULL;

CREATE OR REPLACE FUNCTION private.inicializar_estoque_item()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  local_id uuid;
  contexto_anterior text := current_setting('aquario.estoque_contexto', true);
BEGIN
  INSERT INTO public.itens_estoque_locais (user_id, nome)
  VALUES (NEW.user_id, 'Estoque principal')
  ON CONFLICT (user_id, nome) DO UPDATE SET nome = excluded.nome
  RETURNING id INTO local_id;
  PERFORM set_config('aquario.estoque_contexto',
    jsonb_build_object('item_id', NEW.id, 'tipo', 'saldo_inicial',
      'local_destino_id', local_id, 'operacao_id', gen_random_uuid())::text, true);
  INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, quantidade)
  VALUES (NEW.user_id, NEW.id, local_id, NEW.quantidade_atual);
  PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.inicializar_estoque_item() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_inicializar_estoque AFTER INSERT ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.inicializar_estoque_item();

CREATE OR REPLACE FUNCTION private.integrar_unidade_patrimonial()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_local_id uuid;
  saldo_generico public.itens_estoque_saldos%ROWTYPE;
  saldo_unidade public.itens_estoque_saldos%ROWTYPE;
  restante numeric;
  contexto_anterior text := current_setting('aquario.estoque_contexto', true);
  op uuid := gen_random_uuid();
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.item_id IS NULL THEN RETURN NEW; END IF;
    v_local_id := NEW.local_id;
    SELECT * INTO saldo_generico FROM public.itens_estoque_saldos
    WHERE item_id = NEW.item_id AND itens_estoque_saldos.local_id = v_local_id AND lote_id IS NULL AND unidade_id IS NULL
    FOR UPDATE;
    restante := coalesce(saldo_generico.quantidade, 0);
    IF restante >= 1 THEN
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'patrimonio_saida',
          'local_origem_id', v_local_id, 'unidade_id', NEW.id, 'operacao_id', op,
          'observacoes', 'Saldo não identificado convertido em unidade patrimonial.')::text, true);
      UPDATE public.itens_estoque_saldos SET quantidade = quantidade - 1 WHERE id = saldo_generico.id;
    ELSE
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'patrimonio_entrada',
          'local_destino_id', v_local_id, 'unidade_id', NEW.id, 'operacao_id', op,
          'observacoes', 'Nova unidade patrimonial cadastrada.')::text, true);
    END IF;
    IF restante >= 1 THEN
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'patrimonio_entrada',
          'local_destino_id', v_local_id, 'unidade_id', NEW.id, 'operacao_id', op,
          'observacoes', 'Saldo genérico convertido em unidade patrimonial.')::text, true);
    END IF;
    INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, unidade_id, quantidade)
    VALUES (NEW.user_id, NEW.item_id, v_local_id, NEW.id, CASE WHEN NEW.status = 'descartado' THEN 0 ELSE 1 END);
    PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
    RETURN NEW;
  END IF;

  IF NEW.item_id IS NULL THEN RETURN NEW; END IF;
  IF OLD.item_id IS DISTINCT FROM NEW.item_id OR OLD.user_id IS DISTINCT FROM NEW.user_id THEN
    RAISE EXCEPTION 'Não é possível transferir uma unidade patrimonial para outro item ou proprietário.';
  END IF;
  SELECT * INTO saldo_unidade FROM public.itens_estoque_saldos WHERE unidade_id = NEW.id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Saldo da unidade patrimonial não encontrado.'; END IF;
  IF NEW.local_id IS DISTINCT FROM OLD.local_id THEN
    IF OLD.status <> 'descartado' AND NEW.status = 'descartado' THEN
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'patrimonio_saida',
          'local_origem_id', OLD.local_id, 'local_destino_id', NEW.local_id,
          'unidade_id', NEW.id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET local_id = NEW.local_id, quantidade = 0
      WHERE id = saldo_unidade.id AND quantidade = 1;
    ELSIF OLD.status = 'descartado' AND NEW.status <> 'descartado' THEN
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'patrimonio_entrada',
          'local_origem_id', OLD.local_id, 'local_destino_id', NEW.local_id,
          'unidade_id', NEW.id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET local_id = NEW.local_id, quantidade = 1
      WHERE id = saldo_unidade.id AND quantidade = 0;
    ELSIF OLD.status <> 'descartado' THEN
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'transferencia',
          'local_origem_id', OLD.local_id, 'local_destino_id', NEW.local_id,
          'unidade_id', NEW.id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET local_id = NEW.local_id
      WHERE id = saldo_unidade.id;
    ELSE
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'transferencia',
          'local_origem_id', OLD.local_id, 'local_destino_id', NEW.local_id,
          'unidade_id', NEW.id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET local_id = NEW.local_id
      WHERE id = saldo_unidade.id;
    END IF;
  ELSIF OLD.status IS DISTINCT FROM NEW.status THEN
    IF OLD.status <> 'descartado' AND NEW.status = 'descartado' THEN
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'patrimonio_saida',
          'local_origem_id', OLD.local_id, 'unidade_id', NEW.id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET quantidade = 0 WHERE id = saldo_unidade.id AND quantidade = 1;
    ELSIF OLD.status = 'descartado' AND NEW.status <> 'descartado' THEN
      PERFORM set_config('aquario.estoque_contexto',
        jsonb_build_object('item_id', NEW.item_id, 'tipo', 'patrimonio_entrada',
          'local_destino_id', OLD.local_id, 'unidade_id', NEW.id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET quantidade = 1 WHERE id = saldo_unidade.id AND quantidade = 0;
    END IF;
  END IF;
  PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.integrar_unidade_patrimonial() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_unidade_integrar AFTER INSERT OR UPDATE OF status, local_id, item_id, user_id
  ON public.itens_unidades FOR EACH ROW EXECUTE FUNCTION private.integrar_unidade_patrimonial();

CREATE OR REPLACE FUNCTION public.criar_local_estoque(p_nome text, p_aquario_id uuid DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  id_local uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF p_nome IS NULL OR length(btrim(p_nome)) NOT BETWEEN 1 AND 120 THEN RAISE EXCEPTION 'Informe um nome de local válido.'; END IF;
  IF p_aquario_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.aquarios WHERE id = p_aquario_id AND user_id = auth.uid()
  ) THEN RAISE EXCEPTION 'Aquário sem permissão.'; END IF;
  INSERT INTO public.itens_estoque_locais (user_id, nome, aquario_id)
  VALUES (auth.uid(), btrim(p_nome), p_aquario_id)
  ON CONFLICT (user_id, nome) DO UPDATE SET aquario_id = coalesce(excluded.aquario_id, itens_estoque_locais.aquario_id)
  RETURNING id INTO id_local;
  RETURN id_local;
END
$function$;
REVOKE ALL ON FUNCTION public.criar_local_estoque(text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.criar_local_estoque(text,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.registrar_entrada_estoque(
  p_item_id uuid, p_quantidade numeric, p_valor_pago numeric, p_data_compra date,
  p_fornecedor text, p_observacoes text, p_local_id uuid DEFAULT NULL,
  p_controlar_lote boolean DEFAULT false, p_codigo_lote text DEFAULT NULL,
  p_data_fabricacao date DEFAULT NULL, p_data_abertura date DEFAULT NULL, p_validade date DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  item public.itens%ROWTYPE;
  v_local_id uuid;
  lote uuid;
  contexto_anterior text := current_setting('aquario.estoque_contexto', true);
  op uuid := gen_random_uuid();
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF p_quantidade IS NULL OR p_quantidade <= 0 OR p_quantidade <> round(p_quantidade, 3)
      OR p_valor_pago IS NULL OR p_valor_pago < 0 THEN RAISE EXCEPTION 'Quantidade ou valor de entrada inválido.'; END IF;
  SELECT * INTO item FROM public.itens WHERE id = p_item_id AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND OR item.natureza_estoque <> 'consumivel' THEN RAISE EXCEPTION 'Consumível não encontrado.'; END IF;
  IF p_local_id IS NULL THEN
    INSERT INTO public.itens_estoque_locais (user_id, nome) VALUES (auth.uid(), 'Estoque principal')
    ON CONFLICT (user_id, nome) DO UPDATE SET nome = excluded.nome RETURNING id INTO v_local_id;
  ELSE
    SELECT id INTO v_local_id FROM public.itens_estoque_locais WHERE id = p_local_id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Local de estoque não encontrado.'; END IF;
  END IF;
  IF coalesce(p_controlar_lote, false) THEN
    IF p_data_abertura IS NOT NULL AND p_data_fabricacao IS NOT NULL AND p_data_abertura < p_data_fabricacao
        OR p_validade IS NOT NULL AND p_data_fabricacao IS NOT NULL AND p_validade < p_data_fabricacao
        OR p_validade IS NOT NULL AND p_data_abertura IS NOT NULL AND p_validade < p_data_abertura THEN
      RAISE EXCEPTION 'As datas do lote são inconsistentes.';
    END IF;
    INSERT INTO public.itens_estoque_lotes
      (user_id, item_id, codigo, data_fabricacao, data_abertura, validade)
    VALUES (auth.uid(), item.id, nullif(btrim(p_codigo_lote), ''), p_data_fabricacao, p_data_abertura, p_validade)
    RETURNING id INTO lote;
  ELSIF p_codigo_lote IS NOT NULL OR p_data_fabricacao IS NOT NULL OR p_data_abertura IS NOT NULL OR p_validade IS NOT NULL THEN
    RAISE EXCEPTION 'Ative o controle de lote para preencher os dados do lote.';
  END IF;
  PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
    'item_id', item.id, 'tipo', 'entrada', 'custo', p_valor_pago,
    'data', coalesce(p_data_compra, current_date), 'fornecedor', p_fornecedor,
    'observacoes', p_observacoes, 'local_destino_id', v_local_id, 'lote_id', lote,
    'operacao_id', op)::text, true);
  IF lote IS NULL THEN
    INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, quantidade)
    VALUES (auth.uid(), item.id, v_local_id, p_quantidade)
    ON CONFLICT (item_id, local_id) WHERE lote_id IS NULL AND unidade_id IS NULL
    DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
  ELSE
    INSERT INTO public.itens_estoque_saldos (user_id, item_id, local_id, lote_id, quantidade)
    VALUES (auth.uid(), item.id, v_local_id, lote, p_quantidade)
    ON CONFLICT (item_id, local_id, lote_id) WHERE lote_id IS NOT NULL
    DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
  END IF;
  UPDATE public.itens SET
    custo_aquisicao = p_valor_pago,
    local_compra_vendedor = coalesce(nullif(btrim(p_fornecedor), ''), local_compra_vendedor)
  WHERE id = item.id;
  INSERT INTO public.itens_historico_compras
    (user_id, item_id, data_compra, quantidade_comprada, valor_pago, local_compra_vendedor, observacoes)
  VALUES (auth.uid(), item.id, coalesce(p_data_compra, current_date), p_quantidade,
    p_valor_pago, p_fornecedor, p_observacoes);
  PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
  RETURN lote;
END
$function$;
REVOKE ALL ON FUNCTION public.registrar_entrada_estoque(uuid,numeric,numeric,date,text,text,uuid,boolean,text,date,date,date)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_entrada_estoque(uuid,numeric,numeric,date,text,text,uuid,boolean,text,date,date,date)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.mover_estoque_item(
  p_item_id uuid, p_tipo text, p_quantidade numeric, p_local_origem_id uuid DEFAULT NULL,
  p_local_destino_id uuid DEFAULT NULL, p_lote_id uuid DEFAULT NULL,
  p_custo numeric DEFAULT NULL, p_data date DEFAULT NULL, p_fornecedor text DEFAULT NULL,
  p_observacoes text DEFAULT NULL, p_permitir_vencido boolean DEFAULT false
)
RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  item public.itens%ROWTYPE;
  origem uuid;
  destino uuid;
  saldo record;
  restante numeric;
  disponivel numeric;
  total numeric;
  lote_data date;
  contexto_anterior text := current_setting('aquario.estoque_contexto', true);
  op uuid := gen_random_uuid();
  quantidade_lote numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF p_quantidade IS NULL OR p_quantidade <= 0 OR p_quantidade <> round(p_quantidade, 3) THEN
    RAISE EXCEPTION 'Informe uma quantidade positiva com até três casas decimais.';
  END IF;
  IF p_tipo NOT IN ('consumo','perda','descarte','descarte_vencido','ajuste_positivo','ajuste_negativo','transferencia','devolucao') THEN
    RAISE EXCEPTION 'Tipo de movimentação inválido.';
  END IF;
  SELECT * INTO item FROM public.itens WHERE id = p_item_id AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado.'; END IF;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','devolucao') AND item.natureza_estoque <> 'consumivel' THEN
    RAISE EXCEPTION 'Esta operação só se aplica a consumíveis.';
  END IF;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','transferencia','ajuste_negativo') THEN
    IF p_local_origem_id IS NULL THEN RAISE EXCEPTION 'Selecione o local de origem.'; END IF;
    SELECT id INTO origem FROM public.itens_estoque_locais WHERE id = p_local_origem_id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Local de origem sem permissão.'; END IF;
  END IF;
  IF p_tipo IN ('ajuste_positivo','devolucao','transferencia') THEN
    IF p_local_destino_id IS NULL THEN RAISE EXCEPTION 'Selecione o local de destino.'; END IF;
    SELECT id INTO destino FROM public.itens_estoque_locais WHERE id = p_local_destino_id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Local de destino sem permissão.'; END IF;
  END IF;
  IF p_tipo = 'transferencia' AND origem = destino THEN RAISE EXCEPTION 'Origem e destino precisam ser diferentes.'; END IF;
  IF p_lote_id IS NOT NULL THEN
    SELECT validade INTO lote_data FROM public.itens_estoque_lotes
    WHERE id = p_lote_id AND item_id = item.id AND user_id = auth.uid();
    IF NOT FOUND THEN RAISE EXCEPTION 'Lote não encontrado.'; END IF;
    IF p_tipo = 'consumo' AND lote_data IS NOT NULL AND lote_data < current_date AND NOT coalesce(p_permitir_vencido, false) THEN
      RAISE EXCEPTION USING MESSAGE = 'ITEM_VENCIDO: este lote venceu em ' || to_char(lote_data, 'DD/MM/YYYY') || '.';
    END IF;
    IF p_tipo = 'descarte_vencido' AND (lote_data IS NULL OR lote_data >= current_date) THEN
      RAISE EXCEPTION 'O lote selecionado não está vencido.';
    END IF;
  END IF;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','ajuste_negativo','transferencia') THEN
    SELECT coalesce(sum(quantidade),0) INTO disponivel FROM public.itens_estoque_saldos
    WHERE item_id = item.id AND local_id = origem AND (p_lote_id IS NULL OR lote_id = p_lote_id)
      AND unidade_id IS NULL
      AND (p_tipo <> 'descarte_vencido' OR EXISTS (
        SELECT 1 FROM public.itens_estoque_lotes l
        WHERE l.id = itens_estoque_saldos.lote_id AND l.validade < current_date
      ));
    IF p_quantidade > disponivel THEN RAISE EXCEPTION 'Saldo insuficiente neste local ou lote.'; END IF;
  END IF;
  restante := p_quantidade;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','ajuste_negativo','transferencia') THEN
    FOR saldo IN
      SELECT s.*, l.validade
      FROM public.itens_estoque_saldos AS s
      LEFT JOIN public.itens_estoque_lotes AS l ON l.id = s.lote_id
      WHERE s.item_id = item.id AND s.local_id = origem AND s.unidade_id IS NULL
        AND s.quantidade > 0 AND (p_lote_id IS NULL OR s.lote_id = p_lote_id)
        AND (p_tipo <> 'consumo' OR coalesce(p_permitir_vencido, false) OR l.validade IS NULL OR l.validade >= current_date)
        AND (p_tipo <> 'descarte_vencido' OR l.validade < current_date)
      ORDER BY l.validade ASC NULLS LAST, s.id
      FOR UPDATE OF s
    LOOP
      EXIT WHEN restante <= 0;
      quantidade_lote := least(restante, saldo.quantidade);
      PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
        'item_id', item.id, 'tipo', CASE WHEN p_tipo = 'descarte_vencido' THEN 'descarte' ELSE p_tipo END,
        'custo', p_custo, 'data', p_data,
        'fornecedor', p_fornecedor, 'observacoes', p_observacoes,
        'local_origem_id', origem, 'local_destino_id', destino,
        'lote_id', saldo.lote_id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET quantidade = quantidade - quantidade_lote
      WHERE id = saldo.id;
      IF p_tipo = 'transferencia' THEN
        IF saldo.lote_id IS NULL THEN
          INSERT INTO public.itens_estoque_saldos (user_id,item_id,local_id,quantidade)
          VALUES (auth.uid(),item.id,destino,quantidade_lote)
          ON CONFLICT (item_id,local_id) WHERE lote_id IS NULL AND unidade_id IS NULL
          DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
        ELSE
          INSERT INTO public.itens_estoque_saldos (user_id,item_id,local_id,lote_id,quantidade)
          VALUES (auth.uid(),item.id,destino,saldo.lote_id,quantidade_lote)
          ON CONFLICT (item_id,local_id,lote_id) WHERE lote_id IS NOT NULL
          DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
        END IF;
      END IF;
      restante := restante - quantidade_lote;
    END LOOP;
    IF restante > 0 THEN
      IF p_tipo = 'consumo' AND NOT coalesce(p_permitir_vencido, false) AND p_lote_id IS NULL
          AND EXISTS (
            SELECT 1 FROM public.itens_estoque_saldos s
            JOIN public.itens_estoque_lotes l ON l.id = s.lote_id
            WHERE s.item_id = item.id AND s.local_id = origem AND s.unidade_id IS NULL
              AND s.quantidade > 0 AND l.validade < current_date
          ) THEN
        RAISE EXCEPTION USING MESSAGE = 'ITEM_VENCIDO: o estoque disponível inclui lote vencido.';
      END IF;
      RAISE EXCEPTION 'Saldo insuficiente neste local ou lote.';
    END IF;
  ELSIF p_tipo IN ('ajuste_positivo','devolucao') THEN
    PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
      'item_id', item.id, 'tipo', p_tipo, 'observacoes', p_observacoes,
      'local_destino_id', destino, 'operacao_id', op)::text, true);
    INSERT INTO public.itens_estoque_saldos (user_id,item_id,local_id,quantidade)
    VALUES (auth.uid(),item.id,destino,p_quantidade)
    ON CONFLICT (item_id,local_id) WHERE lote_id IS NULL AND unidade_id IS NULL
    DO UPDATE SET quantidade = itens_estoque_saldos.quantidade + excluded.quantidade;
  END IF;
  PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
  SELECT coalesce(sum(quantidade),0) INTO total FROM public.itens_estoque_saldos WHERE item_id = item.id;
  RETURN total;
END
$function$;
REVOKE ALL ON FUNCTION public.mover_estoque_item(uuid,text,numeric,uuid,uuid,uuid,numeric,date,text,text,boolean)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mover_estoque_item(uuid,text,numeric,uuid,uuid,uuid,numeric,date,text,text,boolean)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric)
RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  local_id uuid;
BEGIN
  SELECT id INTO local_id FROM public.itens_estoque_locais
  WHERE user_id = auth.uid() AND nome = 'Estoque principal';
  IF local_id IS NULL THEN RAISE EXCEPTION 'Local de estoque principal não encontrado.'; END IF;
  RETURN public.mover_estoque_item(
    p_item_id, 'consumo', p_quantidade_usada, local_id, NULL, NULL,
    NULL, NULL, NULL, NULL, false
  );
END
$function$;
REVOKE ALL ON FUNCTION public.dar_baixa_consumivel(uuid,numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.dar_baixa_consumivel(uuid,numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.registrar_reposicao_item(
  p_item_id uuid, p_quantidade_comprada numeric, p_valor_pago numeric,
  p_data_compra date, p_vendedor text, p_observacoes text
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  PERFORM public.registrar_entrada_estoque(
    p_item_id, p_quantidade_comprada, p_valor_pago, p_data_compra,
    p_vendedor, p_observacoes, NULL, false, NULL, NULL, NULL, NULL
  );
END
$function$;
REVOKE ALL ON FUNCTION public.registrar_reposicao_item(uuid,numeric,numeric,date,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_reposicao_item(uuid,numeric,numeric,date,text,text) TO authenticated;

ALTER TABLE public.itens_estoque_locais ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.itens_estoque_lotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.itens_estoque_saldos ENABLE ROW LEVEL SECURITY;
CREATE POLICY locais_select_own ON public.itens_estoque_locais FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
CREATE POLICY lotes_select_own ON public.itens_estoque_lotes FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
CREATE POLICY saldos_select_own ON public.itens_estoque_saldos FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
REVOKE ALL ON public.itens_estoque_locais, public.itens_estoque_lotes, public.itens_estoque_saldos
  FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.itens_estoque_locais, public.itens_estoque_lotes, public.itens_estoque_saldos TO authenticated;
GRANT ALL ON public.itens_estoque_locais, public.itens_estoque_lotes, public.itens_estoque_saldos TO service_role;
GRANT SELECT ON public.itens_estoque_movimentos TO authenticated, service_role;
GRANT UPDATE (local_id) ON public.itens_unidades TO authenticated;
GRANT ALL ON public.itens_unidades, public.itens_estoque_movimentos TO service_role;

DO $sincronizar_totais$
DECLARE
  linha record;
  contexto_anterior text := current_setting('aquario.sincronizar_estoque', true);
BEGIN
  FOR linha IN
    SELECT itens.id, coalesce(sum(saldos.quantidade), 0) AS total
    FROM public.itens
    LEFT JOIN public.itens_estoque_saldos AS saldos ON saldos.item_id = itens.id
    GROUP BY itens.id
  LOOP
    PERFORM set_config('aquario.sincronizar_estoque', linha.id::text, true);
    UPDATE public.itens SET quantidade_atual = linha.total WHERE id = linha.id;
  END LOOP;
  PERFORM set_config('aquario.sincronizar_estoque', coalesce(contexto_anterior, ''), true);
END
$sincronizar_totais$;
