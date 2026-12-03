CREATE TABLE public."Projeto_Ativo" (
  data date PRIMARY KEY
);

ALTER TABLE public."Projeto_Ativo" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."Projeto_Ativo" FROM PUBLIC, anon, authenticated;

-- A verificação horária respeita eventuais alterações no fuso de Brasília.
SELECT cron.schedule(
  'projeto-ativo-diario',
  '0 * * * *',
  $cron$
    INSERT INTO public."Projeto_Ativo" (data)
    SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date
    WHERE EXTRACT(HOUR FROM now() AT TIME ZONE 'America/Sao_Paulo') = 12
    ON CONFLICT (data) DO NOTHING;
  $cron$
);
