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
      'itens_movimentacoes_log', 'faixas_ideais_parametros', 'parametros_agua',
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
  created_at timestamp with time zone DEFAULT now() NOT NULL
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

ALTER TABLE public.faixas_ideais_parametros ADD CONSTRAINT faixas_ideais_parametros_parametro_chave_check CHECK (parametro_chave = ANY (ARRAY['temperatura'::text, 'ph'::text, 'amonia'::text, 'nitrito'::text, 'nitrato'::text, 'gh'::text, 'kh'::text, 'fosfato'::text, 'co2'::text, 'salinidade'::text, 'calcio'::text, 'magnesio'::text, 'reserva_alcalina'::text]));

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
AS $function$declare v numeric;begin if p_quantidade_usada<=0 then raise exception 'Quantidade inválida';end if;update public.itens set quantidade_atual=greatest(0,quantidade_atual-p_quantidade_usada) where id=p_item_id and user_id=auth.uid() and natureza_estoque='consumivel' returning quantidade_atual into v;if not found then raise exception 'Item não encontrado';end if;return v;end$function$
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