-- Controle de Aquário: schema gerado dos catálogos do Supabase em 2026-11-25.
-- Somente para instalação em um projeto Supabase vazio. Não aplicar ao banco existente.
-- Não inclui dados de usuários, arquivos do Storage nem configurações de Auth.
-- As migrations incrementais já estão refletidas neste snapshot: não reaplicá-las.
-- A função antiga e inativa de envio push é omitida por apontar ao projeto original.
BEGIN;
DO $guard$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname IN (
      'profiles', 'user_settings', 'aquarios', 'aquario_galeria', 'fauna',
      'fauna_movimentacoes_log', 'itens', 'itens_historico_compras',
      'itens_movimentacoes_log', 'faixas_ideais_parametros', 'parametros_agua', 'catalogo_parametros_agua',
      'cronogramas_manutencao', 'custos_manutencao', 'notificacoes', 'push_subscriptions'
    )
  ) THEN
    RAISE EXCEPTION 'Este schema é apenas para um projeto vazio; use migrations no banco existente.';
  END IF;
END
$guard$;
CREATE SCHEMA IF NOT EXISTS private;
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('aquamanager-media', 'aquamanager-media', false, 5242880, ARRAY['image/jpeg','image/png','image/webp']);
CREATE TYPE public.app_role AS ENUM ('user', 'support_readonly', 'admin');

