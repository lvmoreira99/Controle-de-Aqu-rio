create table public.contato_usuario (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tipo text not null check (tipo in ('problema','sugestao','duvida','solicitacao','reclamacao')),
  mensagem text not null check (char_length(mensagem) between 1 and 1000 and mensagem ~ '[^[:space:]]'),
  created_at timestamptz not null default now()
);
create index contato_usuario_user_id_idx on public.contato_usuario (user_id);
alter table public.contato_usuario enable row level security;
revoke all on public.contato_usuario from public, anon, authenticated;
grant insert (tipo, mensagem) on public.contato_usuario to authenticated;
create policy contato_usuario_enviar on public.contato_usuario
  for insert to authenticated
  with check (user_id = (select auth.uid()) and exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.cadastro_completo and p.status_conta = 'ativo'
  ));
