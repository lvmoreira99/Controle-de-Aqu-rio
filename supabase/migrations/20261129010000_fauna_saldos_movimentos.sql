-- Os registros anteriores são preservados como legado; apenas seu saldo ativo é migrado.
BEGIN;
CREATE TABLE public.fauna_grupos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  nome_popular text NOT NULL CHECK (length(btrim(nome_popular)) > 0),
  especie_cientifica text,
  categoria_fauna text NOT NULL,
  nome_chave text GENERATED ALWAYS AS (lower(regexp_replace(btrim(nome_popular), '\s+', ' ', 'g'))) STORED,
  especie_chave text GENERATED ALWAYS AS (lower(regexp_replace(btrim(coalesce(especie_cientifica, '')), '\s+', ' ', 'g'))) STORED,
  storage_path text,
  observacoes text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (user_id, categoria_fauna, nome_chave, especie_chave)
);

CREATE TABLE public.fauna_saldos (
  grupo_id uuid NOT NULL REFERENCES public.fauna_grupos(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  aquario_id uuid NOT NULL REFERENCES public.aquarios(id) ON DELETE CASCADE,
  quantidade integer NOT NULL CHECK (quantidade >= 0),
  PRIMARY KEY (grupo_id, aquario_id)
);

CREATE TABLE public.fauna_entradas (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  grupo_id uuid NOT NULL REFERENCES public.fauna_grupos(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  aquario_id uuid REFERENCES public.aquarios(id) ON DELETE SET NULL,
  aquario_nome text NOT NULL,
  quantidade integer NOT NULL CHECK (quantidade > 0),
  custo_unitario numeric(10,2) NOT NULL CHECK (custo_unitario >= 0),
  custo_total numeric(10,2) NOT NULL CHECK (custo_total >= 0),
  tipo_entrada text NOT NULL CHECK (tipo_entrada IN ('coleta_natureza','compra','doacao','nascimento','resgate_reabilitacao','troca')),
  data_entrada date NOT NULL,
  observacoes text,
  movimentada boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE public.fauna_movimentos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  grupo_id uuid NOT NULL REFERENCES public.fauna_grupos(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  entrada_id uuid REFERENCES public.fauna_entradas(id) ON DELETE CASCADE,
  tipo text NOT NULL CHECK (tipo IN ('saldo_inicial','entrada','transferencia','baixa')),
  quantidade integer NOT NULL CHECK (quantidade > 0),
  aquario_origem_id uuid REFERENCES public.aquarios(id) ON DELETE SET NULL,
  aquario_destino_id uuid REFERENCES public.aquarios(id) ON DELETE SET NULL,
  origem_nome text,
  destino_nome text,
  status text CHECK (status IN ('morto','doado','vendido','excluido')),
  motivo text,
  data_movimento date NOT NULL,
  registrado_em timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX fauna_saldos_user_idx ON public.fauna_saldos (user_id, aquario_id);
CREATE INDEX fauna_entradas_grupo_idx ON public.fauna_entradas (grupo_id, data_entrada DESC);
CREATE INDEX fauna_movimentos_grupo_idx ON public.fauna_movimentos (grupo_id, data_movimento DESC);

ALTER TABLE public.fauna ADD COLUMN grupo_id uuid REFERENCES public.fauna_grupos(id) ON DELETE CASCADE;

INSERT INTO public.fauna_grupos (user_id, nome_popular, especie_cientifica, categoria_fauna, storage_path, observacoes)
SELECT DISTINCT ON (user_id, categoria_fauna, lower(regexp_replace(btrim(nome_popular), '\s+', ' ', 'g')),
  lower(regexp_replace(btrim(coalesce(especie_cientifica, '')), '\s+', ' ', 'g')))
  user_id, nome_popular, especie_cientifica, categoria_fauna, storage_path, observacoes
FROM public.fauna
ORDER BY user_id, categoria_fauna, lower(regexp_replace(btrim(nome_popular), '\s+', ' ', 'g')),
  lower(regexp_replace(btrim(coalesce(especie_cientifica, '')), '\s+', ' ', 'g')),
  (storage_path IS NOT NULL) DESC, created_at DESC, id;

ALTER TABLE public.fauna DISABLE TRIGGER owner_upd;
ALTER TABLE public.fauna DISABLE TRIGGER related_owner;
ALTER TABLE public.fauna DISABLE TRIGGER fauna_log;
UPDATE public.fauna f SET grupo_id = g.id
FROM public.fauna_grupos g
WHERE g.user_id = f.user_id AND g.categoria_fauna = f.categoria_fauna
  AND g.nome_chave = lower(regexp_replace(btrim(f.nome_popular), '\s+', ' ', 'g'))
  AND g.especie_chave = lower(regexp_replace(btrim(coalesce(f.especie_cientifica, '')), '\s+', ' ', 'g'));
ALTER TABLE public.fauna ENABLE TRIGGER owner_upd;
ALTER TABLE public.fauna ENABLE TRIGGER related_owner;
ALTER TABLE public.fauna ENABLE TRIGGER fauna_log;

ALTER TABLE public.fauna ALTER COLUMN grupo_id SET NOT NULL;
CREATE INDEX fauna_grupo_idx ON public.fauna (grupo_id);
INSERT INTO public.fauna_saldos (grupo_id, user_id, aquario_id, quantidade)
SELECT grupo_id, user_id, aquario_id, sum(quantidade)::integer
FROM public.fauna WHERE status = 'ativo'
GROUP BY grupo_id, user_id, aquario_id;

INSERT INTO public.fauna_movimentos (grupo_id, user_id, tipo, quantidade, aquario_destino_id, destino_nome, data_movimento, motivo)
SELECT s.grupo_id, s.user_id, 'saldo_inicial', s.quantidade, s.aquario_id, a.nome, current_date,
  'Saldo ativo preservado na migração; não representa uma nova entrada.'
FROM public.fauna_saldos s JOIN public.aquarios a ON a.id = s.aquario_id
WHERE s.quantidade > 0;

ALTER TABLE public.fauna_grupos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fauna_saldos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fauna_entradas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fauna_movimentos ENABLE ROW LEVEL SECURITY;
CREATE POLICY fauna_grupos_select ON public.fauna_grupos FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());
CREATE POLICY fauna_saldos_select ON public.fauna_saldos FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());
CREATE POLICY fauna_entradas_select ON public.fauna_entradas FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());
CREATE POLICY fauna_movimentos_select ON public.fauna_movimentos FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) AND private.profile_ok());
REVOKE ALL ON public.fauna_grupos, public.fauna_saldos, public.fauna_entradas, public.fauna_movimentos FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.fauna_grupos, public.fauna_saldos, public.fauna_entradas, public.fauna_movimentos TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.fauna FROM anon, authenticated;

