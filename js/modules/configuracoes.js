import { confirmAction } from "./confirm.js";
import { createPasswordVerificationClient, supabase } from "../supabaseClient.js";
import { modal, run, state, toast } from "../app.js";
import { aquariumOptions, brl, dateBR, esc, fetchWaterParameters, localDate } from "./shared.js";

const APP_VERSION = "1.0.4 (v95)";

const contactTypes = new Map([
  ["problema", "Relatar um problema"],
  ["sugestao", "Enviar uma sugestão"],
  ["duvida", "Tirar uma dúvida"],
  ["solicitacao", "Fazer uma solicitação"],
  ["reclamacao", "Registrar uma reclamação"]
]);

function openContact() {
  const owner = state.user.id;
  const dialog = modal("Fale conosco", `
    <form id="contact-form" class="auth-form">
      <label class="field"><span>Motivo do contato</span>
        <select name="tipo" required>
          <option value="" disabled selected>Escolha uma opção</option>
          ${Array.from(contactTypes, ([key, label]) => `<option value="${key}">${label}</option>`).join("")}
        </select>
      </label>
      <label class="field"><span>Mensagem</span>
        <textarea name="mensagem" rows="5" required maxlength="1000" aria-describedby="contact-help contact-count"
          placeholder="Conte o que aconteceu ou o que podemos melhorar."></textarea>
      </label>
      <div class="muted"><span id="contact-count">0 / 1000</span> caracteres</div>
      <p id="contact-help" class="muted">A mensagem ficará vinculada à sua conta. Não inclua senhas ou dados sensíveis.</p>
      <p role="alert" hidden></p>
      <div class="form-actions">
        <button type="button" class="btn" data-close>Cancelar</button>
        <button class="btn primary" type="submit">Enviar mensagem</button>
      </div>
    </form>`);
  const form = dialog.querySelector("#contact-form");
  const { tipo, mensagem } = form.elements;
  const button = form.querySelector('[type="submit"]');
  const status = form.querySelector('[role="alert"]');
  tipo.focus();
  mensagem.oninput = () => {
    form.querySelector("#contact-count").textContent = mensagem.value.length + " / 1000";
    mensagem.setCustomValidity(mensagem.value.trim() ? "" : "Escreva uma mensagem.");
  };
  form.onsubmit = async event => {
    event.preventDefault();
    if (button.disabled) return;
    const values = { tipo: tipo.value, mensagem: mensagem.value.trim() };
    status.hidden = false;
    if (!contactTypes.has(values.tipo) || !values.mensagem || mensagem.value.length > 1000) {
      status.textContent = "Escolha um motivo e escreva uma mensagem de até 1000 caracteres.";
      return;
    }
    if (owner !== state.user?.id) {
      status.textContent = "Sua sessão mudou. Abra o formulário novamente.";
      return;
    }
    status.hidden = true;
    button.disabled = tipo.disabled = mensagem.disabled = true;
    button.textContent = "Enviando…";
    try {
      const { error } = await supabase.from("contato_usuario").insert(values);
      if (error) throw error;
      dialog.remove();
      toast("Mensagem enviada. Obrigado pelo contato!");
    } catch {
      status.textContent = "Não foi possível confirmar o envio. Verifique a conexão e tente novamente.";
      status.hidden = false;
      button.disabled = tipo.disabled = mensagem.disabled = false;
      button.textContent = "Enviar mensagem";
    }
  };
}

let exportBusy = false;
let verificationScript;
function loadVerification() {
  if (window.turnstile) return Promise.resolve();
  return verificationScript ??= new Promise((resolve, reject) => {
    const script = document.createElement("script");
    const timer = setTimeout(fail, 15000);
    function fail() {
      clearTimeout(timer);
      script.remove();
      verificationScript = null;
      reject(new Error("Turnstile indisponível"));
    }
    script.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
    script.onerror = fail;
    script.onload = () => {
      clearTimeout(timer);
      if (window.turnstile) resolve();
      else fail();
    };
    document.head.append(script);
  });
}