CREATE TABLE public.aquario_galeria (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  aquario_id uuid NOT NULL,
  foto_url text NOT NULL,
  storage_path text NOT NULL,
  titulo text,
  descricao text,
  data_foto date DEFAULT CURRENT_DATE NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.aquarios (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  nome text NOT NULL,
  tipo text NOT NULL,
  categoria_agua text NOT NULL,
  comprimento_cm numeric(8,2) NOT NULL,
  largura_cm numeric(8,2) NOT NULL,
  altura_cm numeric(8,2) NOT NULL,
  litragem_bruta numeric(10,2) GENERATED ALWAYS AS (round((((comprimento_cm * largura_cm) * altura_cm) / (1000)::numeric), 2)) STORED,
  tipo_filtragem text NOT NULL,
  data_montagem date DEFAULT CURRENT_DATE NOT NULL,
  status text DEFAULT 'ativo'::text NOT NULL,
  foto_capa_url text,
  foto_capa_path text,
  observacoes text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  custo_aquisicao numeric DEFAULT 0 NOT NULL
);

CREATE TABLE public.cronogramas_manutencao (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  aquario_id uuid,
  titulo text NOT NULL,
  categoria_rotina text DEFAULT 'tpa'::text NOT NULL,
  frequencia_dias integer NOT NULL,
  ultima_execucao date DEFAULT CURRENT_DATE NOT NULL,
  proxima_execucao date NOT NULL,
  custo_estimado numeric(10,2) DEFAULT 0 NOT NULL,
  gerar_custo_ao_concluir boolean DEFAULT false NOT NULL,
  ativo boolean DEFAULT true NOT NULL,
  observacoes text
);

CREATE TABLE public.custos_manutencao (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  aquario_id uuid,
  cronograma_id uuid,
  descricao text NOT NULL,
  categoria_custo text DEFAULT 'manutencao'::text NOT NULL,
  valor numeric(10,2) NOT NULL,
  data_custo date DEFAULT CURRENT_DATE NOT NULL,
  local_compra_vendedor text,
  observacoes text
);

CREATE TABLE public.faixas_ideais_parametros (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  aquario_id uuid NOT NULL,
  parametro_chave text NOT NULL,
  valor_min numeric(10,3) NOT NULL,
  valor_max numeric(10,3) NOT NULL,
  ativo boolean DEFAULT true NOT NULL
);

CREATE TABLE public.fauna (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  aquario_id uuid NOT NULL,
  nome_popular text NOT NULL,
  especie_cientifica text,
  categoria_fauna text DEFAULT 'peixe'::text NOT NULL,
  quantidade integer NOT NULL,
  custo_unitario numeric(10,2) DEFAULT 0 NOT NULL,
  custo_total numeric(10,2) DEFAULT 0 NOT NULL,
  tipo_entrada text DEFAULT 'compra'::text NOT NULL,
  data_entrada date DEFAULT CURRENT_DATE NOT NULL,
  status text DEFAULT 'ativo'::text NOT NULL,
  data_saida date,
  motivo_saida text,
  foto_url text,
  storage_path text,
  observacoes text,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.fauna_movimentacoes_log (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  fauna_id uuid NOT NULL,
  aquario_origem_id uuid,
  aquario_destino_id uuid,
  quantidade_movimentada integer NOT NULL,
  tipo_evento text NOT NULL,
  detalhes text,
  registrado_em timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.itens (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  aquario_id uuid,
  nome text NOT NULL,
  categoria text NOT NULL,
  natureza_estoque text NOT NULL,
  tem_dimensao boolean DEFAULT false NOT NULL,
  comprimento_cm numeric(8,2),
  largura_cm numeric(8,2),
  altura_cm numeric(8,2),
  especificacao_tecnica text,
  potencia_watts numeric(8,2) DEFAULT 0 NOT NULL,
  horas_uso_dia integer DEFAULT 0 NOT NULL,
  quantidade_atual numeric(10,2) DEFAULT 1 NOT NULL,
  unidade_medida text DEFAULT 'un'::text NOT NULL,
  quantidade_minima_alerta numeric(10,2) DEFAULT 0 NOT NULL,
  custo_aquisicao numeric(10,2) DEFAULT 0 NOT NULL,
  local_compra_vendedor text,
  data_inclusao date DEFAULT CURRENT_DATE NOT NULL,
  status text DEFAULT 'em_uso'::text NOT NULL,
  foto_url text,
  storage_path text,
  observacoes text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  grupo_item text,
  categoria_item text,
  subcategoria_item text,
  marca text,
  modelo text,
  sku text
);

CREATE TABLE public.itens_historico_compras (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  item_id uuid NOT NULL,
  data_compra date DEFAULT CURRENT_DATE NOT NULL,
  quantidade_comprada numeric(10,2) NOT NULL,
  valor_pago numeric(10,2) NOT NULL,
  local_compra_vendedor text,
  observacoes text,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.itens_movimentacoes_log (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  item_id uuid NOT NULL,
  aquario_origem_id uuid,
  aquario_destino_id uuid,
  registrado_em timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.notificacoes (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  tipo text NOT NULL,
  titulo text NOT NULL,
  mensagem text NOT NULL,
  aquario_id uuid,
  dedupe_key text NOT NULL,
  metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  read_at timestamp with time zone
);

CREATE TABLE public.parametros_agua (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  aquario_id uuid NOT NULL,
  data_hora timestamp with time zone DEFAULT now() NOT NULL,
  temperatura numeric(5,2),
  ph numeric(4,2),
  amonia numeric(6,3),
  nitrito numeric(6,3),
  nitrato numeric(6,2),
  gh numeric(5,2),
  kh numeric(5,2),
  fosfato numeric(6,3),
  co2 numeric(6,2),
  salinidade numeric(6,3),
  calcio numeric(6,2),
  magnesio numeric(6,2),
  reserva_alcalina numeric(5,2),
  oxigenio_dissolvido numeric(8,3),
  potassio numeric(8,3),
  ferro numeric(8,3),
  tds numeric(10,3),
  observacoes text,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.profiles (
  id uuid NOT NULL,
  nome text DEFAULT ''::text NOT NULL,
  email text DEFAULT ''::text NOT NULL,
  telefone text,
  role app_role DEFAULT 'user'::app_role NOT NULL,
  status_conta text DEFAULT 'ativo'::text NOT NULL,
  cadastro_completo boolean DEFAULT false NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.push_subscriptions (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  endpoint text NOT NULL,
  p256dh text NOT NULL,
  auth_key text NOT NULL,
  expires_at timestamp with time zone,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.user_settings (
  user_id uuid NOT NULL,
  tarifa_kwh numeric(10,4) DEFAULT 0.85 NOT NULL,
  moeda text DEFAULT 'BRL'::text NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.aquario_galeria ADD CONSTRAINT aquario_galeria_pkey PRIMARY KEY (id);

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_altura_cm_check CHECK (altura_cm > 0::numeric);

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_categoria_agua_check CHECK (categoria_agua = ANY (ARRAY['doce'::text, 'marinho'::text, 'salobro'::text]));

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_comprimento_cm_check CHECK (comprimento_cm > 0::numeric);

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_custo_aquisicao_check CHECK (custo_aquisicao >= 0::numeric);

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_largura_cm_check CHECK (largura_cm > 0::numeric);

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_nome_check CHECK (TRIM(BOTH FROM nome) <> ''::text);

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_pkey PRIMARY KEY (id);

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_status_check CHECK (status = ANY (ARRAY['ativo'::text, 'em_ciclagem'::text, 'desativado'::text]));

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_tipo_check CHECK (tipo = ANY (ARRAY['doce_comunitario'::text, 'doce_plantado'::text, 'doce_ciclideos'::text, 'marinho_fish_only'::text, 'marinho_reef'::text, 'salobro'::text, 'outro'::text]));

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_tipo_filtragem_check CHECK (tipo_filtragem = ANY (ARRAY['Canister'::text, 'Hang-On'::text, 'Sump'::text]));

ALTER TABLE public.cronogramas_manutencao ADD CONSTRAINT cronogramas_manutencao_categoria_rotina_check CHECK (categoria_rotina = ANY (ARRAY['tpa'::text, 'filtragem'::text, 'dosagem'::text, 'limpeza'::text, 'testes'::text, 'outro'::text]));

ALTER TABLE public.cronogramas_manutencao ADD CONSTRAINT cronogramas_manutencao_custo_estimado_check CHECK (custo_estimado >= 0::numeric);

ALTER TABLE public.cronogramas_manutencao ADD CONSTRAINT cronogramas_manutencao_frequencia_dias_check CHECK (frequencia_dias >= 1);

ALTER TABLE public.cronogramas_manutencao ADD CONSTRAINT cronogramas_manutencao_pkey PRIMARY KEY (id);

ALTER TABLE public.custos_manutencao ADD CONSTRAINT custos_manutencao_categoria_custo_check CHECK (categoria_custo = ANY (ARRAY['manutencao'::text, 'medicamento'::text, 'midia_refil'::text, 'energia_ajuste'::text, 'outro'::text]));

ALTER TABLE public.custos_manutencao ADD CONSTRAINT custos_manutencao_pkey PRIMARY KEY (id);

ALTER TABLE public.custos_manutencao ADD CONSTRAINT custos_manutencao_valor_check CHECK (valor >= 0::numeric);

ALTER TABLE public.faixas_ideais_parametros ADD CONSTRAINT faixas_ideais_parametros_aquario_id_parametro_chave_key UNIQUE (aquario_id, parametro_chave);

ALTER TABLE public.faixas_ideais_parametros ADD CONSTRAINT faixas_ideais_parametros_check CHECK (valor_max >= valor_min);

ALTER TABLE public.faixas_ideais_parametros ADD CONSTRAINT faixas_ideais_parametros_parametro_chave_check CHECK (parametro_chave = ANY (ARRAY['ph'::text, 'temperatura'::text, 'amonia'::text, 'nitrito'::text, 'nitrato'::text, 'co2'::text, 'calcio'::text, 'kh'::text, 'gh'::text, 'magnesio'::text, 'oxigenio_dissolvido'::text, 'fosfato'::text, 'potassio'::text, 'ferro'::text, 'salinidade'::text, 'tds'::text, 'reserva_alcalina'::text]));

ALTER TABLE public.faixas_ideais_parametros ADD CONSTRAINT faixas_ideais_parametros_pkey PRIMARY KEY (id);

ALTER TABLE public.fauna ADD CONSTRAINT fauna_categoria_fauna_check CHECK (categoria_fauna = ANY (ARRAY['peixe'::text, 'coral'::text, 'invertebrado'::text, 'planta'::text, 'anfibio'::text, 'reptil'::text]));

ALTER TABLE public.fauna ADD CONSTRAINT fauna_check CHECK (status = 'ativo'::text AND data_saida IS NULL OR status <> 'ativo'::text AND data_saida IS NOT NULL);

ALTER TABLE public.fauna ADD CONSTRAINT fauna_custo_total_check CHECK (custo_total >= 0::numeric);

ALTER TABLE public.fauna ADD CONSTRAINT fauna_custo_unitario_check CHECK (custo_unitario >= 0::numeric);

ALTER TABLE public.fauna ADD CONSTRAINT fauna_nome_popular_check CHECK (TRIM(BOTH FROM nome_popular) <> ''::text);

ALTER TABLE public.fauna ADD CONSTRAINT fauna_pkey PRIMARY KEY (id);

ALTER TABLE public.fauna ADD CONSTRAINT fauna_quantidade_check CHECK (quantidade >= 1);

ALTER TABLE public.fauna ADD CONSTRAINT fauna_status_check CHECK (status = ANY (ARRAY['ativo'::text, 'morto'::text, 'doado'::text, 'vendido'::text]));

ALTER TABLE public.fauna ADD CONSTRAINT fauna_tipo_entrada_check CHECK (tipo_entrada = ANY (ARRAY['coleta_natureza'::text, 'compra'::text, 'doacao'::text, 'nascimento'::text, 'resgate_reabilitacao'::text, 'troca'::text]));

ALTER TABLE public.fauna_movimentacoes_log ADD CONSTRAINT fauna_movimentacoes_log_pkey PRIMARY KEY (id);

ALTER TABLE public.fauna_movimentacoes_log ADD CONSTRAINT fauna_movimentacoes_log_tipo_evento_check CHECK (tipo_evento = ANY (ARRAY['criacao'::text, 'transferencia_tanque'::text, 'baixa_morte'::text, 'baixa_saida'::text, 'ajuste_lote'::text]));

ALTER TABLE public.itens ADD CONSTRAINT itens_categoria_check CHECK (categoria = ANY (ARRAY['equipamento'::text, 'planta_natural'::text, 'planta_artificial'::text, 'hardscape_decoracao'::text, 'substrato_midia'::text, 'consumivel'::text]));

ALTER TABLE public.itens ADD CONSTRAINT itens_grupo_item_check CHECK (grupo_item IS NULL OR length(btrim(grupo_item)) BETWEEN 1 AND 100);
ALTER TABLE public.itens ADD CONSTRAINT itens_categoria_item_check CHECK (categoria_item IS NULL OR length(btrim(categoria_item)) BETWEEN 1 AND 150);
ALTER TABLE public.itens ADD CONSTRAINT itens_subcategoria_item_check CHECK (subcategoria_item IS NULL OR length(btrim(subcategoria_item)) BETWEEN 1 AND 150);
ALTER TABLE public.itens ADD CONSTRAINT itens_marca_check CHECK (marca IS NULL OR length(btrim(marca)) BETWEEN 1 AND 150);
ALTER TABLE public.itens ADD CONSTRAINT itens_modelo_check CHECK (modelo IS NULL OR length(btrim(modelo)) BETWEEN 1 AND 150);
ALTER TABLE public.itens ADD CONSTRAINT itens_sku_check CHECK (sku IS NULL OR length(btrim(sku)) BETWEEN 1 AND 150);

ALTER TABLE public.itens ADD CONSTRAINT itens_custo_aquisicao_check CHECK (custo_aquisicao >= 0::numeric);

ALTER TABLE public.itens ADD CONSTRAINT itens_dimensoes_consistencia_check CHECK (tem_dimensao AND comprimento_cm IS NOT NULL AND largura_cm IS NOT NULL AND altura_cm IS NOT NULL OR NOT tem_dimensao AND comprimento_cm IS NULL AND largura_cm IS NULL AND altura_cm IS NULL);

ALTER TABLE public.itens ADD CONSTRAINT itens_horas_uso_dia_check CHECK (horas_uso_dia = ANY (ARRAY[0, 1, 2, 3, 6, 8, 12, 24]));

ALTER TABLE public.itens ADD CONSTRAINT itens_natureza_estoque_check CHECK (natureza_estoque = ANY (ARRAY['fixo'::text, 'consumivel'::text]));

ALTER TABLE public.itens ADD CONSTRAINT itens_nome_check CHECK (TRIM(BOTH FROM nome) <> ''::text);

ALTER TABLE public.itens ADD CONSTRAINT itens_pkey PRIMARY KEY (id);

ALTER TABLE public.itens ADD CONSTRAINT itens_potencia_watts_check CHECK (potencia_watts >= 0::numeric);

ALTER TABLE public.itens ADD CONSTRAINT itens_quantidade_atual_check CHECK (quantidade_atual >= 0::numeric);

ALTER TABLE public.itens ADD CONSTRAINT itens_quantidade_minima_alerta_check CHECK (quantidade_minima_alerta >= 0::numeric);

ALTER TABLE public.itens ADD CONSTRAINT itens_status_check CHECK (status = ANY (ARRAY['em_uso'::text, 'estoque_reserva'::text, 'manutencao'::text, 'descartado'::text]));

ALTER TABLE public.itens_historico_compras ADD CONSTRAINT itens_historico_compras_pkey PRIMARY KEY (id);

ALTER TABLE public.itens_historico_compras ADD CONSTRAINT itens_historico_compras_quantidade_comprada_check CHECK (quantidade_comprada > 0::numeric);

ALTER TABLE public.itens_historico_compras ADD CONSTRAINT itens_historico_compras_valor_pago_check CHECK (valor_pago >= 0::numeric);

ALTER TABLE public.itens_movimentacoes_log ADD CONSTRAINT itens_movimentacoes_log_pkey PRIMARY KEY (id);

ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_metadata_check CHECK (jsonb_typeof(metadata) = 'object'::text);

ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_pkey PRIMARY KEY (id);

ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_tipo_check CHECK (tipo = 'ciclagem_concluida'::text);

ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_user_dedupe_key UNIQUE (user_id, dedupe_key);

ALTER TABLE public.parametros_agua ADD CONSTRAINT parametros_agua_ph_check CHECK (ph IS NULL OR ph >= 0::numeric AND ph <= 14::numeric);

ALTER TABLE public.parametros_agua ADD CONSTRAINT parametros_agua_pkey PRIMARY KEY (id);

ALTER TABLE public.profiles ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);

ALTER TABLE public.profiles ADD CONSTRAINT profiles_status_conta_check CHECK (status_conta = ANY (ARRAY['ativo'::text, 'suspenso'::text]));

ALTER TABLE public.push_subscriptions ADD CONSTRAINT push_subscriptions_endpoint_check CHECK (length(btrim(endpoint)) > 0);

ALTER TABLE public.push_subscriptions ADD CONSTRAINT push_subscriptions_endpoint_key UNIQUE (endpoint);

ALTER TABLE public.push_subscriptions ADD CONSTRAINT push_subscriptions_keys_check CHECK (length(btrim(p256dh)) > 0 AND length(btrim(auth_key)) > 0);

ALTER TABLE public.push_subscriptions ADD CONSTRAINT push_subscriptions_pkey PRIMARY KEY (id);

ALTER TABLE public.user_settings ADD CONSTRAINT user_settings_pkey PRIMARY KEY (user_id);

ALTER TABLE public.user_settings ADD CONSTRAINT user_settings_tarifa_kwh_check CHECK (tarifa_kwh >= 0::numeric);

ALTER TABLE public.aquario_galeria ADD CONSTRAINT aquario_galeria_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.aquario_galeria ADD CONSTRAINT aquario_galeria_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.aquarios ADD CONSTRAINT aquarios_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.cronogramas_manutencao ADD CONSTRAINT cronogramas_manutencao_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.cronogramas_manutencao ADD CONSTRAINT cronogramas_manutencao_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.custos_manutencao ADD CONSTRAINT custos_manutencao_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.custos_manutencao ADD CONSTRAINT custos_manutencao_cronograma_id_fkey FOREIGN KEY (cronograma_id) REFERENCES cronogramas_manutencao(id) ON DELETE SET NULL;

ALTER TABLE public.custos_manutencao ADD CONSTRAINT custos_manutencao_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.faixas_ideais_parametros ADD CONSTRAINT faixas_ideais_parametros_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.faixas_ideais_parametros ADD CONSTRAINT faixas_ideais_parametros_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.fauna ADD CONSTRAINT fauna_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.fauna ADD CONSTRAINT fauna_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.fauna_movimentacoes_log ADD CONSTRAINT fauna_movimentacoes_log_fauna_id_fkey FOREIGN KEY (fauna_id) REFERENCES fauna(id) ON DELETE CASCADE;

ALTER TABLE public.fauna_movimentacoes_log ADD CONSTRAINT fauna_movimentacoes_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.itens ADD CONSTRAINT itens_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.itens ADD CONSTRAINT itens_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.itens_historico_compras ADD CONSTRAINT itens_historico_compras_item_id_fkey FOREIGN KEY (item_id) REFERENCES itens(id) ON DELETE CASCADE;

ALTER TABLE public.itens_historico_compras ADD CONSTRAINT itens_historico_compras_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.itens_movimentacoes_log ADD CONSTRAINT itens_movimentacoes_log_item_id_fkey FOREIGN KEY (item_id) REFERENCES itens(id) ON DELETE CASCADE;

ALTER TABLE public.itens_movimentacoes_log ADD CONSTRAINT itens_movimentacoes_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE SET NULL;

ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.parametros_agua ADD CONSTRAINT parametros_agua_aquario_id_fkey FOREIGN KEY (aquario_id) REFERENCES aquarios(id) ON DELETE CASCADE;

ALTER TABLE public.parametros_agua ADD CONSTRAINT parametros_agua_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.profiles ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.push_subscriptions ADD CONSTRAINT push_subscriptions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.user_settings ADD CONSTRAINT user_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

CREATE INDEX aquario_galeria_aquario_id_idx ON public.aquario_galeria USING btree (aquario_id);

CREATE INDEX aquario_galeria_user_id_idx ON public.aquario_galeria USING btree (user_id);

CREATE INDEX aquarios_user_id_idx ON public.aquarios USING btree (user_id);

CREATE INDEX cronogramas_manutencao_aquario_id_idx ON public.cronogramas_manutencao USING btree (aquario_id);

CREATE INDEX cronogramas_manutencao_user_id_idx ON public.cronogramas_manutencao USING btree (user_id);

CREATE INDEX custos_manutencao_aquario_id_idx ON public.custos_manutencao USING btree (aquario_id);

CREATE INDEX custos_manutencao_cronograma_id_idx ON public.custos_manutencao USING btree (cronograma_id);

CREATE INDEX custos_manutencao_user_id_idx ON public.custos_manutencao USING btree (user_id);

CREATE INDEX faixas_ideais_parametros_user_id_idx ON public.faixas_ideais_parametros USING btree (user_id);

CREATE INDEX fauna_aquario_id_idx ON public.fauna USING btree (aquario_id);

CREATE INDEX fauna_user_id_idx ON public.fauna USING btree (user_id);

CREATE INDEX fauna_movimentacoes_log_fauna_id_idx ON public.fauna_movimentacoes_log USING btree (fauna_id);

CREATE INDEX fauna_movimentacoes_log_user_id_idx ON public.fauna_movimentacoes_log USING btree (user_id);

CREATE INDEX itens_aquario_id_idx ON public.itens USING btree (aquario_id);

CREATE INDEX itens_user_id_idx ON public.itens USING btree (user_id);

CREATE INDEX itens_historico_compras_item_id_idx ON public.itens_historico_compras USING btree (item_id);

CREATE INDEX itens_historico_compras_user_id_idx ON public.itens_historico_compras USING btree (user_id);

CREATE INDEX itens_movimentacoes_log_item_id_idx ON public.itens_movimentacoes_log USING btree (item_id);

CREATE INDEX itens_movimentacoes_log_user_id_idx ON public.itens_movimentacoes_log USING btree (user_id);

CREATE INDEX notificacoes_aquario_id_idx ON public.notificacoes USING btree (aquario_id);

CREATE INDEX notificacoes_unread_user_created_idx ON public.notificacoes USING btree (user_id, created_at DESC) WHERE (read_at IS NULL);

CREATE INDEX parametros_agua_aquario_id_idx ON public.parametros_agua USING btree (aquario_id);

CREATE INDEX parametros_agua_user_id_idx ON public.parametros_agua USING btree (user_id);

CREATE INDEX push_subscriptions_user_id_idx ON public.push_subscriptions USING btree (user_id);

CREATE OR REPLACE FUNCTION private.apply_aquario_cycle_rule()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.status = 'em_ciclagem' THEN
    IF NEW.data_montagem <= ((clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date
      - (CASE WHEN NEW.categoria_agua = 'doce' THEN 45 ELSE 60 END)) THEN
      NEW.status := 'ativo';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION private.profile_ok()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$select exists(select 1 from public.profiles where id=auth.uid() and status_conta='ativo' and cadastro_completo)$function$
;

CREATE OR REPLACE FUNCTION public.concluir_cronograma_manutencao(p_cronograma_id uuid, p_data_execucao date DEFAULT CURRENT_DATE, p_valor_real numeric DEFAULT NULL::numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$declare c public.cronogramas_manutencao%rowtype;begin update public.cronogramas_manutencao set ultima_execucao=coalesce(p_data_execucao,current_date),proxima_execucao=coalesce(p_data_execucao,current_date)+frequencia_dias where id=p_cronograma_id and user_id=auth.uid() and ativo returning * into c;if not found then raise exception 'Cronograma inválido';end if;if c.gerar_custo_ao_concluir or coalesce(p_valor_real,0)>0 then insert into public.custos_manutencao(user_id,aquario_id,cronograma_id,descricao,categoria_custo,valor,data_custo) values(auth.uid(),c.aquario_id,c.id,c.titulo,'manutencao',coalesce(p_valor_real,c.custo_estimado),coalesce(p_data_execucao,current_date));end if;end$function$
;

CREATE OR REPLACE FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric)
 RETURNS numeric
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE
  saldo numeric;
BEGIN
  IF p_quantidade_usada IS NULL OR p_quantidade_usada <= 0 THEN
    RAISE EXCEPTION 'Quantidade inválida';
  END IF;
  UPDATE public.itens
  SET quantidade_atual = quantidade_atual - p_quantidade_usada
  WHERE id = p_item_id AND user_id = auth.uid()
    AND natureza_estoque = 'consumivel'
    AND quantidade_atual >= p_quantidade_usada
  RETURNING quantidade_atual INTO saldo;
  IF NOT FOUND THEN
    IF EXISTS (
      SELECT 1 FROM public.itens
      WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel'
    ) THEN
      RAISE EXCEPTION 'Saldo insuficiente para esta baixa';
    END IF;
    RAISE EXCEPTION 'Item não encontrado';
  END IF;
  RETURN saldo;
END
$function$
;

CREATE OR REPLACE FUNCTION public.excluir_aquario(p_aquario_id uuid, p_destino_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Autenticação obrigatória.'; END IF;
  PERFORM 1 FROM public.aquarios WHERE id = p_aquario_id AND user_id = v_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Aquário não encontrado ou sem permissão.'; END IF;
  IF p_destino_id IS NOT NULL THEN
    IF p_destino_id = p_aquario_id OR NOT EXISTS (
      SELECT 1 FROM public.aquarios WHERE id = p_destino_id AND user_id = v_user_id
    ) THEN RAISE EXCEPTION 'Aquário de destino inválido.'; END IF;
    UPDATE public.fauna SET aquario_id = p_destino_id WHERE aquario_id = p_aquario_id AND user_id = v_user_id;
    UPDATE public.itens SET aquario_id = p_destino_id WHERE aquario_id = p_aquario_id AND user_id = v_user_id;
  END IF;
  DELETE FROM public.aquarios WHERE id = p_aquario_id AND user_id = v_user_id;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.excluir_minha_conta()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin if auth.uid() is null then raise exception 'Autenticação obrigatória';end if;delete from auth.users where id=auth.uid();end$function$
;

CREATE OR REPLACE FUNCTION public.fauna_log_fn()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$declare e text;begin if tg_op='INSERT' then e='criacao';elsif old.aquario_id is distinct from new.aquario_id then e='transferencia_tanque';elsif old.status='ativo' and new.status<>'ativo' then e=case when new.status='morto' then 'baixa_morte' else 'baixa_saida' end;else e='ajuste_lote';end if;insert into public.fauna_movimentacoes_log(user_id,fauna_id,aquario_origem_id,aquario_destino_id,quantidade_movimentada,tipo_evento) values(new.user_id,new.id,case when tg_op='UPDATE' then old.aquario_id end,new.aquario_id,new.quantidade,e);return new;end$function$
;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin insert into public.profiles(id,nome,email,telefone) values(new.id,coalesce(new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name',''),coalesce(new.email,''),new.raw_user_meta_data->>'phone');insert into public.user_settings(user_id) values(new.id);return new;end$function$
;

CREATE OR REPLACE FUNCTION public.item_log_fn()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$begin if old.aquario_id is distinct from new.aquario_id then insert into public.itens_movimentacoes_log(user_id,item_id,aquario_origem_id,aquario_destino_id) values(new.user_id,new.id,old.aquario_id,new.aquario_id);end if;return new;end$function$
;

CREATE OR REPLACE FUNCTION public.owner_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin if auth.uid() is null then raise exception 'Autenticação obrigatória';end if;new.user_id=auth.uid();return new;end$function$
;

CREATE OR REPLACE FUNCTION public.owner_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin if new.user_id is distinct from old.user_id then raise exception 'Proprietário imutável';end if;return new;end$function$
;

CREATE OR REPLACE FUNCTION public.processar_ciclagem_aquarios()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_data_local date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_total integer;
BEGIN
  WITH concluidos AS (
    UPDATE public.aquarios SET status = 'ativo'
    WHERE status = 'em_ciclagem'
      AND data_montagem <= v_data_local - (CASE WHEN categoria_agua = 'doce' THEN 45 ELSE 60 END)
    RETURNING user_id, id, nome, data_montagem
  )
  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT user_id, 'ciclagem_concluida', 'Ciclagem concluída',
    format('O aquário %s, iniciado em %s, concluiu o período mínimo de ciclagem e agora está ativo.', nome, to_char(data_montagem, 'DD/MM/YYYY')),
    id, 'ciclagem:' || id::text || ':' || data_montagem::text,
    jsonb_build_object('aquario_id', id, 'nome', nome, 'data_montagem', data_montagem)
  FROM concluidos
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;
  GET DIAGNOSTICS v_total = ROW_COUNT;
  RETURN v_total;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.profile_protect()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin if auth.uid()=old.id and current_setting('role',true)='authenticated' and (new.role is distinct from old.role or new.status_conta is distinct from old.status_conta or new.email is distinct from old.email) then raise exception 'Operação não autorizada: alteração de privilégio bloqueada.';end if;return new;end$function$
;

CREATE OR REPLACE FUNCTION public.profile_sync()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin new.cadastro_completo:=length(trim(coalesce(new.nome,'')))>=2 and new.email~*'^[^@]+@[^@]+\.[^@]+$' and length(regexp_replace(coalesce(new.telefone,''),'\D','','g'))>=10;new.updated_at=now();return new;end$function$
;

CREATE OR REPLACE FUNCTION public.registrar_baixa_fauna(p_fauna_id uuid, p_quantidade_baixa integer, p_novo_status text, p_data_saida date, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare f public.fauna%rowtype; v numeric;
begin
 if p_novo_status not in('morto','doado','vendido') then raise exception 'Status inválido';end if;
 select * into f from public.fauna where id=p_fauna_id and user_id=auth.uid() and status='ativo' for update;
 if not found or p_quantidade_baixa<1 or p_quantidade_baixa>f.quantidade then raise exception 'Lote inválido';end if;
 if p_quantidade_baixa=f.quantidade then update public.fauna set status=p_novo_status,data_saida=coalesce(p_data_saida,current_date),motivo_saida=p_motivo where id=f.id;
 else v:=round(f.custo_total*p_quantidade_baixa/f.quantidade,2);update public.fauna set quantidade=quantidade-p_quantidade_baixa,custo_total=custo_total-v where id=f.id;
 insert into public.fauna(user_id,aquario_id,nome_popular,especie_cientifica,categoria_fauna,quantidade,custo_unitario,custo_total,tipo_entrada,data_entrada,status,data_saida,motivo_saida,foto_url,storage_path,observacoes) values(auth.uid(),f.aquario_id,f.nome_popular,f.especie_cientifica,f.categoria_fauna,p_quantidade_baixa,f.custo_unitario,v,f.tipo_entrada,f.data_entrada,p_novo_status,coalesce(p_data_saida,current_date),p_motivo,f.foto_url,f.storage_path,f.observacoes);end if;
end$function$
;

CREATE OR REPLACE FUNCTION public.registrar_reposicao_item(p_item_id uuid, p_quantidade_comprada numeric, p_valor_pago numeric, p_data_compra date, p_vendedor text, p_observacoes text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$begin if p_quantidade_comprada<=0 or p_valor_pago<0 then raise exception 'Valores inválidos';end if;update public.itens set quantidade_atual=quantidade_atual+p_quantidade_comprada,custo_aquisicao=p_valor_pago,local_compra_vendedor=coalesce(nullif(p_vendedor,''),local_compra_vendedor) where id=p_item_id and user_id=auth.uid() and natureza_estoque='consumivel';if not found then raise exception 'Item não encontrado';end if;insert into public.itens_historico_compras(user_id,item_id,data_compra,quantidade_comprada,valor_pago,local_compra_vendedor,observacoes) values(auth.uid(),p_item_id,coalesce(p_data_compra,current_date),p_quantidade_comprada,p_valor_pago,p_vendedor,p_observacoes);end$function$
;

CREATE OR REPLACE FUNCTION public.related_owner()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE
  v_owner uuid;
BEGIN
  IF TG_TABLE_NAME = 'itens_historico_compras' THEN
    SELECT user_id INTO v_owner FROM public.itens WHERE id = NEW.item_id;
    IF v_owner IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Item sem permissão';
    END IF;
  ELSE
    IF NEW.aquario_id IS NOT NULL THEN
      SELECT user_id INTO v_owner FROM public.aquarios WHERE id = NEW.aquario_id;
      IF v_owner IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION 'Aquário sem permissão';
      END IF;
    END IF;
  END IF;

  IF TG_TABLE_NAME = 'custos_manutencao' THEN
    IF NEW.cronograma_id IS NOT NULL THEN
      SELECT user_id INTO v_owner FROM public.cronogramas_manutencao WHERE id = NEW.cronograma_id;
      IF v_owner IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION 'Cronograma sem permissão';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.transferir_fauna_tanque(p_fauna_id uuid, p_aquario_destino_id uuid, p_quantidade_transferir integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare f public.fauna%rowtype; v numeric;
begin select * into f from public.fauna where id=p_fauna_id and user_id=auth.uid() and status='ativo' for update;
if not found or p_quantidade_transferir<1 or p_quantidade_transferir>f.quantidade or not exists(select 1 from public.aquarios where id=p_aquario_destino_id and user_id=auth.uid()) then raise exception 'Transferência inválida';end if;
if p_quantidade_transferir=f.quantidade then update public.fauna set aquario_id=p_aquario_destino_id where id=f.id;
else v:=round(f.custo_total*p_quantidade_transferir/f.quantidade,2);update public.fauna set quantidade=quantidade-p_quantidade_transferir,custo_total=custo_total-v where id=f.id;
insert into public.fauna(user_id,aquario_id,nome_popular,especie_cientifica,categoria_fauna,quantidade,custo_unitario,custo_total,tipo_entrada,data_entrada,status,foto_url,storage_path,observacoes) values(auth.uid(),p_aquario_destino_id,f.nome_popular,f.especie_cientifica,f.categoria_fauna,p_quantidade_transferir,f.custo_unitario,v,f.tipo_entrada,f.data_entrada,'ativo',f.foto_url,f.storage_path,f.observacoes);end if;end$function$
;

CREATE TRIGGER on_auth_user_created_aquario AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION handle_new_user();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.aquario_galeria FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.aquario_galeria FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.aquario_galeria FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER aquarios_apply_cycle_rule BEFORE INSERT OR UPDATE OF data_montagem, categoria_agua, status ON public.aquarios FOR EACH ROW EXECUTE FUNCTION private.apply_aquario_cycle_rule();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.aquarios FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.aquarios FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.cronogramas_manutencao FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.cronogramas_manutencao FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.cronogramas_manutencao FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.custos_manutencao FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.custos_manutencao FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.custos_manutencao FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.faixas_ideais_parametros FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.faixas_ideais_parametros FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.faixas_ideais_parametros FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER fauna_log AFTER INSERT OR UPDATE ON public.fauna FOR EACH ROW EXECUTE FUNCTION fauna_log_fn();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.fauna FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.fauna FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.fauna FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.fauna_movimentacoes_log FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.fauna_movimentacoes_log FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER item_log AFTER UPDATE ON public.itens FOR EACH ROW EXECUTE FUNCTION item_log_fn();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.itens FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.itens FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.itens FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.itens_historico_compras FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.itens_historico_compras FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.itens_historico_compras FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.itens_movimentacoes_log FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.itens_movimentacoes_log FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER owner_ins BEFORE INSERT ON public.parametros_agua FOR EACH ROW EXECUTE FUNCTION owner_insert();

CREATE TRIGGER owner_upd BEFORE UPDATE ON public.parametros_agua FOR EACH ROW EXECUTE FUNCTION owner_update();

CREATE TRIGGER related_owner BEFORE INSERT OR UPDATE ON public.parametros_agua FOR EACH ROW EXECUTE FUNCTION related_owner();

CREATE TRIGGER profile_protect BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION profile_protect();

CREATE TRIGGER profile_sync BEFORE INSERT OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION profile_sync();

ALTER TABLE public.aquario_galeria ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.aquarios ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.cronogramas_manutencao ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.custos_manutencao ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.faixas_ideais_parametros ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.fauna ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.fauna_movimentacoes_log ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.itens ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.itens_historico_compras ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.itens_movimentacoes_log ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.notificacoes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.parametros_agua ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY own_delete ON public.aquario_galeria AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.aquario_galeria AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.aquario_galeria AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.aquario_galeria AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.aquarios AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.aquarios AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.aquarios AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_delete ON public.cronogramas_manutencao AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.cronogramas_manutencao AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.cronogramas_manutencao AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.cronogramas_manutencao AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_delete ON public.custos_manutencao AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.custos_manutencao AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.custos_manutencao AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.custos_manutencao AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_delete ON public.faixas_ideais_parametros AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.faixas_ideais_parametros AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.faixas_ideais_parametros AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.faixas_ideais_parametros AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_delete ON public.fauna AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.fauna AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.fauna AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.fauna AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY fauna_log_select ON public.fauna_movimentacoes_log AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_delete ON public.itens AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.itens AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.itens AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.itens AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_delete ON public.itens_historico_compras AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.itens_historico_compras AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.itens_historico_compras AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.itens_historico_compras AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY item_log_select ON public.itens_movimentacoes_log AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY notificacoes_delete_own ON public.notificacoes AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok()));

CREATE POLICY notificacoes_select_own ON public.notificacoes AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok()));

CREATE POLICY notificacoes_update_own ON public.notificacoes AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok()));

CREATE POLICY own_delete ON public.parametros_agua AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_insert ON public.parametros_agua AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY own_select ON public.parametros_agua AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY own_update ON public.parametros_agua AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY profile_insert ON public.profiles AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((id = ( SELECT auth.uid() AS uid)) AND (role = 'user'::app_role) AND (status_conta = 'ativo'::text)));

CREATE POLICY profile_select ON public.profiles AS PERMISSIVE FOR SELECT TO authenticated USING ((id = ( SELECT auth.uid() AS uid)));

CREATE POLICY profile_update ON public.profiles AS PERMISSIVE FOR UPDATE TO authenticated USING ((id = ( SELECT auth.uid() AS uid))) WITH CHECK (((id = ( SELECT auth.uid() AS uid)) AND (role = 'user'::app_role) AND (status_conta = 'ativo'::text)));

CREATE POLICY push_subscriptions_delete_own ON public.push_subscriptions AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok()));

CREATE POLICY push_subscriptions_insert_own ON public.push_subscriptions AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok()));

CREATE POLICY push_subscriptions_select_own ON public.push_subscriptions AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok()));

CREATE POLICY push_subscriptions_update_own ON public.push_subscriptions AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok())) WITH CHECK (((user_id = ( SELECT ( SELECT auth.uid() AS uid) AS uid)) AND private.profile_ok()));

