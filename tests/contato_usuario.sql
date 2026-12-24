-- Executar em ambiente de testes com um perfil ativo e completo.
begin;
do $$
declare u uuid;
begin
 select id into strict u from public.profiles where cadastro_completo and status_conta='ativo' limit 1;
 perform set_config('request.jwt.claim.sub',u::text,true);
 set local role authenticated;
 insert into public.contato_usuario(tipo,mensagem) values ('sugestao',repeat('x',1000));
 begin insert into public.contato_usuario(tipo,mensagem) values ('erro','abc'); raise exception 'invalid category'; exception when check_violation then null; end;
 begin insert into public.contato_usuario(tipo,mensagem) values ('problema',repeat('x',1001)); raise exception 'oversize'; exception when check_violation then null; end;
 begin insert into public.contato_usuario(tipo,mensagem) values ('problema','   '); raise exception 'blank'; exception when check_violation then null; end;
 begin perform * from public.contato_usuario; raise exception 'read'; exception when insufficient_privilege then null; end;
 begin insert into public.contato_usuario(user_id,tipo,mensagem) values (u,'duvida','abc'); raise exception 'owner'; exception when insufficient_privilege then null; end;
 set local role anon;
 begin insert into public.contato_usuario(tipo,mensagem) values ('duvida','abc'); raise exception 'anon'; exception when insufficient_privilege then null; end;
end $$;
rollback;
