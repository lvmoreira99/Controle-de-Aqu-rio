LOCK TABLE public.parametros_agua, public.faixas_ideais_parametros IN SHARE ROW EXCLUSIVE MODE;

ALTER TABLE private.notificacoes_parametros_estado
  ADD COLUMN parametros text[] NOT NULL DEFAULT ARRAY[]::text[];

CREATE FUNCTION private.parametros_atuais_fora_da_faixa(p_aquario_id uuid)
RETURNS TABLE (chave text, detalhe text)
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT f.parametro_chave,
    format('%s: %s (ideal %s–%s)', c.nome, m.dados ->> f.parametro_chave, f.valor_min, f.valor_max)
  FROM (
    SELECT to_jsonb(p) AS dados
    FROM public.parametros_agua p
    WHERE p.aquario_id = p_aquario_id
    ORDER BY p.data_hora DESC, p.created_at DESC, p.id DESC
    LIMIT 1
  ) m
  JOIN public.faixas_ideais_parametros f ON f.aquario_id = p_aquario_id AND f.ativo
  JOIN public.catalogo_parametros_agua c ON c.chave = f.parametro_chave
  WHERE m.dados ->> f.parametro_chave IS NOT NULL
    AND ((m.dados ->> f.parametro_chave)::numeric < f.valor_min
      OR (m.dados ->> f.parametro_chave)::numeric > f.valor_max);
$$;

UPDATE private.notificacoes_parametros_estado e
SET parametros = ARRAY(SELECT chave FROM private.parametros_atuais_fora_da_faixa(e.aquario_id) ORDER BY chave);

CREATE OR REPLACE FUNCTION private.processar_notificacao_parametros(v_aquario uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_atuais text[];
  v_anteriores text[];
  v_novos text[];
  v_detalhes text;
  v_aquario_row public.aquarios%ROWTYPE;
BEGIN
  SELECT * INTO v_aquario_row FROM public.aquarios WHERE id = v_aquario FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT parametros INTO v_anteriores
  FROM private.notificacoes_parametros_estado WHERE aquario_id = v_aquario;
  SELECT coalesce(array_agg(chave ORDER BY chave), ARRAY[]::text[]) INTO v_atuais
  FROM private.parametros_atuais_fora_da_faixa(v_aquario);
  SELECT ARRAY(SELECT unnest(v_atuais) EXCEPT SELECT unnest(coalesce(v_anteriores, ARRAY[]::text[])))
  INTO v_novos;
  INSERT INTO private.notificacoes_parametros_estado (aquario_id, fora_da_faixa, parametros)
  VALUES (v_aquario, cardinality(v_atuais) > 0, v_atuais)
  ON CONFLICT (aquario_id) DO UPDATE
    SET fora_da_faixa = EXCLUDED.fora_da_faixa, parametros = EXCLUDED.parametros;
  IF cardinality(v_novos) > 0 THEN
    SELECT string_agg(detalhe, ' · ' ORDER BY chave) INTO v_detalhes
    FROM private.parametros_atuais_fora_da_faixa(v_aquario) WHERE chave = ANY(v_novos);
    INSERT INTO public.notificacoes (user_id, tipo, titulo, mensagem, aquario_id, dedupe_key, metadata)
    VALUES (v_aquario_row.user_id, 'parametro_fora_faixa',
      'Parâmetro fora da faixa — ' || v_aquario_row.nome, v_detalhes, v_aquario,
      'parametro:' || v_aquario::text || ':' || gen_random_uuid()::text,
      jsonb_build_object('parametros', v_novos));
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.parametros_atuais_fora_da_faixa(uuid) FROM PUBLIC, anon, authenticated;
