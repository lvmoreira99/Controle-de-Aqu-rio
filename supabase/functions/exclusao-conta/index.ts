import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { processarEmail, processarExclusao } from "./worker.js";

const origin = "https://aquario.pettricor.com.br";
const siteKey = "0x4AAAAAAG5v2Jmr2I5JANTS";
const remetente = "Controle de Aquário <contato@pettricor.com.br>";
const cors = {
  "access-control-allow-origin": origin,
  "access-control-allow-methods": "GET, POST, OPTIONS",
  "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
  "cache-control": "no-store",
  "referrer-policy": "no-referrer",
  "x-content-type-options": "nosniff"
};
const json = (body: object, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "content-type": "application/json" } });

async function lerCorpo(request: Request): Promise<Record<string, unknown>> {
  if (!request.body) throw new Error("Corpo ausente.");
  const reader = request.body.getReader();
  const partes: Uint8Array[] = [];
  let tamanho = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    tamanho += value.byteLength;
    if (tamanho > 4096) {
      await reader.cancel();
      throw new Error("Corpo excede o limite.");
    }
    partes.push(value);
  }
  const bytes = new Uint8Array(tamanho);
  let offset = 0;
  for (const parte of partes) {
    bytes.set(parte, offset);
    offset += parte.byteLength;
  }
  const objeto: unknown = JSON.parse(new TextDecoder().decode(bytes));
  if (!objeto || typeof objeto !== "object" || Array.isArray(objeto)) throw new Error("Corpo inválido.");
  return objeto as Record<string, unknown>;
}

function emailValido(email: string): boolean {
  const partes = email.split("@");
  return email.length <= 254 && partes.length === 2 && partes.every(parte => parte.length > 0) &&
    !/[\s\u0000-\u001f\u007f]/u.test(email);
}

function novoToken(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

async function verificarTurnstile(token: string, secret: string): Promise<boolean> {
  const form = new URLSearchParams({ secret, response: token });
  const response = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
    method: "POST",
    body: form,
    signal: AbortSignal.timeout(10000)
  });
  if (!response.ok) throw new Error("Falha na verificação de segurança.");
  const result = await response.json();
  return result.success === true && result.hostname === "aquario.pettricor.com.br" &&
    result.action === "exclusao_conta";
}

Deno.serve(async request => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const turnstileSecret = Deno.env.get("EXCLUSAO_TURNSTILE_SECRET");
  const resendKey = Deno.env.get("EXCLUSAO_RESEND_API_KEY");
  if (!url || !serviceKey || !turnstileSecret || !resendKey) {
    console.error("Configuração da exclusão de conta incompleta.");
    return json({ error: "Serviço indisponível." }, 503);
  }
  if (request.method === "GET") return json({ siteKey });
  if (request.method !== "POST") return json({ error: "Método inválido." }, 405);

  let body: Record<string, unknown>;
  try {
    body = await lerCorpo(request);
  } catch {
    return json({ error: "Solicitação inválida." }, 400);
  }
  const client = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  try {
    if (body.acao === "solicitar") {
      if (typeof body.email !== "string" || !emailValido(body.email.trim()) ||
          typeof body.verificacao !== "string" || body.verificacao.length > 2048 || !body.verificacao) {
        return json({ error: "Solicitação inválida." }, 400);
      }
      if (!await verificarTurnstile(body.verificacao, turnstileSecret)) {
        return json({ error: "Verificação de segurança inválida." }, 400);
      }
      const { error } = await client.rpc("ec_enfileirar_email", {
        p_email: body.email.trim(),
        p_token: novoToken()
      });
      if (error) throw new Error("Falha ao registrar solicitação.");
      return json({ status: "recebido" }, 202);
    }
    if (body.acao === "confirmar") {
      if (typeof body.token !== "string" || !/^[A-Za-z0-9_-]{43,128}$/.test(body.token)) {
        return json({ error: "Link inválido ou expirado." }, 400);
      }
      const { data, error } = await client.rpc("ec_confirmar", { p_token: body.token });
      if (error) throw new Error("Falha ao confirmar solicitação.");
      if (data !== true) return json({ error: "Link inválido ou expirado." }, 400);
      return json({ status: "pendente" }, 202);
    }
    if (body.acao === "minha_conta") {
      const authorization = request.headers.get("authorization") || "";
      if (!authorization.startsWith("Bearer ")) return json({ error: "Autenticação obrigatória." }, 401);
      const { data, error } = await client.auth.getUser(authorization.slice(7));
      if (error || !data.user) return json({ error: "Autenticação obrigatória." }, 401);
      const { error: iniciarError } = await client.rpc("ec_iniciar", { p_user_id: data.user.id });
      if (iniciarError) throw new Error("Falha ao iniciar exclusão.");
      const status = await processarExclusao(client, data.user.id);
      return json({ status }, status === "concluida" ? 200 : 202);
    }
    if (body.acao === "processar") {
      const chave = request.headers.get("x-exclusao-worker");
      if (!chave || chave.length > 128) return json({ error: "Não autorizado." }, 401);
      const { data, error } = await client.rpc("ec_validar_worker", { p_chave: chave });
      if (error || data !== true) return json({ error: "Não autorizado." }, 401);
      try {
        for (let i = 0; i < 3; i += 1) await processarEmail(client, resendKey, remetente);
      } catch {
        console.error("Falha no processamento de e-mail de exclusão.");
      }
      try {
        await processarExclusao(client);
      } catch {
        console.error("Falha no processamento de exclusão de conta.");
      }
      return json({ status: "processado" });
    }
    return json({ error: "Solicitação inválida." }, 400);
  } catch {
    console.error("Falha no serviço de exclusão de conta.");
    return json({ error: "Não foi possível processar a solicitação." }, 503);
  }
});
