-- Usar entre 08h e 19h55 de São Paulo em ambiente de teste com fila vazia.
-- Usuário e registros temporários. Nenhuma chamada ao FCM.
begin;
do $$
declare u uuid; k uuid; v jsonb; n uuid; item uuid; hoje date:=(now() at time zone 'America/Sao_Paulo')::date; a uuid; b uuid; r uuid;
begin
u:=gen_random_uuid();
insert into auth.users(id,email,raw_user_meta_data) values(u,'push-'||u||'@example.invalid','{"full_name":"Teste"}');
update public.profiles set telefone='11999999999' where id=u;
perform set_config('request.jwt.claim.sub',u::text,true);
perform public.mobile_config();
insert into public.aquarios(nome,tipo,categoria_agua,comprimento_cm,largura_cm,altura_cm,tipo_filtragem,created_at)
values('A','doce_comunitario','doce',50,40,30,'Sump',now()-interval '46 days') returning id into a;
insert into public.aquarios(nome,tipo,categoria_agua,comprimento_cm,largura_cm,altura_cm,tipo_filtragem)
values('B','doce_comunitario','doce',50,40,30,'Sump') returning id into b;
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata) values(u,'sem_medicao','t','t','test:sem','{}') returning id into n;
if exists(select from private.mobile_queue where nid=n) then raise exception 'sem permissao'; end if;
perform public.mobile_config(repeat('a',50),true);
perform public.mobile_config(repeat('b',50),true);
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata) values(u,'sem_medicao','t','t','test:com',jsonb_build_object('last',now())) returning id into n;
if (select count(*) from private.mobile_queue where nid=n)<>2 then raise exception 'dois aparelhos'; end if;
if exists(select from private.mobile_queue where nid=n and (due at time zone 'America/Sao_Paulo')::time not between '08:00' and '20:00') then raise exception 'horario'; end if;
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata)
select u,'item_validade_hoje','t','t','test:item:'||g,jsonb_build_object('item_id',gen_random_uuid(),'validade',current_date) from generate_series(1,2) g;
if (select count(distinct due) from private.mobile_queue where category='item_validade_hoje' and token=repeat('a',50))<>1 then raise exception 'agrupar'; end if;
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata) values(u,'parametro_fora_faixa','t','t','test:ph','{}') returning id into item;
if exists(select from private.mobile_queue where nid=item) then raise exception 'parametros'; end if;
update private.mobile_queue set due=now()-interval '1 minute' where nid=n;
insert into private.mobile_calls default values returning key into k;
v:=public.mobile_batch(k);
if jsonb_array_length(v)<>2 then raise exception 'lote %',jsonb_array_length(v); end if;
perform public.mobile_finish(array[(v->0->>'lease')::uuid],array[(v->1->>'lease')::uuid]);
if exists(select from private.mobile_queue where nid=n) then raise exception 'limpeza'; end if;
perform private.mobile_inactive();
perform private.mobile_inactive();
if (select count(*) from public.notificacoes where user_id=u and dedupe_key like 'sem_medicao:%')<>1 then raise exception '45 dias';end if;
insert into public.aquarios(nome,tipo,categoria_agua,comprimento_cm,largura_cm,altura_cm,tipo_filtragem,data_montagem)
values('TPA 1','doce_comunitario','doce',50,40,30,'Sump',hoje-7) returning id into a;
insert into public.aquarios(nome,tipo,categoria_agua,comprimento_cm,largura_cm,altura_cm,tipo_filtragem,data_montagem)
values('TPA 2','doce_comunitario','doce',50,40,30,'Sump',hoje-7) returning id into b;
insert into public.rotinas(tipo_rotina,titulo,data_referencia,frequencia_valor,frequencia_unidade,aquario_id) values ('recorrente','Teste',hoje,1,'diaria',a) returning id into r;
insert into public.rotinas(tipo_rotina,titulo,data_referencia,aquario_id) values ('pontual','Teste',hoje,b);
perform private.processar_notificacoes_agendadas(hoje,'rotinas',r);
if (select count(distinct bucket) from private.mobile_queue where token=repeat('a',50) and category in ('rotina_prevista','tpa'))<>4 then raise exception 'separação de tarefas e TPAs'; end if;
update public.notificacoes set read_at=now() where user_id=u and dedupe_key like 'tpa:%' and aquario_id=a;
update public.rotinas set data_referencia=hoje+1 where id=r;
update private.mobile_queue set due=now() where token=repeat('a',50);
insert into private.mobile_calls default values returning key into k;
v:=public.mobile_batch(k);
if (select count(*) from jsonb_array_elements(v) j where j->>'uid'=u::text and j->>'category' in ('rotina_prevista','tpa'))<>2 then raise exception 'cancelamento'; end if;
perform public.mobile_config(null,false,array['sem_medicao']);
insert into public.notificacoes(user_id,tipo,titulo,mensagem,dedupe_key,metadata) values(u,'sem_medicao','t','t','test:mute','{}') returning id into n;
if exists(select from private.mobile_queue where nid=n) then raise exception 'muted'; end if;
perform private.validade_item(gen_random_uuid());
end $$;
rollback;
