-- Executar em ambiente de teste com as filas vazias. O rollback impede o envio pelo pg_net.
BEGIN;
DO $t$
declare
 n bigint; uid uuid; dest text; tok text; item jsonb; job jsonb; pedido uuid;
begin
if exists(select from private.exclusao_emails where not finalizado and proxima_tentativa<=now()) then raise exception 'fila ocupada'; end if;
select count(*) into n from net.http_request_queue;
 perform private.exclusao_recuperar();
 if (select count(*) from net.http_request_queue) <> n then raise exception 'fila vazia'; end if;
for i in 1..2 loop
 uid:=gen_random_uuid(); dest:=uid::text||'@example.invalid';tok:=encode(extensions.gen_random_bytes(32),'hex');
 insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(uid,dest,now(),'{}','{}');
 if i=1 then
   perform public.ec_enfileirar_email(dest,tok);
   item:=public.ec_obter_email();
   if item->>'tipo' is distinct from 'enviar' or item->>'token' is distinct from tok then raise exception 'pedido';end if;
   if not public.ec_confirmar(tok) then raise exception 'confirmacao';end if;
 else
   perform public.ec_iniciar(uid);
 end if;
 if i=1 then n:=n+2; end if;
 if (select count(*) from net.http_request_queue) <> n then raise exception 'disparo de exclusão'; end if;
 job:=public.ec_obter_trabalho(uid);
 perform private.exclusao_recuperar();
 if (select count(*) from net.http_request_queue) <> n then raise exception 'reserva ativa'; end if;
 if public.ec_obter_email() is not null then raise exception 'prematuro';end if;
 perform public.ec_finalizar(uid,(job->>'lease')::uuid);
 n:=n+1;
 if (select count(*) from net.http_request_queue) <> n then raise exception 'recibo imediato'; end if;
 if exists(select from auth.users where id=uid) then raise exception 'conta';end if;
 item:=public.ec_obter_email();
 if item->>'tipo' is distinct from 'conclusao' or item->>'email' is distinct from dest or item ? 'token' then raise exception 'recibo'; end if;
 pedido:=(item->>'id')::uuid;
 perform public.ec_resultado_email(pedido,(item->>'lease')::uuid,false);
 if public.ec_obter_email() is not null then raise exception 'intervalo';end if;
 perform private.exclusao_recuperar();
 if (select count(*) from net.http_request_queue) <> n then raise exception 'ainda não disponível'; end if;
 update private.exclusao_emails set proxima_tentativa=now() where id=pedido;
 perform private.exclusao_recuperar();
 n:=n+1;
 if (select count(*) from net.http_request_queue) <> n then raise exception 'recuperação'; end if;
 item:=public.ec_obter_email();
 if (item->>'id')::uuid is distinct from pedido then raise exception 'reenvio';end if;
 perform public.ec_resultado_email(pedido,(item->>'lease')::uuid,true);
 if exists(select from private.exclusao_emails where id=pedido and (email_cifrado is not null or not finalizado)) then raise exception 'limpeza';end if;
end loop;
end $t$;
SELECT true AS ok;
ROLLBACK;
