CREATE TABLE public.itens_unidades (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  item_id uuid REFERENCES public.itens(id) ON DELETE SET NULL,
  nome_item text NOT NULL,
  identificacao text NOT NULL CHECK (length(btrim(identificacao)) BETWEEN 1 AND 150),
  numero_serie text,
  aquario_id uuid REFERENCES public.aquarios(id) ON DELETE SET NULL,
  localizacao text,
  status text NOT NULL DEFAULT 'ativo' CHECK (status IN ('ativo', 'reserva', 'manutencao', 'desativado', 'descartado')),
  estado text,
  data_compra date,
  valor_compra numeric(10,2) CHECK (valor_compra IS NULL OR valor_compra >= 0),
  fornecedor text,
  garantia_ate date,
  data_instalacao date,
  ultima_manutencao date,
  proxima_manutencao date,
  ultima_calibracao date,
  proxima_calibracao date,
  instrumento boolean NOT NULL DEFAULT false,
  faixa_medicao text,
  resolucao text,
  precisao text,
  bateria text,
  sensores text,
  observacoes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.itens_unidades_eventos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  unidade_id uuid REFERENCES public.itens_unidades(id) ON DELETE SET NULL,
  identificacao_unidade text NOT NULL,
  tipo text NOT NULL CHECK (tipo IN ('manutencao', 'reparo', 'calibracao')),
  data_evento date NOT NULL,
  proxima_data date,
  custo numeric(10,2) CHECK (custo IS NULL OR custo >= 0),
  observacoes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX itens_unidades_item_idx ON public.itens_unidades (item_id);
CREATE INDEX itens_unidades_user_idx ON public.itens_unidades (user_id);
CREATE INDEX itens_unidades_aquario_idx ON public.itens_unidades (aquario_id);
CREATE INDEX itens_unidades_eventos_unidade_idx ON public.itens_unidades_eventos (unidade_id, data_evento DESC);
CREATE INDEX itens_unidades_eventos_user_idx ON public.itens_unidades_eventos (user_id);

ALTER TABLE public.itens_unidades ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.itens_unidades_eventos ENABLE ROW LEVEL SECURITY;
CREATE POLICY unidades_select ON public.itens_unidades FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
CREATE POLICY unidades_insert ON public.itens_unidades FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok());
CREATE POLICY unidades_update ON public.itens_unidades FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok())
  WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok());
CREATE POLICY eventos_select ON public.itens_unidades_eventos FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
CREATE POLICY eventos_insert ON public.itens_unidades_eventos FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()) AND private.profile_ok());

REVOKE ALL ON public.itens_unidades, public.itens_unidades_eventos FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.itens_unidades TO authenticated;
GRANT UPDATE (identificacao, numero_serie, aquario_id, localizacao, status, estado, data_compra,
  valor_compra, fornecedor, garantia_ate, data_instalacao, ultima_manutencao, proxima_manutencao,
  ultima_calibracao, proxima_calibracao, faixa_medicao, resolucao, precisao, bateria, sensores,
  instrumento, observacoes) ON public.itens_unidades TO authenticated;
GRANT SELECT ON public.itens_unidades_eventos TO authenticated;
GRANT ALL ON public.itens_unidades, public.itens_unidades_eventos TO service_role;

CREATE OR REPLACE FUNCTION private.validar_unidade_item()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
DECLARE
  v_nome text;
BEGIN
  IF NEW.item_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.item_id IS DISTINCT FROM OLD.item_id) THEN
    SELECT nome INTO v_nome FROM public.itens WHERE id = NEW.item_id AND user_id = NEW.user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Item sem permissão'; END IF;
    NEW.nome_item := v_nome;
  ELSIF TG_OP = 'INSERT' THEN
    RAISE EXCEPTION 'Informe o item da unidade';
  END IF;
  IF NEW.aquario_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.aquario_id IS DISTINCT FROM OLD.aquario_id) AND NOT EXISTS (
    SELECT 1 FROM public.aquarios WHERE id = NEW.aquario_id AND user_id = NEW.user_id
  ) THEN RAISE EXCEPTION 'Aquário sem permissão'; END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.validar_unidade_item() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER owner_ins BEFORE INSERT ON public.itens_unidades FOR EACH ROW EXECUTE FUNCTION public.owner_insert();
CREATE TRIGGER owner_upd BEFORE UPDATE ON public.itens_unidades FOR EACH ROW EXECUTE FUNCTION public.owner_update();
CREATE TRIGGER validar_unidade BEFORE INSERT OR UPDATE ON public.itens_unidades FOR EACH ROW EXECUTE FUNCTION private.validar_unidade_item();

CREATE OR REPLACE FUNCTION private.validar_evento_unidade()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
BEGIN
  SELECT identificacao INTO NEW.identificacao_unidade FROM public.itens_unidades
  WHERE id = NEW.unidade_id AND user_id = NEW.user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unidade sem permissão'; END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.validar_evento_unidade() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER owner_ins BEFORE INSERT ON public.itens_unidades_eventos FOR EACH ROW EXECUTE FUNCTION public.owner_insert();
CREATE TRIGGER validar_evento BEFORE INSERT ON public.itens_unidades_eventos FOR EACH ROW EXECUTE FUNCTION private.validar_evento_unidade();

CREATE OR REPLACE FUNCTION public.registrar_evento_unidade(
  p_unidade_id uuid, p_tipo text, p_data date, p_proxima date, p_custo numeric, p_observacoes text
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  unidade public.itens_unidades%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão'; END IF;
  IF p_tipo IS NULL OR p_tipo NOT IN ('manutencao', 'reparo', 'calibracao')
      OR p_data IS NULL OR p_custo < 0 OR (p_proxima IS NOT NULL AND p_proxima < p_data) THEN
    RAISE EXCEPTION 'Dados de manutenção ou calibração inválidos';
  END IF;
  SELECT * INTO unidade FROM public.itens_unidades
  WHERE id = p_unidade_id AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unidade não encontrada'; END IF;
  IF p_tipo = 'calibracao' THEN
    UPDATE public.itens_unidades SET
      ultima_calibracao = p_data, proxima_calibracao = p_proxima
    WHERE id = unidade.id AND (ultima_calibracao IS NULL OR p_data >= ultima_calibracao);
  ELSE
    UPDATE public.itens_unidades SET
      ultima_manutencao = p_data, proxima_manutencao = p_proxima
    WHERE id = unidade.id AND (ultima_manutencao IS NULL OR p_data >= ultima_manutencao);
  END IF;
  INSERT INTO public.itens_unidades_eventos
    (user_id, unidade_id, identificacao_unidade, tipo, data_evento, proxima_data, custo, observacoes)
  VALUES (auth.uid(), unidade.id, unidade.identificacao, p_tipo, p_data, p_proxima, p_custo, p_observacoes);
END
$function$;
REVOKE ALL ON FUNCTION public.registrar_evento_unidade(uuid,text,date,date,numeric,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_evento_unidade(uuid,text,date,date,numeric,text) TO authenticated, service_role;
