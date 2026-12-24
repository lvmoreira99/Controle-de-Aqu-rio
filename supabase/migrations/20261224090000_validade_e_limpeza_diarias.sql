-- Só o item afetado no cadastro. A rotina diária cobre a virada da data.
create function private.validade_item(p_id uuid) returns integer
language plpgsql security definer set search_path='' as $$
declare hoje date := (now() at time zone 'America/Sao_Paulo')::date; total integer;
begin
 insert into public.notificacoes(user_id,tipo,titulo,mensagem,aquario_id,dedupe_key,metadata)
 select i.user_id,case when data_validade=hoje then 'item_validade_hoje' else 'item_validade_proxima' end,
 case when data_validade=hoje then 'Vence hoje — ' else 'Próximo do vencimento — ' end || i.subcategoria_item,
 format('%s%s vence em %s. Quantidade comprada: %s %s.',i.subcategoria_item,
 case when nullif(trim(i.marca),'') is null then '' else ' · '||i.marca end,
 to_char(data_validade,'DD/MM/YYYY'),quantidade_compra,unidade_medida),
 i.aquario_id,'validade:item:'||i.id||':'||data_validade||case when data_validade=hoje then ':hoje' else ':5dias' end,
 jsonb_build_object('item_id',i.id,'validade',data_validade,'lote_id',null)
 from public.itens i join public.catalogo_itens c on c.id=i.item_catalogo_id and c.user_id=i.user_id and c.tem_validade
 where (p_id is null or i.id=p_id) and quantidade_compra>0 and data_validade in (hoje,hoje+5)
 on conflict(user_id,dedupe_key) do nothing;
 get diagnostics total=row_count;
 return total;
end $$;
revoke all on function private.validade_item(uuid) from public,anon,authenticated;
create or replace function public.processar_validade_itens() returns integer
language sql security definer set search_path='' as $$ select private.validade_item(null) $$;
revoke all on function public.processar_validade_itens() from public,anon,authenticated;
create function private.validade_apos_salvar() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.data_validade in ((now() at time zone 'America/Sao_Paulo')::date,(now() at time zone 'America/Sao_Paulo')::date+5)
 then perform private.validade_item(new.id); end if;
 return null;
end $$;
revoke all on function private.validade_apos_salvar() from public,anon,authenticated;
create trigger validade_apos_salvar after insert or update on public.itens for each row execute function private.validade_apos_salvar();
select cron.alter_job(jobid,schedule:='4 3 * * *') from cron.job where jobname='aquamanager-validade-itens';
select cron.alter_job(jobid,schedule:='6 3 * * *') from cron.job where jobname='controle-aquario-expirar-notificacoes';