CREATE POLICY settings_all ON public.user_settings AS PERMISSIVE FOR ALL TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid))) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND private.profile_ok()));

CREATE POLICY aq_media_del ON storage.objects AS PERMISSIVE FOR DELETE TO authenticated USING (((bucket_id = 'aquamanager-media'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND private.profile_ok()));

CREATE POLICY aq_media_ins ON storage.objects AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((bucket_id = 'aquamanager-media'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND private.profile_ok()));

CREATE POLICY aq_media_sel ON storage.objects AS PERMISSIVE FOR SELECT TO authenticated USING (((bucket_id = 'aquamanager-media'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND private.profile_ok()));

CREATE POLICY aq_media_upd ON storage.objects AS PERMISSIVE FOR UPDATE TO authenticated USING (((bucket_id = 'aquamanager-media'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND private.profile_ok())) WITH CHECK (((bucket_id = 'aquamanager-media'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND private.profile_ok()));

GRANT DELETE ON TABLE public.aquario_galeria TO anon;

GRANT INSERT ON TABLE public.aquario_galeria TO anon;

GRANT MAINTAIN ON TABLE public.aquario_galeria TO anon;

GRANT REFERENCES ON TABLE public.aquario_galeria TO anon;

GRANT SELECT ON TABLE public.aquario_galeria TO anon;

GRANT TRIGGER ON TABLE public.aquario_galeria TO anon;

GRANT TRUNCATE ON TABLE public.aquario_galeria TO anon;

GRANT UPDATE ON TABLE public.aquario_galeria TO anon;

GRANT DELETE ON TABLE public.aquario_galeria TO authenticated;

GRANT INSERT ON TABLE public.aquario_galeria TO authenticated;

GRANT MAINTAIN ON TABLE public.aquario_galeria TO authenticated;

GRANT REFERENCES ON TABLE public.aquario_galeria TO authenticated;

GRANT SELECT ON TABLE public.aquario_galeria TO authenticated;

GRANT TRIGGER ON TABLE public.aquario_galeria TO authenticated;

GRANT TRUNCATE ON TABLE public.aquario_galeria TO authenticated;

GRANT UPDATE ON TABLE public.aquario_galeria TO authenticated;

GRANT DELETE ON TABLE public.aquario_galeria TO service_role;

GRANT INSERT ON TABLE public.aquario_galeria TO service_role;

GRANT MAINTAIN ON TABLE public.aquario_galeria TO service_role;

GRANT REFERENCES ON TABLE public.aquario_galeria TO service_role;

GRANT SELECT ON TABLE public.aquario_galeria TO service_role;

GRANT TRIGGER ON TABLE public.aquario_galeria TO service_role;

GRANT TRUNCATE ON TABLE public.aquario_galeria TO service_role;

GRANT UPDATE ON TABLE public.aquario_galeria TO service_role;

GRANT DELETE ON TABLE public.aquarios TO anon;

GRANT INSERT ON TABLE public.aquarios TO anon;

GRANT MAINTAIN ON TABLE public.aquarios TO anon;

GRANT REFERENCES ON TABLE public.aquarios TO anon;

GRANT SELECT ON TABLE public.aquarios TO anon;

GRANT TRIGGER ON TABLE public.aquarios TO anon;

GRANT TRUNCATE ON TABLE public.aquarios TO anon;

GRANT UPDATE ON TABLE public.aquarios TO anon;

GRANT DELETE ON TABLE public.aquarios TO authenticated;

GRANT INSERT ON TABLE public.aquarios TO authenticated;

GRANT MAINTAIN ON TABLE public.aquarios TO authenticated;

GRANT REFERENCES ON TABLE public.aquarios TO authenticated;

GRANT SELECT ON TABLE public.aquarios TO authenticated;

GRANT TRIGGER ON TABLE public.aquarios TO authenticated;

GRANT TRUNCATE ON TABLE public.aquarios TO authenticated;

GRANT UPDATE ON TABLE public.aquarios TO authenticated;

GRANT DELETE ON TABLE public.aquarios TO service_role;

GRANT INSERT ON TABLE public.aquarios TO service_role;

GRANT MAINTAIN ON TABLE public.aquarios TO service_role;

GRANT REFERENCES ON TABLE public.aquarios TO service_role;

GRANT SELECT ON TABLE public.aquarios TO service_role;

GRANT TRIGGER ON TABLE public.aquarios TO service_role;

GRANT TRUNCATE ON TABLE public.aquarios TO service_role;

GRANT UPDATE ON TABLE public.aquarios TO service_role;

GRANT DELETE ON TABLE public.cronogramas_manutencao TO anon;

GRANT INSERT ON TABLE public.cronogramas_manutencao TO anon;

GRANT MAINTAIN ON TABLE public.cronogramas_manutencao TO anon;

GRANT REFERENCES ON TABLE public.cronogramas_manutencao TO anon;

GRANT SELECT ON TABLE public.cronogramas_manutencao TO anon;

GRANT TRIGGER ON TABLE public.cronogramas_manutencao TO anon;

GRANT TRUNCATE ON TABLE public.cronogramas_manutencao TO anon;

GRANT UPDATE ON TABLE public.cronogramas_manutencao TO anon;

GRANT DELETE ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT INSERT ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT MAINTAIN ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT REFERENCES ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT SELECT ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT TRIGGER ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT TRUNCATE ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT UPDATE ON TABLE public.cronogramas_manutencao TO authenticated;

GRANT DELETE ON TABLE public.cronogramas_manutencao TO service_role;

GRANT INSERT ON TABLE public.cronogramas_manutencao TO service_role;

GRANT MAINTAIN ON TABLE public.cronogramas_manutencao TO service_role;

GRANT REFERENCES ON TABLE public.cronogramas_manutencao TO service_role;

GRANT SELECT ON TABLE public.cronogramas_manutencao TO service_role;

GRANT TRIGGER ON TABLE public.cronogramas_manutencao TO service_role;

GRANT TRUNCATE ON TABLE public.cronogramas_manutencao TO service_role;

GRANT UPDATE ON TABLE public.cronogramas_manutencao TO service_role;

GRANT DELETE ON TABLE public.custos_manutencao TO anon;

GRANT INSERT ON TABLE public.custos_manutencao TO anon;

GRANT MAINTAIN ON TABLE public.custos_manutencao TO anon;

GRANT REFERENCES ON TABLE public.custos_manutencao TO anon;

GRANT SELECT ON TABLE public.custos_manutencao TO anon;

GRANT TRIGGER ON TABLE public.custos_manutencao TO anon;

GRANT TRUNCATE ON TABLE public.custos_manutencao TO anon;

GRANT UPDATE ON TABLE public.custos_manutencao TO anon;

GRANT DELETE ON TABLE public.custos_manutencao TO authenticated;

GRANT INSERT ON TABLE public.custos_manutencao TO authenticated;

GRANT MAINTAIN ON TABLE public.custos_manutencao TO authenticated;

GRANT REFERENCES ON TABLE public.custos_manutencao TO authenticated;

GRANT SELECT ON TABLE public.custos_manutencao TO authenticated;

GRANT TRIGGER ON TABLE public.custos_manutencao TO authenticated;

GRANT TRUNCATE ON TABLE public.custos_manutencao TO authenticated;

GRANT UPDATE ON TABLE public.custos_manutencao TO authenticated;

GRANT DELETE ON TABLE public.custos_manutencao TO service_role;

GRANT INSERT ON TABLE public.custos_manutencao TO service_role;

GRANT MAINTAIN ON TABLE public.custos_manutencao TO service_role;

GRANT REFERENCES ON TABLE public.custos_manutencao TO service_role;

GRANT SELECT ON TABLE public.custos_manutencao TO service_role;

GRANT TRIGGER ON TABLE public.custos_manutencao TO service_role;

GRANT TRUNCATE ON TABLE public.custos_manutencao TO service_role;

GRANT UPDATE ON TABLE public.custos_manutencao TO service_role;

GRANT DELETE ON TABLE public.faixas_ideais_parametros TO anon;

GRANT INSERT ON TABLE public.faixas_ideais_parametros TO anon;

GRANT MAINTAIN ON TABLE public.faixas_ideais_parametros TO anon;

GRANT REFERENCES ON TABLE public.faixas_ideais_parametros TO anon;

GRANT SELECT ON TABLE public.faixas_ideais_parametros TO anon;

GRANT TRIGGER ON TABLE public.faixas_ideais_parametros TO anon;

GRANT TRUNCATE ON TABLE public.faixas_ideais_parametros TO anon;

GRANT UPDATE ON TABLE public.faixas_ideais_parametros TO anon;

GRANT DELETE ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT INSERT ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT MAINTAIN ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT REFERENCES ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT SELECT ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT TRIGGER ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT TRUNCATE ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT UPDATE ON TABLE public.faixas_ideais_parametros TO authenticated;

GRANT DELETE ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT INSERT ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT MAINTAIN ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT REFERENCES ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT SELECT ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT TRIGGER ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT TRUNCATE ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT UPDATE ON TABLE public.faixas_ideais_parametros TO service_role;

GRANT DELETE ON TABLE public.fauna TO anon;

GRANT INSERT ON TABLE public.fauna TO anon;

GRANT MAINTAIN ON TABLE public.fauna TO anon;

GRANT REFERENCES ON TABLE public.fauna TO anon;

GRANT SELECT ON TABLE public.fauna TO anon;

GRANT TRIGGER ON TABLE public.fauna TO anon;

GRANT TRUNCATE ON TABLE public.fauna TO anon;

GRANT UPDATE ON TABLE public.fauna TO anon;

GRANT DELETE ON TABLE public.fauna TO authenticated;

GRANT INSERT ON TABLE public.fauna TO authenticated;

GRANT MAINTAIN ON TABLE public.fauna TO authenticated;

GRANT REFERENCES ON TABLE public.fauna TO authenticated;

GRANT SELECT ON TABLE public.fauna TO authenticated;

GRANT TRIGGER ON TABLE public.fauna TO authenticated;

GRANT TRUNCATE ON TABLE public.fauna TO authenticated;

GRANT UPDATE ON TABLE public.fauna TO authenticated;

GRANT DELETE ON TABLE public.fauna TO service_role;

GRANT INSERT ON TABLE public.fauna TO service_role;

GRANT MAINTAIN ON TABLE public.fauna TO service_role;

GRANT REFERENCES ON TABLE public.fauna TO service_role;

GRANT SELECT ON TABLE public.fauna TO service_role;

GRANT TRIGGER ON TABLE public.fauna TO service_role;

GRANT TRUNCATE ON TABLE public.fauna TO service_role;

GRANT UPDATE ON TABLE public.fauna TO service_role;

GRANT DELETE ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT INSERT ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT MAINTAIN ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT REFERENCES ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT SELECT ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT TRIGGER ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT TRUNCATE ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT UPDATE ON TABLE public.fauna_movimentacoes_log TO anon;

GRANT DELETE ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT INSERT ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT MAINTAIN ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT REFERENCES ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT SELECT ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT TRIGGER ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT TRUNCATE ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT UPDATE ON TABLE public.fauna_movimentacoes_log TO authenticated;

GRANT DELETE ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT INSERT ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT MAINTAIN ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT REFERENCES ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT SELECT ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT TRIGGER ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT TRUNCATE ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT UPDATE ON TABLE public.fauna_movimentacoes_log TO service_role;

GRANT DELETE ON TABLE public.itens TO anon;

GRANT INSERT ON TABLE public.itens TO anon;

GRANT MAINTAIN ON TABLE public.itens TO anon;

GRANT REFERENCES ON TABLE public.itens TO anon;

GRANT SELECT ON TABLE public.itens TO anon;

GRANT TRIGGER ON TABLE public.itens TO anon;

GRANT TRUNCATE ON TABLE public.itens TO anon;

GRANT UPDATE ON TABLE public.itens TO anon;

GRANT DELETE ON TABLE public.itens TO authenticated;

GRANT INSERT ON TABLE public.itens TO authenticated;

GRANT MAINTAIN ON TABLE public.itens TO authenticated;

GRANT REFERENCES ON TABLE public.itens TO authenticated;

GRANT SELECT ON TABLE public.itens TO authenticated;

GRANT TRIGGER ON TABLE public.itens TO authenticated;

GRANT TRUNCATE ON TABLE public.itens TO authenticated;

GRANT UPDATE ON TABLE public.itens TO authenticated;

GRANT DELETE ON TABLE public.itens TO service_role;

GRANT INSERT ON TABLE public.itens TO service_role;

GRANT MAINTAIN ON TABLE public.itens TO service_role;

GRANT REFERENCES ON TABLE public.itens TO service_role;

GRANT SELECT ON TABLE public.itens TO service_role;

GRANT TRIGGER ON TABLE public.itens TO service_role;

GRANT TRUNCATE ON TABLE public.itens TO service_role;

GRANT UPDATE ON TABLE public.itens TO service_role;

GRANT DELETE ON TABLE public.itens_historico_compras TO anon;

GRANT INSERT ON TABLE public.itens_historico_compras TO anon;

GRANT MAINTAIN ON TABLE public.itens_historico_compras TO anon;

GRANT REFERENCES ON TABLE public.itens_historico_compras TO anon;

GRANT SELECT ON TABLE public.itens_historico_compras TO anon;

GRANT TRIGGER ON TABLE public.itens_historico_compras TO anon;

GRANT TRUNCATE ON TABLE public.itens_historico_compras TO anon;

GRANT UPDATE ON TABLE public.itens_historico_compras TO anon;

GRANT DELETE ON TABLE public.itens_historico_compras TO authenticated;

GRANT INSERT ON TABLE public.itens_historico_compras TO authenticated;

GRANT MAINTAIN ON TABLE public.itens_historico_compras TO authenticated;

GRANT REFERENCES ON TABLE public.itens_historico_compras TO authenticated;

GRANT SELECT ON TABLE public.itens_historico_compras TO authenticated;

GRANT TRIGGER ON TABLE public.itens_historico_compras TO authenticated;

GRANT TRUNCATE ON TABLE public.itens_historico_compras TO authenticated;

GRANT UPDATE ON TABLE public.itens_historico_compras TO authenticated;

GRANT DELETE ON TABLE public.itens_historico_compras TO service_role;

GRANT INSERT ON TABLE public.itens_historico_compras TO service_role;

GRANT MAINTAIN ON TABLE public.itens_historico_compras TO service_role;

GRANT REFERENCES ON TABLE public.itens_historico_compras TO service_role;

GRANT SELECT ON TABLE public.itens_historico_compras TO service_role;

GRANT TRIGGER ON TABLE public.itens_historico_compras TO service_role;

GRANT TRUNCATE ON TABLE public.itens_historico_compras TO service_role;

GRANT UPDATE ON TABLE public.itens_historico_compras TO service_role;

GRANT DELETE ON TABLE public.itens_movimentacoes_log TO anon;

GRANT INSERT ON TABLE public.itens_movimentacoes_log TO anon;

GRANT MAINTAIN ON TABLE public.itens_movimentacoes_log TO anon;

GRANT REFERENCES ON TABLE public.itens_movimentacoes_log TO anon;

GRANT SELECT ON TABLE public.itens_movimentacoes_log TO anon;

GRANT TRIGGER ON TABLE public.itens_movimentacoes_log TO anon;

GRANT TRUNCATE ON TABLE public.itens_movimentacoes_log TO anon;

GRANT UPDATE ON TABLE public.itens_movimentacoes_log TO anon;

GRANT DELETE ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT INSERT ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT MAINTAIN ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT REFERENCES ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT SELECT ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT TRIGGER ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT TRUNCATE ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT UPDATE ON TABLE public.itens_movimentacoes_log TO authenticated;

GRANT DELETE ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT INSERT ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT MAINTAIN ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT REFERENCES ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT SELECT ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT TRIGGER ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT TRUNCATE ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT UPDATE ON TABLE public.itens_movimentacoes_log TO service_role;

GRANT DELETE ON TABLE public.notificacoes TO anon;

GRANT INSERT ON TABLE public.notificacoes TO anon;

GRANT MAINTAIN ON TABLE public.notificacoes TO anon;

GRANT REFERENCES ON TABLE public.notificacoes TO anon;

GRANT SELECT ON TABLE public.notificacoes TO anon;

GRANT TRIGGER ON TABLE public.notificacoes TO anon;

GRANT TRUNCATE ON TABLE public.notificacoes TO anon;

GRANT UPDATE ON TABLE public.notificacoes TO anon;

GRANT DELETE ON TABLE public.notificacoes TO authenticated;

GRANT INSERT ON TABLE public.notificacoes TO authenticated;

GRANT MAINTAIN ON TABLE public.notificacoes TO authenticated;

GRANT REFERENCES ON TABLE public.notificacoes TO authenticated;

GRANT SELECT ON TABLE public.notificacoes TO authenticated;

GRANT TRIGGER ON TABLE public.notificacoes TO authenticated;

GRANT TRUNCATE ON TABLE public.notificacoes TO authenticated;

GRANT UPDATE ON TABLE public.notificacoes TO authenticated;

GRANT DELETE ON TABLE public.notificacoes TO service_role;

GRANT INSERT ON TABLE public.notificacoes TO service_role;

GRANT MAINTAIN ON TABLE public.notificacoes TO service_role;

GRANT REFERENCES ON TABLE public.notificacoes TO service_role;

GRANT SELECT ON TABLE public.notificacoes TO service_role;

GRANT TRIGGER ON TABLE public.notificacoes TO service_role;

GRANT TRUNCATE ON TABLE public.notificacoes TO service_role;

GRANT UPDATE ON TABLE public.notificacoes TO service_role;

GRANT DELETE ON TABLE public.parametros_agua TO anon;

GRANT INSERT ON TABLE public.parametros_agua TO anon;

GRANT MAINTAIN ON TABLE public.parametros_agua TO anon;

GRANT REFERENCES ON TABLE public.parametros_agua TO anon;

GRANT SELECT ON TABLE public.parametros_agua TO anon;

GRANT TRIGGER ON TABLE public.parametros_agua TO anon;

GRANT TRUNCATE ON TABLE public.parametros_agua TO anon;

GRANT UPDATE ON TABLE public.parametros_agua TO anon;

GRANT DELETE ON TABLE public.parametros_agua TO authenticated;

GRANT INSERT ON TABLE public.parametros_agua TO authenticated;

GRANT MAINTAIN ON TABLE public.parametros_agua TO authenticated;

GRANT REFERENCES ON TABLE public.parametros_agua TO authenticated;

GRANT SELECT ON TABLE public.parametros_agua TO authenticated;

GRANT TRIGGER ON TABLE public.parametros_agua TO authenticated;

GRANT TRUNCATE ON TABLE public.parametros_agua TO authenticated;

GRANT UPDATE ON TABLE public.parametros_agua TO authenticated;

GRANT DELETE ON TABLE public.parametros_agua TO service_role;

GRANT INSERT ON TABLE public.parametros_agua TO service_role;

GRANT MAINTAIN ON TABLE public.parametros_agua TO service_role;

GRANT REFERENCES ON TABLE public.parametros_agua TO service_role;

GRANT SELECT ON TABLE public.parametros_agua TO service_role;

GRANT TRIGGER ON TABLE public.parametros_agua TO service_role;

GRANT TRUNCATE ON TABLE public.parametros_agua TO service_role;

GRANT UPDATE ON TABLE public.parametros_agua TO service_role;

GRANT DELETE ON TABLE public.profiles TO anon;

GRANT INSERT ON TABLE public.profiles TO anon;

GRANT MAINTAIN ON TABLE public.profiles TO anon;

GRANT REFERENCES ON TABLE public.profiles TO anon;

GRANT SELECT ON TABLE public.profiles TO anon;

GRANT TRIGGER ON TABLE public.profiles TO anon;

GRANT TRUNCATE ON TABLE public.profiles TO anon;

GRANT UPDATE ON TABLE public.profiles TO anon;

GRANT DELETE ON TABLE public.profiles TO authenticated;

GRANT INSERT ON TABLE public.profiles TO authenticated;

GRANT MAINTAIN ON TABLE public.profiles TO authenticated;

GRANT REFERENCES ON TABLE public.profiles TO authenticated;

GRANT SELECT ON TABLE public.profiles TO authenticated;

GRANT TRIGGER ON TABLE public.profiles TO authenticated;

GRANT TRUNCATE ON TABLE public.profiles TO authenticated;

GRANT UPDATE ON TABLE public.profiles TO authenticated;

GRANT DELETE ON TABLE public.profiles TO service_role;

GRANT INSERT ON TABLE public.profiles TO service_role;

GRANT MAINTAIN ON TABLE public.profiles TO service_role;

GRANT REFERENCES ON TABLE public.profiles TO service_role;

GRANT SELECT ON TABLE public.profiles TO service_role;

GRANT TRIGGER ON TABLE public.profiles TO service_role;

GRANT TRUNCATE ON TABLE public.profiles TO service_role;

GRANT UPDATE ON TABLE public.profiles TO service_role;

GRANT DELETE ON TABLE public.push_subscriptions TO anon;

GRANT INSERT ON TABLE public.push_subscriptions TO anon;

GRANT MAINTAIN ON TABLE public.push_subscriptions TO anon;

GRANT REFERENCES ON TABLE public.push_subscriptions TO anon;

GRANT SELECT ON TABLE public.push_subscriptions TO anon;

GRANT TRIGGER ON TABLE public.push_subscriptions TO anon;

GRANT TRUNCATE ON TABLE public.push_subscriptions TO anon;

GRANT UPDATE ON TABLE public.push_subscriptions TO anon;

GRANT DELETE ON TABLE public.push_subscriptions TO authenticated;

GRANT INSERT ON TABLE public.push_subscriptions TO authenticated;

GRANT MAINTAIN ON TABLE public.push_subscriptions TO authenticated;

GRANT REFERENCES ON TABLE public.push_subscriptions TO authenticated;

GRANT SELECT ON TABLE public.push_subscriptions TO authenticated;

GRANT TRIGGER ON TABLE public.push_subscriptions TO authenticated;

GRANT TRUNCATE ON TABLE public.push_subscriptions TO authenticated;

GRANT UPDATE ON TABLE public.push_subscriptions TO authenticated;

GRANT DELETE ON TABLE public.push_subscriptions TO service_role;

GRANT INSERT ON TABLE public.push_subscriptions TO service_role;

GRANT MAINTAIN ON TABLE public.push_subscriptions TO service_role;

GRANT REFERENCES ON TABLE public.push_subscriptions TO service_role;

GRANT SELECT ON TABLE public.push_subscriptions TO service_role;

GRANT TRIGGER ON TABLE public.push_subscriptions TO service_role;

GRANT TRUNCATE ON TABLE public.push_subscriptions TO service_role;

GRANT UPDATE ON TABLE public.push_subscriptions TO service_role;

GRANT DELETE ON TABLE public.user_settings TO anon;

GRANT INSERT ON TABLE public.user_settings TO anon;

GRANT MAINTAIN ON TABLE public.user_settings TO anon;

GRANT REFERENCES ON TABLE public.user_settings TO anon;

GRANT SELECT ON TABLE public.user_settings TO anon;

GRANT TRIGGER ON TABLE public.user_settings TO anon;

GRANT TRUNCATE ON TABLE public.user_settings TO anon;

GRANT UPDATE ON TABLE public.user_settings TO anon;

GRANT DELETE ON TABLE public.user_settings TO authenticated;

GRANT INSERT ON TABLE public.user_settings TO authenticated;

GRANT MAINTAIN ON TABLE public.user_settings TO authenticated;

GRANT REFERENCES ON TABLE public.user_settings TO authenticated;

GRANT SELECT ON TABLE public.user_settings TO authenticated;

GRANT TRIGGER ON TABLE public.user_settings TO authenticated;

GRANT TRUNCATE ON TABLE public.user_settings TO authenticated;

GRANT UPDATE ON TABLE public.user_settings TO authenticated;

GRANT DELETE ON TABLE public.user_settings TO service_role;

GRANT INSERT ON TABLE public.user_settings TO service_role;

GRANT MAINTAIN ON TABLE public.user_settings TO service_role;

GRANT REFERENCES ON TABLE public.user_settings TO service_role;

GRANT SELECT ON TABLE public.user_settings TO service_role;

GRANT TRIGGER ON TABLE public.user_settings TO service_role;

GRANT TRUNCATE ON TABLE public.user_settings TO service_role;

GRANT UPDATE ON TABLE public.user_settings TO service_role;

REVOKE ALL ON FUNCTION private.apply_aquario_cycle_rule() FROM PUBLIC, anon, authenticated, service_role;


REVOKE ALL ON FUNCTION private.profile_ok() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.concluir_cronograma_manutencao(p_cronograma_id uuid, p_data_execucao date, p_valor_real numeric) FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric) FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.excluir_aquario(p_aquario_id uuid, p_destino_id uuid) FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.excluir_minha_conta() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.fauna_log_fn() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.item_log_fn() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.owner_insert() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.owner_update() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.processar_ciclagem_aquarios() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.profile_protect() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.profile_sync() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.registrar_baixa_fauna(p_fauna_id uuid, p_quantidade_baixa integer, p_novo_status text, p_data_saida date, p_motivo text) FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.registrar_reposicao_item(p_item_id uuid, p_quantidade_comprada numeric, p_valor_pago numeric, p_data_compra date, p_vendedor text, p_observacoes text) FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.related_owner() FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.transferir_fauna_tanque(p_fauna_id uuid, p_aquario_destino_id uuid, p_quantidade_transferir integer) FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION private.apply_aquario_cycle_rule() TO PUBLIC;

GRANT EXECUTE ON FUNCTION private.profile_ok() TO authenticated;

GRANT EXECUTE ON FUNCTION public.concluir_cronograma_manutencao(p_cronograma_id uuid, p_data_execucao date, p_valor_real numeric) TO authenticated;

GRANT EXECUTE ON FUNCTION public.concluir_cronograma_manutencao(p_cronograma_id uuid, p_data_execucao date, p_valor_real numeric) TO service_role;

GRANT EXECUTE ON FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric) TO authenticated;

GRANT EXECUTE ON FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric) TO service_role;

GRANT EXECUTE ON FUNCTION public.excluir_aquario(p_aquario_id uuid, p_destino_id uuid) TO authenticated;

GRANT EXECUTE ON FUNCTION public.excluir_aquario(p_aquario_id uuid, p_destino_id uuid) TO service_role;

GRANT EXECUTE ON FUNCTION public.excluir_minha_conta() TO authenticated;

GRANT EXECUTE ON FUNCTION public.excluir_minha_conta() TO service_role;

GRANT EXECUTE ON FUNCTION public.fauna_log_fn() TO service_role;

GRANT EXECUTE ON FUNCTION public.handle_new_user() TO service_role;

GRANT EXECUTE ON FUNCTION public.item_log_fn() TO service_role;

GRANT EXECUTE ON FUNCTION public.owner_insert() TO PUBLIC;

GRANT EXECUTE ON FUNCTION public.owner_insert() TO anon;

GRANT EXECUTE ON FUNCTION public.owner_insert() TO authenticated;

GRANT EXECUTE ON FUNCTION public.owner_insert() TO service_role;

GRANT EXECUTE ON FUNCTION public.owner_update() TO PUBLIC;

GRANT EXECUTE ON FUNCTION public.owner_update() TO anon;

GRANT EXECUTE ON FUNCTION public.owner_update() TO authenticated;

GRANT EXECUTE ON FUNCTION public.owner_update() TO service_role;

GRANT EXECUTE ON FUNCTION public.processar_ciclagem_aquarios() TO service_role;

GRANT EXECUTE ON FUNCTION public.profile_protect() TO PUBLIC;

GRANT EXECUTE ON FUNCTION public.profile_protect() TO anon;

GRANT EXECUTE ON FUNCTION public.profile_protect() TO authenticated;

GRANT EXECUTE ON FUNCTION public.profile_protect() TO service_role;

GRANT EXECUTE ON FUNCTION public.profile_sync() TO PUBLIC;

GRANT EXECUTE ON FUNCTION public.profile_sync() TO anon;

GRANT EXECUTE ON FUNCTION public.profile_sync() TO authenticated;

GRANT EXECUTE ON FUNCTION public.profile_sync() TO service_role;

GRANT EXECUTE ON FUNCTION public.registrar_baixa_fauna(p_fauna_id uuid, p_quantidade_baixa integer, p_novo_status text, p_data_saida date, p_motivo text) TO authenticated;

GRANT EXECUTE ON FUNCTION public.registrar_baixa_fauna(p_fauna_id uuid, p_quantidade_baixa integer, p_novo_status text, p_data_saida date, p_motivo text) TO service_role;

GRANT EXECUTE ON FUNCTION public.registrar_reposicao_item(p_item_id uuid, p_quantidade_comprada numeric, p_valor_pago numeric, p_data_compra date, p_vendedor text, p_observacoes text) TO authenticated;

GRANT EXECUTE ON FUNCTION public.registrar_reposicao_item(p_item_id uuid, p_quantidade_comprada numeric, p_valor_pago numeric, p_data_compra date, p_vendedor text, p_observacoes text) TO service_role;

GRANT EXECUTE ON FUNCTION public.related_owner() TO PUBLIC;

GRANT EXECUTE ON FUNCTION public.related_owner() TO anon;

GRANT EXECUTE ON FUNCTION public.related_owner() TO authenticated;

GRANT EXECUTE ON FUNCTION public.related_owner() TO service_role;

GRANT EXECUTE ON FUNCTION public.transferir_fauna_tanque(p_fauna_id uuid, p_aquario_destino_id uuid, p_quantidade_transferir integer) TO authenticated;

GRANT EXECUTE ON FUNCTION public.transferir_fauna_tanque(p_fauna_id uuid, p_aquario_destino_id uuid, p_quantidade_transferir integer) TO service_role;
SELECT cron.schedule('aquamanager-complete-cycling-daily', '0 3 * * *',
  'SELECT public.processar_ciclagem_aquarios();');
COMMIT;
-- Histórico de saldos de itens
CREATE TABLE public.itens_estoque_movimentos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  item_id uuid REFERENCES public.itens(id) ON DELETE SET NULL,
  nome_item text NOT NULL,
  registrado_em timestamptz NOT NULL DEFAULT clock_timestamp(),
  tipo text NOT NULL CHECK (tipo IN ('saldo_inicial', 'entrada', 'consumo', 'ajuste_positivo', 'ajuste_negativo')),
  quantidade numeric(10,2) NOT NULL CHECK (quantidade >= 0),
  unidade text NOT NULL,
  saldo_anterior numeric(10,2) NOT NULL CHECK (saldo_anterior >= 0),
  saldo_posterior numeric(10,2) NOT NULL CHECK (saldo_posterior >= 0),
  custo numeric(10,2) CHECK (custo IS NULL OR custo >= 0),
  data_compra date,
  fornecedor text,
  observacoes text
);

