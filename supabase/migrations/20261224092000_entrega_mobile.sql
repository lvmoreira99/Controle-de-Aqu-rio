create function private.mobile_valid(n public.notificacoes,cat text,day_at date) returns boolean
language sql stable set search_path='' as $$
select n.read_at is null and case cat
when 'tpa' then exists(select from public.aquarios where id=n.aquario_id and proxima_tpa_prevista=day_at)
when 'rotina_prevista' then exists(select from public.rotinas r where r.id=(n.metadata->>'rotina_id')::uuid and r.user_id=n.user_id
 and r.aquario_id is not distinct from n.aquario_id and status='pendente' and r.data_referencia<=day_at and (data_fim is null or data_fim>=day_at)
 and not exists(select from public.rotinas_historico_execucoes h where h.rotina_id=r.id and h.data_prevista=day_at)
 and case when tipo_rotina='pontual' then data_referencia=day_at
 when frequencia_unidade in ('diaria','semanal') then (day_at-data_referencia)%(frequencia_valor*case when frequencia_unidade='diaria' then 1 else 7 end)=0
 else exists(select from (select (extract(year from day_at)::int-extract(year from data_referencia)::int)*12+extract(month from day_at)::int-extract(month from data_referencia)::int as m) x
 where m%(frequencia_valor*case when frequencia_unidade='anual' then 12 else 1 end)=0 and (data_referencia+make_interval(months=>m))::date=day_at) end)
when 'sem_medicao' then exists(select from public.aquarios where user_id=n.user_id)
 and not exists(select from public.parametros_agua where user_id=n.user_id and created_at>=(n.metadata->>'last')::timestamptz+interval '1 microsecond')
when 'ciclagem_concluida' then exists(select from public.aquarios where id=n.aquario_id and status='ativo')
else exists(select from public.itens i join public.catalogo_itens c on i.item_catalogo_id=c.id where c.tem_validade and i.id=(n.metadata->>'item_id')::uuid
 and i.user_id=n.user_id and i.quantidade_compra>0 and i.aquario_id is not distinct from n.aquario_id and i.data_validade=(n.metadata->>'validade')::date
 and i.data_validade=day_at+case when cat='item_validade_hoje' then 0 else 5 end) end
$$;
create function public.mobile_batch(p_key uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare t timestamp:=now() at time zone 'America/Sao_Paulo'; result jsonb;
begin
 delete from private.mobile_calls where key=p_key and expires>now();
 if not found or t::time < time '08:00' or t::time>=time '20:00' then return '[]'; end if;
 delete from private.mobile_queue q using public.notificacoes n where n.id=q.nid and q.due<=now() and not private.mobile_valid(n,q.category,t::date);
 with batches as materialized (
 select q.token,q.bucket,gen_random_uuid() as ticket from private.mobile_queue q join private.mobile_devices d using(token)
 join public.profiles p on p.id=d.uid and p.status_conta='ativo'
 where due<=now() and until_at>now() and coalesce(retry,due)<=now() and attempts<4
 and not exists(select from private.mobile_choices where uid=d.uid and category=any(muted))
 group by q.token,q.bucket order by min(q.due) limit 40),
 jobs as (update private.mobile_queue q set attempts=attempts+1,retry=now()+interval '5 min',lease=b.ticket from batches b
 where q.token=b.token and q.bucket=b.bucket and coalesce(q.retry,q.due)<=now() and q.until_at>now() and q.attempts<4 returning q.*),
 grouped as (select j.token,j.lease,j.category,d.uid,min(j.until_at) as deadline,min(a.nome) as aquarium,
 jsonb_agg(jsonb_build_object('id',n.id,'title',n.titulo,'name',coalesce(i.subcategoria_item,r.titulo),'date',n.metadata->>'date','expiry',n.metadata->>'validade') order by n.id) as items
 from jobs j join private.mobile_devices d using(token) join public.notificacoes n on n.id=j.nid and n.user_id=d.uid
 left join public.aquarios a on n.aquario_id=a.id left join public.itens i on i.id=(n.metadata->>'item_id')::uuid
 left join public.rotinas r on r.id=(n.metadata->>'rotina_id')::uuid group by j.token,j.lease,j.category,d.uid)
 select coalesce(jsonb_agg(grouped),'[]') into result from grouped;
 return result;
end $$;
create function public.mobile_finish(p_done uuid[],p_invalid uuid[]) returns void language plpgsql security definer set search_path='' as $$
begin
 delete from private.mobile_devices where token in(select token from private.mobile_queue where lease=any(p_invalid));
 delete from private.mobile_queue where lease=any(p_done);
end $$;
revoke all on function public.mobile_batch,public.mobile_finish from public,anon,authenticated;
grant execute on function public.mobile_batch,public.mobile_finish to service_role;
create function private.mobile_tick() returns void language plpgsql security definer set search_path='' as $$
declare nonce uuid;
begin
 delete from private.mobile_calls where expires<=now();
 delete from private.mobile_queue where until_at<=now() or (attempts>=4 and retry<=now());
 if exists(select from private.mobile_queue where due<=now() and coalesce(retry,due)<=now()) then
 insert into private.mobile_calls default values returning key into nonce;
 perform net.http_post(url:='https://dqtghqqnfcbajqqzdeof.supabase.co/functions/v1/mobile-push',
 body:=jsonb_build_object('key',nonce),timeout_milliseconds:=55000);
 end if;
end $$;
revoke all on function private.mobile_tick,private.mobile_valid,private.mobile_schedule,private.mobile_inactive from public,anon,authenticated;
select cron.schedule('mobile-entrega','*/2 11-23 * * *', $job$select private.mobile_tick()$job$);
