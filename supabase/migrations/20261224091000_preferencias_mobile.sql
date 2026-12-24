create table private.mobile_devices(
 token text primary key check(length(token) between 30 and 4096),
 uid uuid not null references auth.users on delete cascade,
 since_at timestamptz not null default now());
create index on private.mobile_devices(uid);
create table private.mobile_choices(
 uid uuid primary key references auth.users on delete cascade,
 muted text[] not null default '{}');
create table private.mobile_queue(
 token text references private.mobile_devices on delete cascade,
 nid uuid references public.notificacoes on delete cascade,
 category text not null, bucket text not null, due timestamptz not null, until_at timestamptz not null,
 attempts int not null default 0, lease uuid, retry timestamptz, primary key(token,nid));
create index on private.mobile_queue(due);
create index on private.mobile_queue(nid);
create table private.mobile_calls(key uuid primary key default gen_random_uuid(), expires timestamptz default now()+interval '2 minutes');
revoke all on private.mobile_devices,private.mobile_choices,private.mobile_queue,private.mobile_calls from public,anon,authenticated;
create table private.mobile_release as select now() installed;
revoke all on private.mobile_release from public,anon,authenticated;
create function public.mobile_config(p_token text default null,p_enable boolean default false,p_muted text[] default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); disabled text[];
begin
 if u is null then raise exception 'Login necessário'; end if;
 if p_muted is not null then
 insert into private.mobile_choices values(u,p_muted) on conflict(uid) do update set muted=excluded.muted;
 delete from private.mobile_queue q using private.mobile_devices d where d.token=q.token and d.uid=u and q.category=any(p_muted);
 end if;
 if p_token is not null then
 delete from private.mobile_devices where token=p_token and (uid<>u or not p_enable);
 if p_enable then insert into private.mobile_devices(token,uid) values(p_token,u) on conflict do nothing; end if;
 end if;
 select muted into disabled from private.mobile_choices where uid=u;
 return jsonb_build_object('muted',coalesce(disabled,'{}'),'existing',
 (select created_at from auth.users where id=u)<(select installed from private.mobile_release) or exists(select from public.aquarios where user_id=u),
 'aquarios',exists(select from public.aquarios where user_id=u),
 'fauna',exists(select from public.fauna where user_id=u),
 'rotinas',exists(select from public.rotinas where user_id=u),
 'itens',exists(select from public.itens where user_id=u));
end $$;
revoke all on function public.mobile_config from public,anon;
grant execute on function public.mobile_config to authenticated;
alter table public.notificacoes drop constraint notificacoes_tipo_check;
alter table public.notificacoes add constraint notificacoes_tipo_check check(tipo in ('ciclagem_concluida','item_validade_proxima','item_validade_hoje','estoque_baixo','parametro_fora_faixa','rotina_prevista','unidade_prazo','sem_medicao'));
create function private.mobile_schedule() returns trigger language plpgsql security definer set search_path='' as $$
declare
 cat text:=case when new.dedupe_key like 'tpa:%' then 'tpa' else new.tipo end;
 local_now timestamp:=now() at time zone 'America/Sao_Paulo';
 day_at date:=local_now::date;
 start_at timestamptz; end_at timestamptz; send_at timestamptz;
 grp text:=new.id::text;
begin
 if cat not in ('tpa','rotina_prevista','ciclagem_concluida','item_validade_proxima','item_validade_hoje','sem_medicao')
 or not exists(select from private.mobile_devices where uid=new.user_id)
 or exists(select from private.mobile_choices where uid=new.user_id and cat=any(muted)) then return null; end if;
 if local_now::time>=time '19:55' then
 if cat in ('tpa','rotina_prevista','item_validade_hoje','item_validade_proxima') then return null; end if;
 day_at:=day_at+1;
 end if;
 start_at:=greatest(now(),(day_at+time '08:00') at time zone 'America/Sao_Paulo');
 end_at:=(day_at+time '20:00') at time zone 'America/Sao_Paulo';
 if cat like 'item_validade_%' then
 grp:=cat||':'||coalesce(new.aquario_id::text,'geral')||':'||(new.metadata->>'validade');
 select min(q.due) into send_at from private.mobile_queue q join private.mobile_devices d using(token)
 where d.uid=new.user_id and q.bucket=grp and q.until_at=end_at;
 end if;
 if send_at is null then
 for k in 1..12 loop
 send_at:=start_at+random()*(end_at-start_at-interval '4 min');
 exit when not exists(select from private.mobile_queue q join private.mobile_devices d using(token)
 where d.uid=new.user_id and q.due between send_at-interval '20 min' and send_at+interval '20 min');
 end loop;
 end if;
 insert into private.mobile_queue(token,nid,category,bucket,due,until_at)
 select token,new.id,cat,grp,send_at,end_at from private.mobile_devices where uid=new.user_id;
 return null;
end $$;
create trigger mobile_schedule after insert on public.notificacoes for each row execute function private.mobile_schedule();
create function private.mobile_inactive() returns void language sql security definer set search_path='' as $$
 insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata)
 select uid,'sem_medicao','Como está a água dos seus aquários?','Há mais de 45 dias sem novas medições. Que tal registrar os parâmetros?',
 'sem_medicao:'||uid||':'||extract(epoch from last_at),jsonb_build_object('last',last_at)
 from (select d.uid,coalesce((select max(p.created_at) from public.parametros_agua p where p.user_id=d.uid),min(a.created_at)) last_at
 from (select distinct uid from private.mobile_devices) d join public.aquarios a on a.user_id=d.uid
 where not exists(select from private.mobile_choices c where c.uid=d.uid and 'sem_medicao'=any(c.muted)) group by d.uid) s
 where last_at<now()-interval '45 days' on conflict do nothing
$$;
select cron.schedule('mobile-inatividade','8 3 * * *','select private.mobile_inactive()');
