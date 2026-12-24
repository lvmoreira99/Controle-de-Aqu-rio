-- Executar durante a janela de entrega com um perfil de teste ativo e sem aparelhos registrados.
begin;
do $$
declare u uuid; k uuid; v jsonb; n uuid; item uuid;
begin
select id into strict u from public.profiles where status_conta='ativo' and not exists(select from private.mobile_devices where uid=profiles.id) limit 1;
perform set_config('request.jwt.claim.sub',u::text,true);
perform public.mobile_config();
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata) values(u,'sem_medicao','t','t','test:sem','{}') returning id into n;
if exists(select from private.mobile_queue where nid=n) then raise exception 'sem permissao'; end if;
perform public.mobile_config(repeat('a',50),true);
perform public.mobile_config(repeat('b',50),true);
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata) values(u,'sem_medicao','t','t','test:com',jsonb_build_object('last',now())) returning id into n;
if (select count(*) from private.mobile_queue where nid=n)<>2 then raise exception 'dois aparelhos'; end if;
update private.mobile_queue set due=now()-interval '1 minute' where nid=n;
insert into private.mobile_calls default values returning key into k;
v:=public.mobile_batch(k);
if jsonb_array_length(v)<>2 then raise exception 'lote %',jsonb_array_length(v); end if;
perform public.mobile_finish(array[(v->0->>'lease')::uuid],array[(v->1->>'lease')::uuid]);
if exists(select from private.mobile_queue where nid=n) then raise exception 'limpeza'; end if;
perform public.mobile_config(null,false,array['sem_medicao']);
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata) values(u,'sem_medicao','t','t','test:mute','{}') returning id into n;
if exists(select from private.mobile_queue where nid=n) then raise exception 'muted'; end if;
perform private.validade_item(gen_random_uuid());
end $$;
rollback;
