-- Execute em ambiente de teste com permissão para criar usuários temporários.
BEGIN;

INSERT INTO auth.users (id, email, encrypted_password, raw_user_meta_data)
VALUES
  ('318288e7-17be-429b-86a8-5906d2476a11', 'sem-senha@example.invalid', NULL, '{}'),
  ('318288e7-17be-429b-86a8-5906d2476a12', 'com-senha@example.invalid', 'hash-de-teste', '{}');

DO $test$
BEGIN
  IF has_function_privilege('anon', 'public.minha_conta_tem_senha()', 'EXECUTE') THEN
    RAISE EXCEPTION 'A função não deve permitir acesso anônimo';
  END IF;
END
$test$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '318288e7-17be-429b-86a8-5906d2476a11', true);
DO $test$
BEGIN
  IF public.minha_conta_tem_senha() IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Usuário sem senha deve retornar falso';
  END IF;
END
$test$;

SELECT set_config('request.jwt.claim.sub', '318288e7-17be-429b-86a8-5906d2476a12', true);
DO $test$
BEGIN
  IF public.minha_conta_tem_senha() IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Usuário com senha deve retornar verdadeiro';
  END IF;
END
$test$;

SELECT set_config('request.jwt.claim.sub', '', true);
DO $test$
DECLARE
  rejeitado boolean := false;
BEGIN
  BEGIN
    PERFORM public.minha_conta_tem_senha();
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Autenticação necessária' THEN RAISE; END IF;
    rejeitado := true;
  END;
  IF NOT rejeitado THEN RAISE EXCEPTION 'A função deve exigir autenticação'; END IF;
END
$test$;

ROLLBACK;