CREATE INDEX itens_estoque_movimentos_item_idx ON public.itens_estoque_movimentos (item_id, registrado_em DESC);
CREATE INDEX itens_estoque_movimentos_user_idx ON public.itens_estoque_movimentos (user_id);
ALTER TABLE public.itens_estoque_movimentos ENABLE ROW LEVEL SECURITY;
CREATE POLICY movimentos_proprios ON public.itens_estoque_movimentos
  FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
REVOKE ALL ON public.itens_estoque_movimentos FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.itens_estoque_movimentos TO authenticated, service_role;

-- Não é possível reconstituir movimentos anteriores à instalação.
INSERT INTO public.itens_estoque_movimentos
  (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior, observacoes)
SELECT user_id, id, nome, 'saldo_inicial', quantidade_atual, unidade_medida, 0, quantidade_atual,
  'Saldo existente no início do histórico; movimentações anteriores não estão disponíveis.'
FROM public.itens;

CREATE OR REPLACE FUNCTION private.registrar_saldo_item()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  contexto jsonb;
  diferenca numeric;
  tipo_movimento text;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.unidade_medida IS DISTINCT FROM OLD.unidade_medida
      AND OLD.quantidade_atual <> 0 THEN
    RAISE EXCEPTION 'Não é possível alterar a unidade enquanto houver saldo. Registre a saída antes de mudar a unidade.';
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.quantidade_atual IS NOT DISTINCT FROM OLD.quantidade_atual THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    diferenca := NEW.quantidade_atual;
    tipo_movimento := 'saldo_inicial';
  ELSE
    diferenca := NEW.quantidade_atual - OLD.quantidade_atual;
    tipo_movimento := CASE WHEN diferenca > 0 THEN 'ajuste_positivo' ELSE 'ajuste_negativo' END;
  END IF;
  contexto := nullif(current_setting('aquario.movimento_estoque', true), '')::jsonb;
  IF contexto->>'item_id' = NEW.id::text THEN
    IF contexto->>'tipo' = 'entrada' AND diferenca > 0 THEN
      tipo_movimento := 'entrada';
    ELSIF contexto->>'tipo' = 'consumo' AND diferenca < 0 THEN
      tipo_movimento := 'consumo';
    END IF;
  ELSE
    contexto := NULL;
  END IF;

  INSERT INTO public.itens_estoque_movimentos
    (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
     custo, data_compra, fornecedor, observacoes)
  VALUES
    (NEW.user_id, NEW.id, NEW.nome, tipo_movimento, abs(diferenca), NEW.unidade_medida,
     CASE WHEN TG_OP = 'INSERT' THEN 0 ELSE OLD.quantidade_atual END, NEW.quantidade_atual,
     (contexto->>'custo')::numeric, (contexto->>'data_compra')::date,
     contexto->>'fornecedor', contexto->>'observacoes');
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.registrar_saldo_item() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER itens_registrar_saldo
  AFTER INSERT OR UPDATE OF quantidade_atual, unidade_medida ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.registrar_saldo_item();

