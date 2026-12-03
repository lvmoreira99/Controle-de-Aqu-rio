CREATE OR REPLACE FUNCTION public.excluir_catalogo_item(p_tipo text, p_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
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
  ELSIF p_tipo = 'categoria' THEN
    SELECT grupo_id INTO v_pai FROM public.categorias_itens WHERE id = p_id AND user_id = uid;
    IF NOT FOUND THEN RAISE EXCEPTION 'Registro não encontrado.'; END IF;
    IF EXISTS (SELECT 1 FROM public.itens WHERE categoria_catalogo_id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Esta categoria está em uso por itens cadastrados e não pode ser excluída.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.categorias_itens WHERE grupo_id = v_pai AND user_id = uid AND id <> p_id) THEN
      RAISE EXCEPTION 'O grupo precisa ter ao menos uma categoria. Exclua o grupo ou crie outra categoria antes.';
    END IF;
    DELETE FROM public.categorias_itens WHERE id = p_id AND user_id = uid;
  ELSIF p_tipo = 'item' THEN
    SELECT categoria_id INTO v_pai FROM public.catalogo_itens WHERE id = p_id AND user_id = uid;
    IF NOT FOUND THEN RAISE EXCEPTION 'Registro não encontrado.'; END IF;
    IF EXISTS (SELECT 1 FROM public.itens WHERE item_catalogo_id = p_id AND user_id = uid) THEN
      RAISE EXCEPTION 'Este item está em uso por itens cadastrados e não pode ser excluído.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.catalogo_itens WHERE categoria_id = v_pai AND user_id = uid AND id <> p_id) THEN
      RAISE EXCEPTION 'A categoria precisa ter ao menos um item. Exclua a categoria ou crie outro item antes.';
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
$function$;
REVOKE ALL ON FUNCTION public.excluir_catalogo_item(text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.excluir_catalogo_item(text,uuid) TO authenticated;