CREATE OR REPLACE FUNCTION private.fauna_usuario()
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  RETURN auth.uid();
END
$function$;
REVOKE ALL ON FUNCTION private.fauna_usuario() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.fauna_adicionar_entrada(
  p_grupo_id uuid, p_aquario_id uuid, p_nome text, p_especie text, p_categoria text,
  p_quantidade integer, p_custo_unitario numeric, p_custo_total numeric,
  p_tipo text, p_data date, p_observacoes text, p_storage_path text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  u uuid := private.fauna_usuario();
  g uuid := p_grupo_id;
  e uuid;
  aquario_nome text;
BEGIN
  IF p_quantidade IS NULL OR p_quantidade < 1 OR p_custo_unitario IS NULL OR p_custo_unitario < 0
    OR p_custo_total IS NULL OR p_custo_total < 0 OR p_data IS NULL
    OR p_tipo IS NULL OR p_tipo NOT IN ('coleta_natureza','compra','doacao','nascimento','resgate_reabilitacao','troca') THEN
    RAISE EXCEPTION 'Dados de entrada inválidos.';
  END IF;
  IF p_storage_path IS NOT NULL AND split_part(p_storage_path, '/', 1) <> u::text THEN
    RAISE EXCEPTION 'Foto sem permissão.';
  END IF;
  SELECT nome INTO aquario_nome FROM public.aquarios WHERE id = p_aquario_id AND user_id = u;
  IF NOT FOUND THEN RAISE EXCEPTION 'Aquário não encontrado ou sem permissão.'; END IF;
  IF g IS NULL THEN
    IF p_nome IS NULL OR btrim(p_nome) = '' OR p_categoria IS NULL OR
      p_categoria NOT IN ('anfibio','coral','invertebrado','peixe','planta','reptil') THEN
      RAISE EXCEPTION 'Nome ou categoria inválidos.';
    END IF;
    INSERT INTO public.fauna_grupos (user_id, nome_popular, especie_cientifica, categoria_fauna, storage_path, observacoes)
    VALUES (u, btrim(p_nome), nullif(btrim(p_especie), ''), p_categoria, p_storage_path, p_observacoes)
    ON CONFLICT (user_id, categoria_fauna, nome_chave, especie_chave) DO NOTHING RETURNING id INTO g;
    IF g IS NULL THEN
      SELECT id INTO g FROM public.fauna_grupos
      WHERE user_id = u AND categoria_fauna = p_categoria
        AND nome_chave = lower(regexp_replace(btrim(p_nome), '\s+', ' ', 'g'))
        AND especie_chave = lower(regexp_replace(btrim(coalesce(p_especie, '')), '\s+', ' ', 'g'));
      IF p_storage_path IS NOT NULL THEN RAISE EXCEPTION 'Este item já existe. Use Adicionar mais no cartão para preservar sua foto.'; END IF;
    END IF;
  END IF;
  PERFORM 1 FROM public.fauna_grupos WHERE id = g AND user_id = u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado ou sem permissão.'; END IF;
  INSERT INTO public.fauna_entradas (grupo_id, user_id, aquario_id, aquario_nome, quantidade, custo_unitario, custo_total, tipo_entrada, data_entrada, observacoes)
  VALUES (g, u, p_aquario_id, aquario_nome, p_quantidade, p_custo_unitario, p_custo_total, p_tipo, p_data, p_observacoes)
  RETURNING id INTO e;
  INSERT INTO public.fauna_saldos (grupo_id, user_id, aquario_id, quantidade)
  VALUES (g, u, p_aquario_id, p_quantidade)
  ON CONFLICT (grupo_id, aquario_id) DO UPDATE SET quantidade = public.fauna_saldos.quantidade + EXCLUDED.quantidade;
  INSERT INTO public.fauna_movimentos (grupo_id, user_id, entrada_id, tipo, quantidade, aquario_destino_id, destino_nome, data_movimento)
  VALUES (g, u, e, 'entrada', p_quantidade, p_aquario_id, aquario_nome, p_data);
  RETURN g;
END
$function$;

CREATE OR REPLACE FUNCTION public.fauna_editar_grupo(
  p_grupo_id uuid, p_nome text, p_especie text, p_categoria text, p_observacoes text, p_storage_path text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE u uuid := private.fauna_usuario();
BEGIN
  IF p_nome IS NULL OR btrim(p_nome) = '' OR p_categoria IS NULL
    OR p_categoria NOT IN ('anfibio','coral','invertebrado','peixe','planta','reptil') THEN
    RAISE EXCEPTION 'Nome ou categoria inválidos.';
  END IF;
  IF p_storage_path IS NOT NULL AND split_part(p_storage_path, '/', 1) <> u::text THEN
    RAISE EXCEPTION 'Foto sem permissão.';
  END IF;
  UPDATE public.fauna_grupos SET nome_popular = btrim(p_nome),
    especie_cientifica = nullif(btrim(p_especie), ''), categoria_fauna = p_categoria,
    observacoes = p_observacoes, storage_path = p_storage_path
  WHERE id = p_grupo_id AND user_id = u;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado ou sem permissão.'; END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.fauna_movimentar(
  p_grupo_id uuid, p_origem_id uuid, p_destino_id uuid, p_quantidade integer,
  p_status text, p_data date, p_motivo text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE u uuid := private.fauna_usuario(); origem text; destino text;
BEGIN
  PERFORM 1 FROM public.fauna_grupos WHERE id = p_grupo_id AND user_id = u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado ou sem permissão.'; END IF;
  IF p_quantidade IS NULL OR p_quantidade < 1 OR p_data IS NULL THEN RAISE EXCEPTION 'Quantidade ou data inválida.'; END IF;
  SELECT nome INTO origem FROM public.aquarios WHERE id = p_origem_id AND user_id = u;
  IF NOT FOUND THEN RAISE EXCEPTION 'Aquário de origem inválido.'; END IF;
  IF p_destino_id IS NOT NULL THEN
    IF p_destino_id = p_origem_id OR p_status IS NOT NULL THEN RAISE EXCEPTION 'Transferência inválida.'; END IF;
    SELECT nome INTO destino FROM public.aquarios WHERE id = p_destino_id AND user_id = u;
    IF NOT FOUND THEN RAISE EXCEPTION 'Aquário de destino inválido.'; END IF;
  ELSIF p_status IS NULL OR p_status NOT IN ('morto','doado','vendido') THEN
    RAISE EXCEPTION 'Status de baixa inválido.';
  END IF;
  UPDATE public.fauna_saldos SET quantidade = quantidade - p_quantidade
  WHERE grupo_id = p_grupo_id AND user_id = u AND aquario_id = p_origem_id AND quantidade >= p_quantidade;
  IF NOT FOUND THEN RAISE EXCEPTION 'Saldo insuficiente no aquário de origem.'; END IF;
  IF p_destino_id IS NOT NULL THEN
    INSERT INTO public.fauna_saldos (grupo_id, user_id, aquario_id, quantidade)
    VALUES (p_grupo_id, u, p_destino_id, p_quantidade)
    ON CONFLICT (grupo_id, aquario_id) DO UPDATE SET quantidade = public.fauna_saldos.quantidade + EXCLUDED.quantidade;
  END IF;
  UPDATE public.fauna_entradas SET movimentada = true WHERE grupo_id = p_grupo_id AND user_id = u;
  INSERT INTO public.fauna_movimentos (grupo_id, user_id, tipo, quantidade, aquario_origem_id, aquario_destino_id,
    origem_nome, destino_nome, status, motivo, data_movimento)
  VALUES (p_grupo_id, u, CASE WHEN p_destino_id IS NULL THEN 'baixa' ELSE 'transferencia' END,
    p_quantidade, p_origem_id, p_destino_id, origem, destino, p_status, p_motivo, p_data);
END
$function$;

CREATE OR REPLACE FUNCTION public.fauna_editar_entrada(
  p_entrada_id uuid, p_quantidade integer, p_custo_unitario numeric, p_custo_total numeric,
  p_data date, p_tipo text, p_observacoes text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE u uuid := private.fauna_usuario(); e public.fauna_entradas%ROWTYPE; delta integer;
BEGIN
  SELECT * INTO e FROM public.fauna_entradas WHERE id = p_entrada_id AND user_id = u;
  IF NOT FOUND THEN RAISE EXCEPTION 'Entrada não encontrada.'; END IF;
  PERFORM 1 FROM public.fauna_grupos WHERE id = e.grupo_id AND user_id = u FOR UPDATE;
  SELECT * INTO e FROM public.fauna_entradas WHERE id = p_entrada_id AND user_id = u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Entrada não encontrada.'; END IF;
  IF p_quantidade IS NULL OR p_quantidade < 1 OR p_custo_unitario IS NULL OR p_custo_unitario < 0
    OR p_custo_total IS NULL OR p_custo_total < 0 OR p_data IS NULL
    OR p_tipo IS NULL OR p_tipo NOT IN ('coleta_natureza','compra','doacao','nascimento','resgate_reabilitacao','troca') THEN
    RAISE EXCEPTION 'Dados de entrada inválidos.';
  END IF;
  delta := p_quantidade - e.quantidade;
  IF delta <> 0 AND e.movimentada THEN RAISE EXCEPTION 'Não é possível alterar a quantidade de uma entrada após movimentação do item.'; END IF;
  IF delta <> 0 THEN
    UPDATE public.fauna_saldos SET quantidade = quantidade + delta
    WHERE grupo_id = e.grupo_id AND aquario_id = e.aquario_id AND user_id = u AND quantidade + delta >= 0;
    IF NOT FOUND THEN RAISE EXCEPTION 'Saldo insuficiente para alterar a entrada.'; END IF;
  END IF;
  UPDATE public.fauna_entradas SET quantidade = p_quantidade, custo_unitario = p_custo_unitario,
    custo_total = p_custo_total, data_entrada = p_data, tipo_entrada = p_tipo, observacoes = p_observacoes WHERE id = e.id;
  UPDATE public.fauna_movimentos SET quantidade = p_quantidade, data_movimento = p_data WHERE entrada_id = e.id AND tipo = 'entrada';
END
$function$;

CREATE OR REPLACE FUNCTION public.fauna_excluir_entrada(p_entrada_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE u uuid := private.fauna_usuario(); e public.fauna_entradas%ROWTYPE;
BEGIN
  SELECT * INTO e FROM public.fauna_entradas WHERE id = p_entrada_id AND user_id = u;
  IF NOT FOUND THEN RAISE EXCEPTION 'Entrada não encontrada.'; END IF;
  PERFORM 1 FROM public.fauna_grupos WHERE id = e.grupo_id AND user_id = u FOR UPDATE;
  SELECT * INTO e FROM public.fauna_entradas WHERE id = p_entrada_id AND user_id = u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Entrada não encontrada.'; END IF;
  IF e.movimentada THEN RAISE EXCEPTION 'Não é possível excluir uma entrada após movimentação do item.'; END IF;
  UPDATE public.fauna_saldos SET quantidade = quantidade - e.quantidade
  WHERE grupo_id = e.grupo_id AND aquario_id = e.aquario_id AND user_id = u AND quantidade >= e.quantidade;
  IF NOT FOUND THEN RAISE EXCEPTION 'Saldo insuficiente para excluir a entrada.'; END IF;
  DELETE FROM public.fauna_entradas WHERE id = e.id;
END
$function$;

CREATE OR REPLACE FUNCTION public.fauna_excluir_grupo(p_grupo_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE u uuid := private.fauna_usuario();
BEGIN
  DELETE FROM public.fauna_grupos WHERE id = p_grupo_id AND user_id = u;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado ou sem permissão.'; END IF;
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
    SELECT nome INTO destino FROM public.aquarios WHERE id = p_destino_id AND user_id = u;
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
    UPDATE public.itens SET aquario_id = p_destino_id WHERE aquario_id = p_aquario_id AND user_id = u;
  END IF;
  DELETE FROM public.aquarios WHERE id = p_aquario_id AND user_id = u;
END
$function$;

REVOKE ALL ON FUNCTION public.fauna_adicionar_entrada(uuid,uuid,text,text,text,integer,numeric,numeric,text,date,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fauna_editar_grupo(uuid,text,text,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fauna_movimentar(uuid,uuid,uuid,integer,text,date,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fauna_editar_entrada(uuid,integer,numeric,numeric,date,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fauna_excluir_entrada(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fauna_excluir_grupo(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fauna_adicionar_entrada(uuid,uuid,text,text,text,integer,numeric,numeric,text,date,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fauna_editar_grupo(uuid,text,text,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fauna_movimentar(uuid,uuid,uuid,integer,text,date,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fauna_editar_entrada(uuid,integer,numeric,numeric,date,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fauna_excluir_entrada(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fauna_excluir_grupo(uuid) TO authenticated;
COMMIT;