CREATE OR REPLACE FUNCTION public.dar_baixa_consumivel(p_item_id uuid, p_quantidade_usada numeric)
RETURNS numeric LANGUAGE plpgsql SET search_path = 'public'
AS $function$
DECLARE
  saldo numeric;
  contexto_anterior text := current_setting('aquario.movimento_estoque', true);
BEGIN
  IF p_quantidade_usada IS NULL OR p_quantidade_usada <= 0
      OR p_quantidade_usada <> round(p_quantidade_usada, 2) THEN
    RAISE EXCEPTION 'Quantidade inválida';
  END IF;
  PERFORM set_config('aquario.movimento_estoque', jsonb_build_object('item_id', p_item_id, 'tipo', 'consumo')::text, true);
  UPDATE public.itens SET quantidade_atual = quantidade_atual - p_quantidade_usada
  WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel'
    AND quantidade_atual >= p_quantidade_usada
  RETURNING quantidade_atual INTO saldo;
  PERFORM set_config('aquario.movimento_estoque', coalesce(contexto_anterior, ''), true);
  IF saldo IS NULL THEN
    IF EXISTS (SELECT 1 FROM public.itens WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel') THEN
      RAISE EXCEPTION 'Saldo insuficiente para esta baixa';
    END IF;
    RAISE EXCEPTION 'Item não encontrado';
  END IF;
  RETURN saldo;
END
$function$;
CREATE OR REPLACE FUNCTION public.registrar_reposicao_item(p_item_id uuid, p_quantidade_comprada numeric, p_valor_pago numeric, p_data_compra date, p_vendedor text, p_observacoes text)
RETURNS void LANGUAGE plpgsql SET search_path = 'public'
AS $function$
DECLARE
  atualizado uuid;
  contexto_anterior text := current_setting('aquario.movimento_estoque', true);
BEGIN
  IF p_quantidade_comprada IS NULL OR p_quantidade_comprada <= 0
      OR p_quantidade_comprada <> round(p_quantidade_comprada, 2)
      OR p_valor_pago IS NULL OR p_valor_pago < 0 THEN
    RAISE EXCEPTION 'Valores inválidos';
  END IF;
  PERFORM set_config('aquario.movimento_estoque', jsonb_build_object(
    'item_id', p_item_id, 'tipo', 'entrada', 'custo', p_valor_pago,
    'data_compra', coalesce(p_data_compra, current_date), 'fornecedor', p_vendedor,
    'observacoes', p_observacoes)::text, true);
  UPDATE public.itens SET quantidade_atual = quantidade_atual + p_quantidade_comprada,
    custo_aquisicao = p_valor_pago, local_compra_vendedor = coalesce(nullif(p_vendedor, ''), local_compra_vendedor)
  WHERE id = p_item_id AND user_id = auth.uid() AND natureza_estoque = 'consumivel'
  RETURNING id INTO atualizado;
  PERFORM set_config('aquario.movimento_estoque', coalesce(contexto_anterior, ''), true);
  IF atualizado IS NULL THEN RAISE EXCEPTION 'Item não encontrado'; END IF;
  INSERT INTO public.itens_historico_compras
    (user_id, item_id, data_compra, quantidade_comprada, valor_pago, local_compra_vendedor, observacoes)
  VALUES (auth.uid(), p_item_id, coalesce(p_data_compra, current_date), p_quantidade_comprada, p_valor_pago, p_vendedor, p_observacoes);
END
$function$;

-- Patrimônio de itens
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

-- Classificação de controles complementares de itens
ALTER TABLE public.itens
  ADD COLUMN controles_item text[] NOT NULL DEFAULT '{}',
  ADD CONSTRAINT itens_controles_validos CHECK (
    controles_item <@ ARRAY[
      'patrimonio', 'unidade', 'volume', 'peso', 'validade', 'ferramenta', 'instrumento'
    ]::text[]
    AND array_position(controles_item, NULL) IS NULL
  );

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

-- Fauna: saldo independente e movimentações.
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

-- Os registros antigos são somente arquivo; a movimentação real é gravada no novo saldo.
DROP TRIGGER fauna_log ON public.fauna;

-- Compras e validade de itens
BEGIN;

-- A estrutura nova não reconstrói compras antigas; os dados de teste devem estar vazios.
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM public.itens)
    OR EXISTS (SELECT 1 FROM public.itens_unidades)
    OR EXISTS (SELECT 1 FROM public.itens_estoque_movimentos) THEN
    RAISE EXCEPTION 'A migração exige que os registros de teste de itens estejam vazios. Nenhum dado foi excluído.';
  END IF;