const tables = [
  "profiles",
  "user_settings",
  "aquarios",
  "aquario_galeria",
  "fauna",
  "fauna_movimentacoes_log",
  "fauna_grupos",
  "fauna_saldos",
  "fauna_entradas",
  "fauna_movimentos",
  "itens",
  "itens_energia_aquarios",
  "faixas_ideais_parametros",
  "parametros_agua",
  "rotinas",
  "rotinas_historico_execucoes",
  "custos_manutencao",
  "notificacoes"
];

export async function renderConfiguracoes() {
  const root = document.querySelector("#view");
  const [profileResult, settingsResult] = await Promise.all([
    supabase.from("profiles").select("*").eq("id", state.user.id).single(),
    supabase.from("user_settings").select("*").eq("user_id", state.user.id).maybeSingle()
  ]);
  if (profileResult.error) throw profileResult.error;
  if (settingsResult.error) throw settingsResult.error;
  const profile = profileResult.data;
  const settings = settingsResult.data || { tarifa_kwh: 0.9, moeda: "BRL" };
  const maskPhone = input => {
    const digits = input.value.replace(/\D/g, "").slice(0, 11);
    if (digits.length <= 2) {
      input.value = digits ? `(${digits}` : "";
    } else {
      const number = digits.slice(2);
      input.value = number.length > 4
        ? `(${digits.slice(0, 2)}) ${number.slice(0, -4)}-${number.slice(-4)}`
        : `(${digits.slice(0, 2)}) ${number}`;
    }
  };

  root.innerHTML = `<div class="pagehead"><div><div class="eyebrow">PREFERÊNCIAS E DADOS</div><h1>Minha Conta</h1>
    <p class="muted">Gerencie seu perfil, tarifa de energia, exportações e privacidade.</p></div></div>
    <div class="account-settings">
      <div class="account-group">
        <h2>Perfil e preferências</h2>
        <section class="card section-card"><h3>Perfil</h3><form id="profile-form" class="formgrid">
          <label class="field"><span>Nome</span><input name="nome" required maxlength="120" value="${esc(profile.nome)}"></label>
          <label class="field"><span>E-mail</span><input type="email" value="${esc(profile.email)}" readonly></label>
          <label class="field"><span>Telefone</span><input name="telefone" type="tel" required maxlength="18" value="${esc(profile.telefone || "")}"></label>
          <div class="field field-wide form-actions"><button class="btn primary" type="submit">Salvar perfil</button></div>
        </form></section>
        ${globalThis.mobilePush ? '<button type="button" class="card section-card mobile-settings" id="mobile-settings">Notificações <i class="fa-solid fa-chevron-right" aria-hidden="true"></i></button>' : ""}
        <section class="card section-card"><h3>Aparência</h3>
          <label class="field"><span>Tema neste dispositivo</span>
            <select id="theme-mode"><option value="system">Seguir o sistema</option><option value="light">Claro</option><option value="dark">Escuro</option></select>
          </label></section>
        <section class="card section-card"><h3>Tarifa de energia</h3><form id="tariff-form" class="tariff-form">
          <label class="field"><span>Valor por kWh (R$)</span><input name="tarifa_kwh" type="number" min="0" step="0.0001" required value="${esc(settings.tarifa_kwh)}"></label>
          <button class="btn primary" type="submit">Salvar tarifa</button>
        </form><p class="muted">Usada para estimar o custo mensal dos equipamentos cadastrados.</p></section>
      </div>
      <div class="account-group">
        <h2>Segurança e dados</h2>
        <section class="card section-card"><h3>Senha de acesso</h3>
          <p class="muted">Use seu e-mail e sua senha para entrar, inclusive se você também usa o Google.</p>
          <button class="btn" id="password-action" type="button" disabled>Verificando senha...</button>
          <p class="muted" id="password-status" role="status"></p></section>
        <section class="card section-card"><h3>Backup e relatórios</h3><p class="muted">Os arquivos incluem apenas dados que sua conta tem permissão para consultar.</p>
          <div class="toolbar"><button class="btn" id="backup-json">Exportar backup JSON</button>
          <button class="btn" id="backup-csv">Exportar CSV</button><button class="btn" id="technical-sheet">Gerar ficha técnica / PDF</button></div></section>
        <section class="card section-card"><h3>Ajuda e sugestões</h3>
          <p class="muted">Relate um problema, tire uma dúvida ou sugira uma melhoria. <a class="auth-link" href="/fale-conosco" target="_blank" rel="noopener">Como enviar uma mensagem</a></p>
          <button class="btn" type="button" id="contact-action"><i class="fa-solid fa-envelope" aria-hidden="true"></i> Fale conosco</button></section>
        <section class="card section-card"><h3>Privacidade e termos</h3>
          <div class="toolbar">
            <a class="btn" href="/politica-de-privacidade" target="_blank" rel="noopener">Política de Privacidade</a>
            <a class="btn" href="/termos-de-servico" target="_blank" rel="noopener">Termos de Serviço</a>
          </div></section>
      </div>
      <section class="card dangerzone section-card"><h3>Exclusão da conta</h3><p class="muted">A exclusão remove permanentemente sua conta e os dados associados. Esta ação não pode ser desfeita.</p>
        <button class="btn danger" id="delete-account">Excluir minha conta e dados</button></section>
      <footer>Versão do app · ${APP_VERSION}</footer>
    </div>`;

  root.querySelector("#contact-action")?.addEventListener("click", openContact);
  const theme = root.querySelector("#theme-mode");
  if (theme) theme.value = document.documentElement?.dataset.preference || "system";
  const phoneInput = root.querySelector('[name="telefone"]');
  phoneInput.addEventListener("input", () => maskPhone(phoneInput));
  maskPhone(phoneInput);

  const initializePassword = async () => {
    const passwordButton = root.querySelector("#password-action");
    const passwordStatus = root.querySelector("#password-status");
    let result;
    try {
      result = await supabase.rpc("minha_conta_tem_senha");
      if (result.error) throw result.error;
      if (typeof result.data !== "boolean") throw new Error("Resposta inválida ao verificar a senha.");
    } catch (error) {
      console.error("Não foi possível verificar a senha da conta:", error);
      passwordButton.disabled = true;
      passwordButton.textContent = "Senha indisponível";
      passwordStatus.textContent = "Não foi possível verificar a senha. Tente novamente mais tarde.";
      return;
    }
    const hasPassword = result.data;
    passwordButton.disabled = false;
    passwordButton.textContent = hasPassword ? "Trocar senha" : "Cadastrar senha";
    passwordButton.addEventListener("click", () => {
      const passwordModal = modal(hasPassword ? "Trocar senha" : "Cadastrar senha", `
        <form id="password-form">
          ${hasPassword ? `<label class="field"><span>Senha atual</span><input name="senha_atual" type="password" autocomplete="current-password" required></label>` : ""}
          <label class="field"><span>Nova senha</span><input name="nova_senha" type="password" autocomplete="new-password" minlength="6" required></label>
          <label class="field"><span>Confirmar nova senha</span><input name="confirmar_senha" type="password" autocomplete="new-password" minlength="6" required></label>
          <div class="form-actions"><button class="btn primary" type="submit">${hasPassword ? "Trocar senha" : "Cadastrar senha"}</button></div>
        </form>`);
      const form = passwordModal.querySelector("#password-form");
      form.addEventListener("submit", event => {
        event.preventDefault();
        const submit = form.querySelector('button[type="submit"]');
        submit.disabled = true;
        return run(async () => {
          const values = new FormData(form);
          const currentPassword = String(values.get("senha_atual") || "");
          const newPassword = String(values.get("nova_senha") || "");
          if (newPassword.length < 6) throw new Error("A nova senha deve ter pelo menos 6 caracteres.");
          if (newPassword !== values.get("confirmar_senha")) throw new Error("As novas senhas não coincidem.");
          const { data: currentStatus, error: statusError } = await supabase.rpc("minha_conta_tem_senha");
          if (statusError) throw statusError;
          if (typeof currentStatus !== "boolean" || currentStatus !== hasPassword) {
            throw new Error("A situação da senha mudou. Reabra Minha Conta para continuar.");
          }
          if (hasPassword) {
            if (!currentPassword) throw new Error("Informe a senha atual.");
            const verificationClient = createPasswordVerificationClient();
            const { data, error } = await verificationClient.auth.signInWithPassword({
              email: state.user.email, password: currentPassword
            });
            if (error?.code === "invalid_credentials") throw new Error("Senha atual incorreta.");
            if (error) throw error;
            const { error: signOutError } = await verificationClient.auth.signOut({ scope: "local" });
            if (signOutError) throw signOutError;
            if (data.user?.id !== state.user.id) throw new Error("Não foi possível confirmar a conta.");
          }
          const attributes = hasPassword
            ? { password: newPassword, current_password: currentPassword }
            : { password: newPassword };
          const { error } = await supabase.auth.updateUser(attributes);
          if (error) throw error;
          passwordModal.remove();
          toast(hasPassword ? "Senha alterada." : "Senha cadastrada.");
          if (!hasPassword) await renderConfiguracoes();
        }).catch(() => {}).finally(() => { submit.disabled = false; });
      });
    });
  };

  if (globalThis.mobilePush) root.querySelector("#mobile-settings").onclick = globalThis.mobilePush.settings;
  root.querySelector("#profile-form").onsubmit = event => {
    event.preventDefault();
    return run(async () => {
      const formData = new FormData(event.currentTarget);
      const payload = {
        nome: String(formData.get("nome") || "").trim(),
        telefone: String(formData.get("telefone") || "").trim()
      };
      if (!payload.nome || !payload.telefone) throw new Error("Preencha nome e telefone.");
      const phoneDigits = payload.telefone.replace(/\D/g, "");
      if (phoneDigits.length < 10 || phoneDigits.length > 11) {
        throw new Error("Informe um telefone brasileiro válido com DDD.");
      }
      const { error } = await supabase.from("profiles").update(payload).eq("id", state.user.id);
      if (error) throw error;
      state.profile = { ...profile, ...payload };
      toast("Perfil atualizado.");
    });
  };

  root.querySelector("#tariff-form").onsubmit = event => {
    event.preventDefault();
    return run(async () => {
      const value = Number(new FormData(event.currentTarget).get("tarifa_kwh"));
      if (!Number.isFinite(value) || value < 0) throw new Error("Informe uma tarifa válida.");
      const { error } = await supabase.from("user_settings").upsert({
        user_id: state.user.id,
        tarifa_kwh: value,
        moeda: settings.moeda || "BRL"
      }, { onConflict: "user_id" });
      if (error) throw error;
      toast("Tarifa atualizada.");
    });
  };

  const download = (filename, contents, type) => {
    const url = URL.createObjectURL(new Blob([contents], { type }));
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = filename;
    document.body.append(anchor);
    anchor.click();
    anchor.remove();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
  };

  const owner = state.user.id;
  const jsonButton = root.querySelector("#backup-json");
  const csvButton = root.querySelector("#backup-csv");

  function requestExport(table = null) {
    if (exportBusy || (table !== null && !tables.includes(table))) return;
    const dialog = modal(table ? "Exportar " + table : "Exportar backup JSON", `
      <p class="muted" role="status">Iniciando verificação de segurança…</p>
      <div data-verification></div>
      <button class="btn primary" data-download disabled>Baixar ${table ? "CSV" : "JSON"}</button>`);
    const status = dialog.querySelector("[role=status]");
    const submit = dialog.querySelector("[data-download]");
    let widget;
    let token;
    let running = false;
    const observer = new MutationObserver(() => {
      if (dialog.isConnected) return;
      observer.disconnect();
      if (widget != null) window.turnstile.remove(widget);
    });
    observer.observe(document.body, { childList: true });
    function unavailable() {
      token = null;
      submit.disabled = true;
      if (!running) status.textContent = "Verificação indisponível ou expirada. Feche e tente novamente.";
    }
    loadVerification().then(() => {
      if (!dialog.isConnected) return;
      status.textContent = "Conclua a verificação de segurança.";
      widget = window.turnstile.render(dialog.querySelector("[data-verification]"), {
        sitekey: "0x4AAAAAAG5v2Jmr2I5JANTS", action: "exportar_dados", size: "flexible",
        callback(value) {
          if (running || !dialog.isConnected) return;
          token = value;
          submit.disabled = !value;
          status.textContent = "Verificação concluída.";
        },
        "error-callback": unavailable, "expired-callback": unavailable, "timeout-callback": unavailable
      });
    }).catch(unavailable);

    submit.onclick = async () => {
      if (!token || running || exportBusy || state.user?.id !== owner) return;
      running = exportBusy = submit.disabled = jsonButton.disabled = csvButton.disabled = true;
      status.textContent = "Preparando e conferindo os registros…";
      try {
        const { data: result, error } = await supabase.functions.invoke("exportar-dados", {
          body: { table, token }
        });
        if (error) {
          status.textContent = ({
            429: "Aguarde até um minuto antes de exportar novamente.",
            401: "Entre novamente na sua conta.",
            403: "A verificação de segurança falhou."
          })[error.context?.status] || "Não foi possível gerar o arquivo.";
          return;
        }
        if (!dialog.isConnected || state.user?.id !== owner) return;
        if (result?.owner !== owner || (table ? [table] : tables).some(name =>
          !Array.isArray(result.data?.[name]) || result.data[name].length !== result.counts?.[name])) {
          throw new Error("Exportação incompleta");
        }
        if (table) {
          const rows = result.data[table];
          if (!rows.length) {
            status.textContent = "Essa tabela não possui registros.";
            return;
          }
          saveCsv(table, rows);
        } else {
          download(`controle-de-aquario-backup-${localDate()}.json`, JSON.stringify(result.data, null, 2), "application/json");
          toast("Backup JSON exportado.");
        }
        dialog.remove();
      } catch {
        status.textContent = "Falha ao conferir a exportação. Nenhum arquivo foi baixado.";
      } finally {
        token = null;
        exportBusy = jsonButton.disabled = csvButton.disabled = false;
        if (dialog.isConnected) submit.textContent = "Feche para tentar novamente";
      }
    };
  }

  jsonButton.onclick = () => requestExport();
  csvButton.onclick = () => {
    const list = modal("Exportar planilhas CSV", `<p class="muted">Selecione uma tabela para baixar em CSV para Excel.</p>
      <div class="csv-export-list">${tables.map(table =>
        `<button class="btn" data-csv-table="${table}">${table}</button>`).join("")}</div>`);
    list.querySelectorAll("[data-csv-table]").forEach(button => {
      button.onclick = () => requestExport(button.dataset.csvTable);
    });
  };

  function saveCsv(table, rows) {
    const quote = value => `"${String(value ?? "").replace(/"/g, '""')}"`;
    const columns = Object.keys(rows[0]);
    const csv = `\ufeff${[columns.map(quote).join(";"), ...rows.map(row => columns.map(key => {
      const value = row[key];
      return quote(value && typeof value === "object" ? JSON.stringify(value) : value);
    }).join(";"))].join("\r\n")}`;
    download(`controle-de-aquario-${table}-${localDate()}.csv`, csv, "text/csv;charset=utf-8");
    toast(`CSV de ${table} exportado.`);
  }

  root.querySelector("#technical-sheet").onclick = () => run(async () => {
    const reportWindow = window.open("", "_blank");
    if (!reportWindow) throw new Error("O navegador bloqueou a ficha. Permita janelas pop-up e tente novamente.");
    let reportData;
    try {
      reportData = await Promise.all([
        aquariumOptions(),
        supabase.from("fauna_saldos").select("aquario_id,quantidade,grupo_id"),
        supabase.from("fauna_grupos").select("id,nome_popular,categoria_fauna"),
        supabase.from("itens").select("*,catalogo_itens(usa_energia)").order("subcategoria_item"),
        supabase.from("itens_energia_aquarios").select("item_id,posicao,aquario_id"),
        supabase.from("parametros_agua").select("*").order("data_hora", { ascending: false }),
        supabase.from("rotinas").select("titulo,aquario_id,tipo_rotina,data_referencia,frequencia_valor,frequencia_unidade")
          .eq("status", "pendente").neq("tipo_rotina", "tpa").order("data_referencia"),
        supabase.from("custos_manutencao").select("*").order("data_custo", { ascending: false }),
        fetchWaterParameters()
      ]);
    } catch (error) {
      reportWindow.close();
      throw error;
    }
    const [aquariums, faunaResult, faunaGroupsResult, itemsResult, allocationsResult, measurementsResult, routinesResult, costsResult, catalog] = reportData;
    for (const result of [faunaResult, faunaGroupsResult, itemsResult, allocationsResult, measurementsResult, routinesResult, costsResult]) {
      if (result.error) {
        reportWindow.close();
        throw result.error;
      }
    }
    const aquariumById = new Map(aquariums.map(item => [item.id, item]));
    const parameterLabels = new Map(catalog.map(parameter => [parameter.chave, parameter.nome]));
    const faunaById = new Map((faunaGroupsResult.data || []).map(item => [item.id, item]));
    const cell = value => `<td>${esc(value ?? "—")}</td>`;
    const itemById = new Map((itemsResult.data || []).map(item => [item.id, item]));
    const reportItems = (itemsResult.data || []).filter(item => !item.catalogo_itens?.usa_energia)
      .map(item => ({ ...item, quantidade: item.quantidade_compra }));
    for (const allocation of allocationsResult.data || []) {
      const item = itemById.get(allocation.item_id);
      if (item?.catalogo_itens?.usa_energia) {
        reportItems.push({ ...item, aquario_id: allocation.aquario_id, quantidade: 1, posicao: allocation.posicao });
      }
    }
    const aquariumCards = aquariums.map(aquarium => {
      const measurements = (measurementsResult.data || []).find(row => row.aquario_id === aquarium.id);
      return `<section><h2>${esc(aquarium.nome)}</h2><p>${esc(aquarium.categoria_agua)} · ${esc(aquarium.status)} · ${Number(aquarium.litragem_bruta || 0)} L · ${brl(aquarium.custo_aquisicao)}</p>
        <p>Dimensões: ${aquarium.comprimento_cm} × ${aquarium.largura_cm} × ${aquarium.altura_cm} cm · Filtragem: ${esc(aquarium.tipo_filtragem)} · Montagem: ${dateBR(aquarium.data_montagem)}</p>
        <p>Última medição: ${measurements ? new Date(measurements.data_hora).toLocaleString("pt-BR") : "Sem medições"} · ${esc(parameterLabels.get("temperatura"))}: ${measurements?.temperatura ?? "—"} · ${esc(parameterLabels.get("ph"))}: ${measurements?.ph ?? "—"}</p>
        <h3>Fauna</h3><table><thead><tr><th>Nome</th><th>Categoria</th><th>Quantidade ativa</th></tr></thead><tbody>
        ${(faunaResult.data || []).filter(row => row.aquario_id === aquarium.id && Number(row.quantidade) > 0).map(row => `<tr>${cell(faunaById.get(row.grupo_id)?.nome_popular)}${cell(faunaById.get(row.grupo_id)?.categoria_fauna)}${cell(row.quantidade)}</tr>`).join("") || `<tr><td colspan="3">Sem registros.</td></tr>`}</tbody></table>
        <h3>Itens</h3><table><thead><tr><th>Item</th><th>Grupo</th><th>Quantidade</th><th>Potência</th></tr></thead><tbody>
        ${reportItems.filter(row => row.aquario_id === aquarium.id).map(row => `<tr>${cell(row.posicao != null ? `${row.subcategoria_item} · ${row.posicao}` : row.subcategoria_item)}${cell(row.grupo_item)}${cell(row.quantidade)}${cell(`${row.potencia_watts || 0} W`)}</tr>`).join("") || `<tr><td colspan="4">Sem itens vinculados.</td></tr>`}</tbody></table>
      </section>`;
    }).join("");
    const standaloneItems = reportItems.filter(row => !row.aquario_id);
    const frequencyLabels = { diaria: "dia", semanal: "semana", mensal: "mês", anual: "ano" };
    const routineRows = (routinesResult.data || []).map(row => {
      const frequency = row.tipo_rotina === "recorrente"
        ? `A cada ${Number(row.frequencia_valor)} ${frequencyLabels[row.frequencia_unidade] || "período(s)"}`
        : "Pontual";
      return `<tr>${cell(row.titulo)}${cell(aquariumById.get(row.aquario_id)?.nome || "Geral / Todos os Aquários")}${cell(dateBR(row.data_referencia))}${cell(frequency)}</tr>`;
    }).join("");
    const expenseRows = (costsResult.data || []).map(row =>
      `<tr>${cell(dateBR(row.data_custo))}${cell(row.descricao)}${cell(aquariumById.get(row.aquario_id)?.nome || "—")}${cell(brl(row.valor))}</tr>`).join("");
    reportWindow.document.write(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Ficha técnica — Controle de Aquário</title>
      <style>body{font:14px Arial,sans-serif;color:#17212b;margin:32px}h1,h2{color:#075b70}section{page-break-inside:avoid;border-bottom:1px solid #bbb;padding:10px 0 22px}table{width:100%;border-collapse:collapse;margin-bottom:15px}th,td{border:1px solid #bbb;padding:7px;text-align:left}th{background:#e8f4f6}.actions{position:fixed;right:20px;top:15px}@media print{.actions{display:none}body{margin:12mm}}</style></head>
      <body><button class="actions" onclick="window.print()">Imprimir / Salvar em PDF</button>
      <h1>Controle de Aquário — Ficha técnica</h1><p>${esc(profile.nome)} · ${esc(profile.email)} · Gerada em ${new Date().toLocaleString("pt-BR")}</p>
      ${aquariumCards || "<p>Nenhum aquário cadastrado.</p>"}
      ${standaloneItems.length ? `<section><h2>Itens sem aquário vinculado</h2><table><thead><tr><th>Item</th><th>Grupo</th><th>Quantidade</th></tr></thead><tbody>
      ${standaloneItems.map(row => `<tr>${cell(row.posicao != null ? `${row.subcategoria_item} · ${row.posicao}` : row.subcategoria_item)}${cell(row.grupo_item)}${cell(row.quantidade)}</tr>`).join("")}</tbody></table></section>` : ""}
      <section><h2>Tarefas pendentes</h2><table><thead><tr><th>Tarefa</th><th>Aquário</th><th>Data</th><th>Frequência</th></tr></thead><tbody>${routineRows || `<tr><td colspan="4">Sem tarefas pendentes.</td></tr>`}</tbody></table></section>
      <section><h2>Despesas registradas</h2><table><thead><tr><th>Data</th><th>Descrição</th><th>Aquário</th><th>Valor</th></tr></thead><tbody>${expenseRows || `<tr><td colspan="4">Sem despesas.</td></tr>`}</tbody></table></section>
      </body></html>`);
    reportWindow.document.close();
    toast("Ficha técnica gerada.");
  });

  root.querySelector("#delete-account").onclick = () => run(async () => {
    if (!await confirmAction("Confirma a exclusão PERMANENTE da sua conta e de todos os dados?")) return;
    if (prompt('Para confirmar, digite "EXCLUIR".') !== "EXCLUIR") return;
    const { data, error } = await supabase.functions.invoke("exclusao-conta", { body: { acao: "minha_conta" } });
    if (error) throw new Error("Não foi possível concluir a exclusão. Se iniciada, ela será retomada automaticamente.");
    if (data?.status === "pendente") {
      toast("A exclusão está em andamento e será retomada automaticamente se necessário.");
      return;
    }
    if (data?.status !== "concluida") throw new Error("Não foi possível confirmar o resultado da exclusão.");
    await globalThis.mobilePush?.logout();
    const { error: signOutError } = await supabase.auth.signOut({ scope: "local" });
    if (signOutError) throw signOutError;
    window.location.reload();
  });
  await initializePassword();
}
