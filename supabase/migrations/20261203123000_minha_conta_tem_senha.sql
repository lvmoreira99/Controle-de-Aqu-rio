CREATE OR REPLACE FUNCTION public.minha_conta_tem_senha()
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  tem_senha boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Autenticação necessária';
  END IF;

  SELECT coalesce(u.encrypted_password <> '', false)
    INTO STRICT tem_senha
    FROM auth.users AS u
    WHERE u.id = auth.uid();
  RETURN tem_senha;
END
$function$;

REVOKE ALL ON FUNCTION public.minha_conta_tem_senha() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.minha_conta_tem_senha() TO authenticated;