END
$guard$;

ALTER TABLE public.itens
  DROP COLUMN nome,
  DROP COLUMN sku,
  ADD COLUMN data_compra date NOT NULL DEFAULT current_date,
  ADD COLUMN custo_unitario numeric(10,2) NOT NULL DEFAULT 0 CHECK (custo_unitario >= 0),
  ADD COLUMN quantidade_compra numeric(14,3) NOT NULL DEFAULT 1 CHECK (quantidade_compra >= 0),
  ADD COLUMN data_validade date,
  ALTER COLUMN subcategoria_item SET NOT NULL,
  ADD CONSTRAINT itens_item_preenchido_check CHECK (length(btrim(subcategoria_item)) > 0),
  ADD CONSTRAINT itens_validade_consumivel_check CHECK (
    data_validade IS NULL OR (natureza_estoque = 'consumivel'
      AND grupo_item IN ('testes_medicao', 'quimicos_suplementos', 'alimentacao'))
  );

CREATE OR REPLACE FUNCTION private.validar_validade_compra()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
BEGIN
  IF NEW.data_validade IS DISTINCT FROM OLD.data_validade AND EXISTS (
    SELECT 1 FROM public.itens_estoque_movimentos
    WHERE item_id = NEW.id AND tipo = 'entrada' AND lote_id IS NULL
  ) THEN
    RAISE EXCEPTION 'Não é possível alterar a validade: esta compra possui entradas adicionais sem lote.';
  END IF;
  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.validar_validade_compra() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER itens_validar_validade_compra BEFORE UPDATE OF data_validade ON public.itens
  FOR EACH ROW EXECUTE FUNCTION private.validar_validade_compra();

