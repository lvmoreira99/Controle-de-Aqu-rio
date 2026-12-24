create schema if not exists private;
create table private.exportacao_limite (
  usuario uuid primary key references auth.users(id) on delete cascade,
  liberado_em timestamptz not null
);
alter table private.exportacao_limite enable row level security;
revoke all on private.exportacao_limite from public, anon, authenticated;
