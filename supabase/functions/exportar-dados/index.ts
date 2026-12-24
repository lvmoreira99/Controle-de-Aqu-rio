import postgres from "npm:postgres@3.4.7";
import { collectPages, tables } from "./worker.js";

const host = "aquario.pettricor.com.br";
const headers = {
  "access-control-allow-origin": "https://" + host,
  "access-control-allow-methods": "POST, OPTIONS",
  "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
  "cache-control": "no-store"
};
const db = postgres(Deno.env.get("SUPABASE_DB_URL")!, {
  prepare: false, max: 1, idle_timeout: 5, connect_timeout: 8
});
const fail = (status: number) => Response.json({ error: status }, { headers, status });

Deno.serve(async req => {
  if (req.method === "OPTIONS") return new Response(null, { headers });
  if (req.method !== "POST" || req.headers.get("origin") !== "https://" + host) return fail(403);
  const authorization = req.headers.get("authorization");
  if (!authorization?.startsWith("Bearer ")) return fail(401);
  try {
    const { table, token } = await req.json();
    if ((table !== null && !tables.has(table)) || typeof token !== "string" ||
        !token || token.length > 2048) return fail(400);
    const verify = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
      method: "POST", signal: AbortSignal.timeout(8000),
      body: new URLSearchParams({ secret: Deno.env.get("EXCLUSAO_TURNSTILE_SECRET")!, response: token })
    });
    const check = await verify.json();
    if (!verify.ok || check.success !== true || check.hostname !== host ||
        check.action !== "exportar_dados") return fail(403);
    const auth = await fetch(Deno.env.get("SUPABASE_URL") + "/auth/v1/user", {
      headers: { authorization, apikey: Deno.env.get("SUPABASE_ANON_KEY")! },
      signal: AbortSignal.timeout(8000)
    });
    if (!auth.ok) return fail(401);
    const { id } = await auth.json();
    if (!id) return fail(401);

    // Um único snapshot para todas as páginas. A reserva é atômica entre instâncias.
    const result = await db.begin("isolation level repeatable read", async sql => {
      const reserved = await sql`insert into private.exportacao_limite as l (usuario, liberado_em)
        values (${id}, clock_timestamp() + ${table ? 10 : 60} * interval '1 second')
        on conflict (usuario) do update set liberado_em = excluded.liberado_em
        where l.liberado_em <= clock_timestamp() returning usuario`;
      if (!reserved.length) return null;
      await sql`set local role authenticated`;
      await sql`select set_config('request.jwt.claims', ${JSON.stringify({sub:id, role:"authenticated"})}, true)`;
      const data: Record<string, unknown[]> = {};
      const counts: Record<string, number> = {};
      for (const name of table ? [table] : tables.keys()) {
        const keys = tables.get(name);
        const owner = name === "profiles" ? "id" : "user_id";
        const source = sql`from public.${sql(name)} where ${sql(owner)} = ${id}`;
        const [count] = await sql`select count(*)::int as total ${source}`;
        counts[name] = count.total;
        data[name] = await collectPages(keys, count.total, (offset: number, limit: number) =>
          sql`select row_to_json(t) as item from (select * ${source}
            order by ${keys.length === 2 ? sql`${sql(keys[0])}, ${sql(keys[1])}` : sql(keys[0])} limit ${limit} offset ${offset}) t`.then(rows => rows.map(r => r.item)));
      }
      return { data, counts, owner: id };
    });
    return result ? Response.json(result, { headers }) : fail(429);
  } catch (error) {
    if (error instanceof postgres.PostgresError && error.code === "40001") return fail(429);
    console.error("Falha na exportação", error instanceof Error ? error.name : "erro");
    return fail(500);
  }
});