CREATE OR REPLACE FUNCTION private.validar_unidade_item()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $function$
DECLARE v_nome text;
BEGIN
  IF NEW.item_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.item_id IS DISTINCT FROM OLD.item_id) THEN
    SELECT subcategoria_item INTO v_nome FROM public.itens WHERE id = NEW.item_id AND user_id = NEW.user_id;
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

CREATE OR REPLACE FUNCTION private.registrar_movimento_saldo_estoque()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  contexto jsonb; saldo public.itens_estoque_saldos%ROWTYPE;
  antes numeric; depois numeric; mudanca numeric; item_nome text; item_unidade text;
BEGIN
  contexto := nullif(current_setting('aquario.estoque_contexto', true), '')::jsonb;
  IF contexto IS NULL THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RAISE EXCEPTION 'Movimente o estoque usando uma operação autorizada.';
  END IF;
  saldo := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  IF (contexto->>'item_id')::uuid IS DISTINCT FROM saldo.item_id THEN RAISE EXCEPTION 'Contexto de movimentação inválido.'; END IF;
  antes := CASE WHEN TG_OP = 'INSERT' THEN 0 ELSE OLD.quantidade END;
  depois := CASE WHEN TG_OP = 'DELETE' THEN 0 ELSE NEW.quantidade END;
  mudanca := depois - antes;
  IF contexto->>'tipo' = 'transferencia' AND mudanca > 0 THEN RETURN NEW; END IF;
  IF mudanca = 0 THEN
    IF TG_OP = 'UPDATE' AND OLD.local_id IS DISTINCT FROM NEW.local_id AND OLD.quantidade > 0 THEN
      SELECT subcategoria_item, unidade_medida INTO item_nome, item_unidade FROM public.itens WHERE id = saldo.item_id;
      INSERT INTO public.itens_estoque_movimentos
        (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
         observacoes, local_origem_id, local_destino_id, lote_id, unidade_id, operacao_id)
      VALUES (saldo.user_id, saldo.item_id, item_nome, 'transferencia', OLD.quantidade, item_unidade,
        OLD.quantidade, NEW.quantidade, contexto->>'observacoes', OLD.local_id, NEW.local_id,
        NEW.lote_id, NEW.unidade_id, coalesce(nullif(contexto->>'operacao_id', '')::uuid, gen_random_uuid()));
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;
  SELECT subcategoria_item, unidade_medida INTO item_nome, item_unidade FROM public.itens WHERE id = saldo.item_id;
  INSERT INTO public.itens_estoque_movimentos
    (user_id, item_id, nome_item, tipo, quantidade, unidade, saldo_anterior, saldo_posterior,
     custo, data_compra, fornecedor, observacoes, local_origem_id, local_destino_id, lote_id, unidade_id, operacao_id)
  VALUES (saldo.user_id, saldo.item_id, item_nome, contexto->>'tipo', abs(mudanca), item_unidade, antes, depois,
    nullif(contexto->>'custo', '')::numeric, nullif(contexto->>'data', '')::date,
    contexto->>'fornecedor', contexto->>'observacoes', nullif(contexto->>'local_origem_id', '')::uuid,
    nullif(contexto->>'local_destino_id', '')::uuid, saldo.lote_id, saldo.unidade_id,
    coalesce(nullif(contexto->>'operacao_id', '')::uuid, gen_random_uuid()));
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.registrar_entrada_estoque(
  p_item_id uuid, p_quantidade numeric, p_valor_pago numeric, p_data_compra date,
  p_fornecedor text, p_observacoes text, p_local_id uuid DEFAULT NULL,
  p_controlar_lote boolean DEFAULT false, p_codigo_lote text DEFAULT NULL,
  p_data_fabricacao date DEFAULT NULL, p_data_abertura date DEFAULT NULL, p_validade date DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  item public.itens%ROWTYPE; v_local_id uuid; lote uuid;
  contexto_anterior text := current_setting('aquario.estoque_contexto', true); op uuid := gen_random_uuid();
BEGIN
  IF auth.uid() IS NULL OR NOT private.profile_ok() THEN RAISE EXCEPTION 'Conta sem permissão.'; END IF;
  IF p_quantidade IS NULL OR p_quantidade <= 0 OR p_quantidade <> round(p_quantidade, 3)
      OR p_valor_pago IS NULL OR p_valor_pago < 0 THEN RAISE EXCEPTION 'Quantidade ou valor de entrada inválido.'; END IF;
  SELECT * INTO item FROM public.itens WHERE id = p_item_id AND user_id = auth.uid() FOR UPDATE;
  IF NOT FOUND OR item.natureza_estoque <> 'consumivel' THEN RAISE EXCEPTION 'Consumível não encontrado.'; END IF;
  IF item.data_validade IS NOT NULL AND NOT coalesce(p_controlar_lote, false) THEN
    RAISE EXCEPTION 'Uma nova compra de item com validade deve ser registrada como lote.';
  END IF;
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
    INSERT INTO public.itens_estoque_lotes (user_id, item_id, codigo, data_fabricacao, data_abertura, validade)
    VALUES (auth.uid(), item.id, nullif(btrim(p_codigo_lote), ''), p_data_fabricacao, p_data_abertura, p_validade)
    RETURNING id INTO lote;
  ELSIF p_codigo_lote IS NOT NULL OR p_data_fabricacao IS NOT NULL OR p_data_abertura IS NOT NULL OR p_validade IS NOT NULL THEN
    RAISE EXCEPTION 'Ative o controle de lote para preencher os dados do lote.';
  END IF;
  PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
    'item_id', item.id, 'tipo', 'entrada', 'custo', p_valor_pago,
    'data', coalesce(p_data_compra, current_date), 'fornecedor', p_fornecedor,
    'observacoes', p_observacoes, 'local_destino_id', v_local_id, 'lote_id', lote, 'operacao_id', op)::text, true);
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
  INSERT INTO public.itens_historico_compras
    (user_id, item_id, data_compra, quantidade_comprada, valor_pago, local_compra_vendedor, observacoes)
  VALUES (auth.uid(), item.id, coalesce(p_data_compra, current_date), p_quantidade, p_valor_pago, p_fornecedor, p_observacoes);
  PERFORM set_config('aquario.estoque_contexto', coalesce(contexto_anterior, ''), true);
  RETURN lote;
