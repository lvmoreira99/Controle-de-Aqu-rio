CREATE INDEX notificacoes_aquario_id_idx
  ON public.notificacoes (aquario_id);

DO $$
DECLARE
  policy_record record;
  policy_roles text;
  using_expression text;
  check_expression text;
  create_statement text;
BEGIN
  FOR policy_record IN
    SELECT *
    FROM pg_policies
    WHERE schemaname = 'public'
      AND (
        coalesce(qual, '') LIKE '%auth.uid()%'
        OR coalesce(with_check, '') LIKE '%auth.uid()%'
      )
  LOOP
    SELECT string_agg(
      CASE WHEN lower(role_name::text) = 'public' THEN 'PUBLIC' ELSE quote_ident(role_name::text) END,
      ', '
    )
    INTO policy_roles
    FROM unnest(policy_record.roles) AS roles(role_name);

    using_expression := replace(
      replace(
        replace(coalesce(policy_record.qual, ''), '(select auth.uid())', '__AUTH_UID_SELECT__'),
        'auth.uid()',
        '(select auth.uid())'
      ),
      '__AUTH_UID_SELECT__',
      '(select auth.uid())'
    );
    check_expression := replace(
      replace(
        replace(coalesce(policy_record.with_check, ''), '(select auth.uid())', '__AUTH_UID_SELECT__'),
        'auth.uid()',
        '(select auth.uid())'
      ),
      '__AUTH_UID_SELECT__',
      '(select auth.uid())'
    );

    EXECUTE format(
      'DROP POLICY %I ON %I.%I',
      policy_record.policyname,
      policy_record.schemaname,
      policy_record.tablename
    );

    create_statement := format(
      'CREATE POLICY %I ON %I.%I AS %s FOR %s TO %s',
      policy_record.policyname,
      policy_record.schemaname,
      policy_record.tablename,
      policy_record.permissive,
      policy_record.cmd,
      policy_roles
    );

    IF policy_record.qual IS NOT NULL THEN
      create_statement := create_statement || format(' USING (%s)', using_expression);
    END IF;
    IF policy_record.with_check IS NOT NULL THEN
      create_statement := create_statement || format(' WITH CHECK (%s)', check_expression);
    END IF;

    EXECUTE create_statement;
  END LOOP;
END;
$$;