END
$function$;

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
    SELECT coalesce(sum(s.quantidade),0) INTO disponivel FROM public.itens_estoque_saldos s
    LEFT JOIN public.itens_estoque_lotes l ON l.id = s.lote_id
    WHERE s.item_id = item.id AND s.local_id = origem AND (p_lote_id IS NULL OR s.lote_id = p_lote_id)
      AND s.unidade_id IS NULL
      AND (p_tipo <> 'descarte_vencido' OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) < current_date);
    IF p_quantidade > disponivel THEN RAISE EXCEPTION 'Saldo insuficiente neste local ou lote.'; END IF;
  END IF;
  restante := p_quantidade;
  IF p_tipo IN ('consumo','perda','descarte','descarte_vencido','ajuste_negativo','transferencia') THEN
    FOR saldo IN
      SELECT s.*, coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) AS validade
      FROM public.itens_estoque_saldos s
      LEFT JOIN public.itens_estoque_lotes l ON l.id = s.lote_id
      WHERE s.item_id = item.id AND s.local_id = origem AND s.unidade_id IS NULL
        AND s.quantidade > 0 AND (p_lote_id IS NULL OR s.lote_id = p_lote_id)
        AND (p_tipo <> 'consumo' OR coalesce(p_permitir_vencido, false)
          OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) IS NULL
          OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) >= current_date)
        AND (p_tipo <> 'descarte_vencido'
          OR coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) < current_date)
      ORDER BY coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) ASC NULLS LAST, s.id
      FOR UPDATE OF s
    LOOP
      EXIT WHEN restante <= 0;
      quantidade_lote := least(restante, saldo.quantidade);
      PERFORM set_config('aquario.estoque_contexto', jsonb_build_object(
        'item_id', item.id, 'tipo', CASE WHEN p_tipo = 'descarte_vencido' THEN 'descarte' ELSE p_tipo END,
        'custo', p_custo, 'data', p_data, 'fornecedor', p_fornecedor, 'observacoes', p_observacoes,
        'local_origem_id', origem, 'local_destino_id', destino, 'lote_id', saldo.lote_id, 'operacao_id', op)::text, true);
      UPDATE public.itens_estoque_saldos SET quantidade = quantidade - quantidade_lote WHERE id = saldo.id;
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
            LEFT JOIN public.itens_estoque_lotes l ON l.id = s.lote_id
            WHERE s.item_id = item.id AND s.local_id = origem AND s.unidade_id IS NULL AND s.quantidade > 0
              AND coalesce(l.validade, CASE WHEN s.lote_id IS NULL THEN item.data_validade END) < current_date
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

ALTER TABLE public.notificacoes DROP CONSTRAINT notificacoes_tipo_check;
ALTER TABLE public.notificacoes ADD CONSTRAINT notificacoes_tipo_check
  CHECK (tipo IN ('ciclagem_concluida', 'item_validade_proxima', 'item_validade_hoje'));

CREATE OR REPLACE FUNCTION public.processar_validade_itens()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE hoje date := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date; total integer;
BEGIN
  WITH saldos_validade AS (
    SELECT i.id AS item_id, i.user_id, i.aquario_id, i.subcategoria_item, i.marca, i.unidade_medida,
      i.data_validade AS validade, NULL::uuid AS lote_id, sum(s.quantidade) AS quantidade
    FROM public.itens i JOIN public.itens_estoque_saldos s ON s.item_id = i.id AND s.user_id = i.user_id
    WHERE i.grupo_item IN ('testes_medicao', 'quimicos_suplementos', 'alimentacao')
      AND i.natureza_estoque = 'consumivel' AND i.status <> 'descartado'
      AND i.data_validade IN (hoje, hoje + 5) AND s.lote_id IS NULL
    GROUP BY i.id
    HAVING sum(s.quantidade) > 0
    UNION ALL
    SELECT i.id, i.user_id, i.aquario_id, i.subcategoria_item, i.marca, i.unidade_medida,
      l.validade, l.id, sum(s.quantidade)
    FROM public.itens i
    JOIN public.itens_estoque_lotes l ON l.item_id = i.id AND l.user_id = i.user_id
    JOIN public.itens_estoque_saldos s ON s.item_id = i.id AND s.lote_id = l.id AND s.user_id = i.user_id
    WHERE i.grupo_item IN ('testes_medicao', 'quimicos_suplementos', 'alimentacao')
      AND i.natureza_estoque = 'consumivel' AND i.status <> 'descartado' AND l.validade IN (hoje, hoje + 5)
    GROUP BY i.id, l.id
    HAVING sum(s.quantidade) > 0
  )
  INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
  SELECT user_id,
    CASE WHEN validade = hoje THEN 'item_validade_hoje' ELSE 'item_validade_proxima' END,
    CASE WHEN validade = hoje THEN 'Vence hoje — ' ELSE 'Próximo do vencimento — ' END || subcategoria_item,
    format('%s%s vence em %s. Saldo disponível: %s %s.',
      subcategoria_item, CASE WHEN nullif(btrim(marca), '') IS NULL THEN '' ELSE ' · ' || marca END,
      to_char(validade, 'DD/MM/YYYY'), quantidade, unidade_medida),
    aquario_id,
    'validade:' || coalesce(lote_id::text, 'item:' || item_id::text) || ':' || validade::text || ':' ||
      CASE WHEN validade = hoje THEN 'hoje' ELSE '5dias' END,
    jsonb_build_object('item_id', item_id, 'lote_id', lote_id, 'validade', validade)
  FROM saldos_validade
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;
  GET DIAGNOSTICS total = ROW_COUNT;
  RETURN total;
END
$function$;
REVOKE ALL ON FUNCTION public.processar_validade_itens() FROM PUBLIC, anon, authenticated;
SELECT cron.schedule('aquamanager-validade-itens', '*/15 * * * *', 'SELECT public.processar_validade_itens();');

COMMIT;

BEGIN;
CREATE TABLE public.catalogo_parametros_agua (
  chave text PRIMARY KEY,
  nome text NOT NULL,
  ordem integer NOT NULL UNIQUE,
  faixa_min numeric(10,3),
  faixa_max numeric(10,3),
  legado boolean NOT NULL DEFAULT false,
  CHECK (
    (legado AND faixa_min IS NULL AND faixa_max IS NULL)
    OR (NOT legado AND faixa_min IS NOT NULL AND faixa_max IS NOT NULL AND faixa_max >= faixa_min)
  )
);
INSERT INTO public.catalogo_parametros_agua (chave, nome, ordem, faixa_min, faixa_max, legado) VALUES
  ('ph', 'pH', 1, 6.5, 7.5, false),
  ('temperatura', 'Temperatura (°C)', 2, 24, 26, false),
  ('amonia', 'Amônia (NH₃)', 3, 0, 0.5, false),
  ('nitrito', 'Nitrito (NO₂⁻)', 4, 0, 0.5, false),
  ('nitrato', 'Nitrato (NO₃⁻)', 5, 0, 20, false),
  ('co2', 'CO₂', 6, 20, 30, false),
  ('calcio', 'Cálcio (Ca²⁺)', 7, 350, 450, false),
  ('kh', 'KH (Dureza Carbonática)', 8, 6, 8, false),
  ('gh', 'GH (Dureza Geral)', 9, 10, 15, false),
  ('magnesio', 'Magnésio (Mg²⁺)', 10, 1200, 1400, false),
  ('oxigenio_dissolvido', 'Oxigênio Dissolvido', 11, 6, 8, false),
  ('fosfato', 'Fosfato (PO₄³⁻)', 12, 0, 0.5, false),
  ('potassio', 'Potássio (K)', 13, 10, 30, false),
  ('ferro', 'Ferro (Fe)', 14, 0.1, 0.5, false),
  ('salinidade', 'Salinidade', 15, 1025, 1035, false),
  ('cloro', 'Cloro', 16, 0, 0.5, false),
  ('tds', 'TDS (Sólidos Dissolvidos Totais)', 17, 200, 300, false),
  ('reserva_alcalina', 'Reserva alcalina', 18, NULL, NULL, true);
ALTER TABLE public.catalogo_parametros_agua ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.catalogo_parametros_agua FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.catalogo_parametros_agua TO authenticated;
GRANT ALL ON public.catalogo_parametros_agua TO service_role;
CREATE POLICY catalogo_parametros_leitura ON public.catalogo_parametros_agua
  FOR SELECT TO authenticated USING (true);
ALTER TABLE public.parametros_agua
  ADD COLUMN cloro numeric(8,3),
  ALTER COLUMN salinidade TYPE numeric(10,3);
ALTER TABLE public.faixas_ideais_parametros
  DROP CONSTRAINT faixas_ideais_parametros_parametro_chave_check,
  ADD CONSTRAINT faixas_ideais_parametros_catalogo_fkey
    FOREIGN KEY (parametro_chave) REFERENCES public.catalogo_parametros_agua(chave);
CREATE FUNCTION private.inicializar_faixas_parametros()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.faixas_ideais_parametros
    (user_id, aquario_id, parametro_chave, valor_min, valor_max, ativo)
  SELECT NEW.user_id, NEW.id, chave, faixa_min, faixa_max, true
  FROM public.catalogo_parametros_agua
  WHERE NOT legado;
  RETURN NEW;
END
$function$;
CREATE TRIGGER aquarios_inicializar_faixas
  AFTER INSERT ON public.aquarios
  FOR EACH ROW EXECUTE FUNCTION private.inicializar_faixas_parametros();
COMMIT;
