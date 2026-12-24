import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import vm from "node:vm";

const cardsSource = await readFile(new URL("../js/modules/cards.js", import.meta.url), "utf8");

async function loadModule(path, imports, globals = {}, extraExports = "") {
  const context = vm.createContext({ console, ...globals });
  const source = (await readFile(new URL(path, import.meta.url), "utf8")) + extraExports;
  const module = new vm.SourceTextModule(source, { context });
  await module.link(specifier => {
    if (specifier === "./cards.js") return new vm.SourceTextModule(cardsSource, { context });
    const values = specifier === "./confirm.js" ? { confirmAction: globals.confirm || globals.window?.confirm } : imports[specifier];
    if (!values) throw new Error(`Dependência não simulada: ${specifier}`);
    return new vm.SyntheticModule(Object.keys(values), function () {
      for (const [key, value] of Object.entries(values)) this.setExport(key, value);
    }, { context });
  });
  await module.evaluate();
  return module.namespace;
}

function fakeElement() {
  return {
    innerHTML: "",
    textContent: "",
    disabled: false,
    addEventListener() {},
    insertAdjacentHTML(_position, html) { this.innerHTML += html; }
  };
}

test("módulos alterados possuem sintaxe válida", async () => {
  for (const path of [
    "../js/app.js", "../js/modules/auth.js", "../js/modules/shared.js", "../js/modules/aquarios.js",
    "../js/modules/fauna.js", "../js/modules/itens.js", "../js/modules/parametros.js", "../js/modules/financeiro.js",
    "../js/modules/rotinas.js", "../js/modules/configuracoes.js",
    "../js/modules/notificacoes.js"
  ]) {
    const source = await readFile(new URL(path, import.meta.url), "utf8");
    new vm.SourceTextModule(source);
  }
  new vm.Script(await readFile(new URL("../sw.js", import.meta.url), "utf8"));
});

test("favicon aponta para a logo e está incluído no cache offline", async () => {
  const html = await readFile(new URL("../index.html", import.meta.url), "utf8");
  const logo = await readFile(new URL("../icons/logo.svg", import.meta.url), "utf8");
  const serviceWorker = await readFile(new URL("../sw.js", import.meta.url), "utf8");
  assert.match(html, /<link rel="icon" type="image\/svg\+xml" href="\.\/icons\/logo\.svg">/);
  assert.match(logo, /<svg\b[\s\S]*<path\b/);
  assert.match(serviceWorker, /["']\.\/icons\/logo\.svg["']/);
});

async function loadDeletionPage({ hash = "", responses = [] } = {}) {
  const elements = {};
  for (const id of ["request-form", "confirm-form", "request-button", "confirm-button", "message", "email"]) {
    elements[id] = {
      hidden: id === "confirm-form",
      disabled: id === "request-button",
      value: "",
      textContent: "",
      addEventListener(name, callback) { this[name] = callback; },
      reportValidity() { return true; }
    };
  }
  elements["page-title"] = { closest: () => ({ classList: { add() {} } }), focus() { this.focused = true; } };
  const calls = [];
  const turnstile = {
    render(_target, options) { options.callback(); return "widget"; },
    getResponse() { return "verificacao"; },
    reset() { elements["request-button"].disabled = true; }
  };
  const document = {
    querySelector(selector) { return elements[selector.slice(1)]; },
    createElement() { return {}; },
    head: { append(script) { script.onload(); } }
  };
  const history = { replaceState(_state, _title, url) { this.url = url; } };
  await loadModule("../js/excluir-conta.js", {}, {
    document, history, location: { hash, pathname: "/excluir-conta", search: "" },
    URLSearchParams, window: { turnstile },
    async fetch(_url, options) {
      calls.push(options);
      return responses.shift() || { ok: true, async json() { return { siteKey: "chave-publica" }; } };
    }
  });
  return { elements, calls, history };
}

test("solicitação pública exibe resposta genérica e trata indisponibilidade", async () => {
  const page = await loadDeletionPage();
  page.elements.email.value = "pessoa@example.com";
  await page.elements["request-form"].submit({ preventDefault() {} });
  assert.equal(page.elements["request-form"].hidden, true);
  assert.equal(page.elements["page-title"].textContent, "Solicitação de exclusão recebida");
  assert.equal(page.elements["page-title"].focused, true);
  assert.equal(page.elements.message.textContent, "Se houver uma conta associada ao endereço de e-mail informado, você receberá as instruções para confirmar a exclusão. Lembre-se de que essa é uma ação definitiva e não poderá ser desfeita.");
  assert.equal(JSON.parse(page.calls[1].body).acao, "solicitar");

  const unavailable = await loadDeletionPage({ responses: [{ ok: false }] });
  assert.equal(unavailable.elements["request-button"].disabled, true);
  assert.match(unavailable.elements.message.textContent, /indisponível/);
});

test("link de exclusão não executa operação antes da confirmação explícita", async () => {
  const token = "a".repeat(43);
  const page = await loadDeletionPage({ hash: `#token=${token}` });
  assert.equal(page.history.url, "/excluir-conta");
  assert.equal(page.calls.length, 0);
  await page.elements["confirm-form"].submit({ preventDefault() {} });
  assert.equal(JSON.parse(page.calls[0].body).token, token);
  assert.match(page.elements.message.textContent, /será processada/);

  const invalid = await loadDeletionPage({ hash: "#token=inválido" });
  assert.equal(invalid.elements["confirm-button"].disabled, true);
  assert.equal(invalid.calls.length, 0);
});

test("exclusão central remove arquivos antes da conta e não finaliza após falha", async () => {
  const worker = await loadModule("../supabase/functions/exclusao-conta/worker.js", {});
  const id = "usuario";
  const calls = [];
  let arquivos = [{ nome: `${id}/aquarios/a.jpg` }, { nome: `${id}/fauna/b.jpg` }];
  const client = {
    async rpc(name) {
      calls.push(name);
      if (name === "ec_obter_trabalho") return { data: { user_id: id, lease: "reserva" }, error: null };
      if (name === "ec_listar_arquivos") return { data: arquivos, error: null };
      return { data: null, error: null };
    },
    storage: { from(bucket) {
      assert.equal(bucket, "aquamanager-media");
      return { async remove(paths) { calls.push("remove"); assert.equal(paths.length, 2); arquivos = []; return { error: null }; } };
    } }
  };
  assert.equal(await worker.processarExclusao(client, id), "concluida");
  assert.ok(calls.indexOf("remove") < calls.indexOf("ec_finalizar"));
  arquivos = [{ nome: `${id}/aquarios/a.jpg` }];
  calls.length = 0;
  client.storage.from = () => ({ async remove() { return { error: new Error("falha") }; } });
  await assert.rejects(worker.processarExclusao(client, id), /Falha na remoção/);
  assert.ok(calls.includes("ec_falhar"));
  assert.ok(!calls.includes("ec_finalizar"));
});

test("exclusão central recusa caminho de outro usuário", async () => {
  const worker = await loadModule("../supabase/functions/exclusao-conta/worker.js", {});
  const calls = [];
  const client = {
    async rpc(name) {
      calls.push(name);
      if (name === "ec_obter_trabalho") return { data: { user_id: "usuario", lease: "reserva" }, error: null };
      if (name === "ec_listar_arquivos") return { data: [{ nome: "outra-conta/foto.jpg" }], error: null };
      return { data: null, error: null };
    },
    storage: { from() { throw new Error("Não deveria remover arquivos."); } }
  };
  await assert.rejects(worker.processarExclusao(client, "usuario"), /Caminho de arquivo inconsistente/);
  assert.ok(!calls.includes("ec_finalizar"));
  assert.ok(calls.includes("ec_falhar"));
});

test("envio de confirmação ignora pedidos sem conta e agenda nova tentativa em falhas", async () => {
  const worker = await loadModule("../supabase/functions/exclusao-conta/worker.js", {}, { AbortSignal });
  let pedido = { tipo: "ignorado" };
  const results = [];
  const client = {
    async rpc(name, args) {
      if (name === "ec_obter_email") return { data: pedido, error: null };
      results.push(args);
      return { data: null, error: null };
    }
  };
  let sends = 0;
  const send = async () => { sends += 1; return { ok: false }; };
  await worker.processarEmail(client, "chave", "Equipe <contato@example.com>", send);
  assert.equal(sends, 0);
  pedido = { tipo: "enviar", id: "pedido", lease: "reserva", email: "pessoa@example.com", token: "a".repeat(43) };
  await assert.rejects(worker.processarEmail(client, "chave", "Equipe <contato@example.com>", send), /Falha no envio/);
  assert.equal(sends, 1);
  assert.equal(results.at(-1).p_sucesso, false);
});

test("backend público retorna resposta igual para solicitações e rejeita confirmação inválida", async t => {
  const { stripTypeScriptTypes } = await import("node:module");
  if (!stripTypeScriptTypes) return t.skip("Node sem suporte à análise de TypeScript.");
  const { webcrypto } = await import("node:crypto");
  let handler;
  const emails = [];
  const client = {
    async rpc(name, args) {
      if (name === "ec_enfileirar_email") emails.push(args.p_email);
      if (name === "ec_confirmar") return { data: false, error: null };
      return { data: null, error: null };
    }
  };
  const context = vm.createContext({
    console, URLSearchParams, Uint8Array, TextDecoder, Response, AbortSignal,
    crypto: webcrypto, btoa,
    Deno: {
      env: { get: () => "configurado" },
      serve(callback) { handler = callback; }
    },
    async fetch() {
      return { ok: true, async json() {
        return { success: true, hostname: "aquario.pettricor.com.br", action: "exclusao_conta" };
      } };
    }
  });
  const source = await readFile(new URL("../supabase/functions/exclusao-conta/index.ts", import.meta.url), "utf8");
  const module = new vm.SourceTextModule(stripTypeScriptTypes(source), { context });
  await module.link(specifier => {
    const values = specifier === "./worker.js"
      ? { processarEmail() {}, processarExclusao() {} }
      : { createClient: () => client };
    return new vm.SyntheticModule(Object.keys(values), function () {
      for (const [key, value] of Object.entries(values)) this.setExport(key, value);
    }, { context });
  });
  await module.evaluate();
  const send = body => handler(new Request("https://example.invalid", {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body)
  }));
  const primeira = await send({ acao: "solicitar", email: "existe@example.com", verificacao: "verificado" });
  const segunda = await send({ acao: "solicitar", email: "naoexiste@example.com", verificacao: "verificado" });
  assert.equal(primeira.status, 202);
  assert.equal(segunda.status, 202);
  assert.equal(await primeira.text(), await segunda.text());
  assert.deepEqual(emails, ["existe@example.com", "naoexiste@example.com"]);
  const invalida = await send({ acao: "confirmar", token: "a".repeat(43) });
  assert.equal(invalida.status, 400);
});

test("documentos públicos têm conteúdo estático, links recíprocos e rota independente da autenticação", async () => {
  const read = path => readFile(new URL("../" + path, import.meta.url), "utf8");
  const index = await read("index.html");
  assert.doesNotMatch(index.split('<script type="module">')[0], /Preparando seu ambiente/);
  const source = index.match(/<script type="module">([\s\S]*?)<\/script>/)[1];
  const routes = new Map([
    ["politica-de-privacidade", "Política de Privacidade"],
    ["termos-de-servico", "Termos de Serviço"],
    ["fale-conosco", "Fale conosco"]
  ]);
  for (const [slug, title] of routes) {
    const html = await read("js/documentos/" + slug + ".html");
    assert.ok(html.includes("<h1>" + title + "</h1>"));
    assert.match(html, /<time datetime="\d{4}-\d{2}-\d{2}"/);
    assert.doesNotMatch(html, /<script[^>]*src=/);
    for (const other of [...routes.keys(), "excluir-conta"]) {
      if (other !== slug) assert.ok(html.includes('href="/' + other + '"'));
    }
    for (const file of ["js/excluir-conta.js", "js/modules/configuracoes.js"]) {
      assert.ok((await read(file)).includes('href="/' + slug + '"'));
    }
    for (const suffix of ["", "/"]) {
      const modules = [];
      const context = vm.createContext({ location: { pathname: "/" + slug + suffix } });
      const route = new vm.SourceTextModule(source, {
        context,
        async importModuleDynamically(path) {
          modules.push(path);
          const module = new vm.SyntheticModule([], () => {}, { context });
          await module.link(() => {});
          await module.evaluate();
          return module;
        }
      });
      await route.link(() => {});
      await route.evaluate();
      assert.deepEqual(modules, ["/js/documentos.js"]);
    }
  }
});

test("rota pública da SPA abre sem carregar o aplicativo ou scripts externos", async () => {
  const html = await readFile(new URL("../index.html", import.meta.url), "utf8");
  const source = html.match(/<script type="module">([\s\S]*?)<\/script>/)[1];
  for (const pathname of ["/excluir-conta", "/excluir-conta.html", "/excluir-conta/"]) {
    const modules = [];
    const context = vm.createContext({ location: { pathname }, document: {} });
    const route = new vm.SourceTextModule(source, {
      context,
      async importModuleDynamically(path) {
        modules.push(path);
        const module = new vm.SyntheticModule([], () => {}, { context });
        await module.link(() => {});
        await module.evaluate();
        return module;
      }
    });
    await route.link(() => {});
    await route.evaluate();
    assert.deepEqual(modules, ["/js/excluir-conta.js"]);
  }
});

test("link expirado ou usado orienta a pedir nova confirmação", async () => {
  const page = await loadDeletionPage({ hash: "#token=" + "a".repeat(43), responses: [{ ok: false, status: 400 }] });
  await page.elements["confirm-form"].submit({ preventDefault() {} });
  assert.match(page.elements.message.textContent, /Solicite um novo link/);
});

test("recibo de exclusão não contém link e mantém a mesma chave ao repetir o envio", async () => {
  const worker = await loadModule("../supabase/functions/exclusao-conta/worker.js", {}, { AbortSignal });
  const resultados = [];
  const mensagens = [];
  const client = {
    async rpc(name, args) {
      if (name === "ec_obter_email") return { data: {
        tipo: "conclusao", email: "teste@example.invalid", id: "recibo", lease: "reserva"
      } };
      assert.equal(name, "ec_resultado_email");
      resultados.push(args.p_sucesso);
      return { data: null };
    }
  };
  const enviar = async (_url, options) => {
    mensagens.push(options);
    return { ok: mensagens.length === 2 };
  };
  const executar = () => worker.processarEmail(client, "teste", "remetente", enviar);
  await assert.rejects(executar(), /Falha no envio/);
  await executar();
  assert.deepEqual(resultados, [false, true]);
  assert.equal(mensagens[0].headers["idempotency-key"], mensagens[1].headers["idempotency-key"]);
  const corpo = JSON.parse(mensagens[1].body);
  assert.deepEqual(corpo.to, ["teste@example.invalid"]);
  assert.match(corpo.subject, /Sua conta foi excluída/);
  assert.match(corpo.text, /excluídos definitivamente/);
  assert.doesNotMatch(corpo.text, /https:|token|undefined/);
});

test("Minha Conta aguarda o resultado da exclusão central antes de sair", async () => {
  for (const status of ["pendente", "concluida"]) {
    const elements = new Map();
    const root = { innerHTML: "", querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, { value: "", addEventListener() {} });
      return elements.get(selector);
    } };
    let signedOut = false;
    let reloaded = false;
    const messages = [];
    const supabase = {
      from() { return { select() { return this; }, eq() { return this; },
        async single() { return { data: { nome: "Teste", email: "teste@example.invalid" }, error: null }; },
        async maybeSingle() { return { data: null, error: null }; } }; },
      async rpc() { return { data: true, error: null }; },
      functions: { async invoke(name, options) {
        assert.equal(name, "exclusao-conta");
        assert.equal(options.body.acao, "minha_conta");
        return { data: { status }, error: null };
      } },
      auth: { async signOut(options) { assert.equal(options.scope, "local"); signedOut = true; return { error: null }; } }
    };
    const module = await loadModule("../js/modules/configuracoes.js", {
      "../supabaseClient.js": { supabase, createPasswordVerificationClient() {} },
      "../app.js": { state: { user: { id: "usuario" } }, modal() {}, run: action => action(), toast: text => messages.push(text) },
      "./shared.js": { aquariumOptions() {}, brl() {}, dateBR() {}, esc: value => String(value ?? ""), fetchWaterParameters() {}, localDate() {} }
    }, {
      document: { querySelector: () => root },
      confirm: () => true, prompt: () => "EXCLUIR",
      window: { location: { reload() { reloaded = true; } } }
    });
    await module.renderConfiguracoes();
    await root.querySelector("#delete-account").onclick();
    assert.equal(signedOut, status === "concluida");
    assert.equal(reloaded, status === "concluida");
    if (status === "pendente") assert.match(messages[0], /em andamento/);
  }
});

test("alternar filtros preserva valores e atualiza estado acessível e ícone", async () => {
  const shared = await loadModule("../js/modules/shared.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": { modal() {}, run() {}, state: {}, toast() {} }
  });
  const icon = { src: "./icons/filter.svg" };
  const button = {
    attributes: {}, querySelector: () => icon,
    setAttribute(name, value) { this.attributes[name] = value; },
    addEventListener(name, callback) { this[name] = callback; }
  };
  const panel = { hidden: true, value: "filtro ativo" };
  shared.attachFilterToggle(button, panel);
  button.click();
  assert.equal(panel.hidden, false);
  assert.equal(button.attributes["aria-expanded"], "true");
  assert.equal(button.attributes["aria-label"], "Ocultar filtros");
  assert.equal(icon.src, "./icons/filter-off.svg");
  button.click();
  assert.equal(panel.hidden, true);
  assert.equal(button.attributes["aria-expanded"], "false");
  assert.equal(button.attributes["aria-label"], "Mostrar filtros");
  assert.equal(icon.src, "./icons/filter.svg");
  assert.equal(panel.value, "filtro ativo");
});

test("seletor de catálogo permite pesquisar, escolher e cancelar pelo teclado", async () => {
  const element = () => ({
    attributes: {}, listeners: {}, children: [], classList: { add() {}, toggle() {} },
    setAttribute(name, value) { this.attributes[name] = value; },
    removeAttribute(name) { delete this.attributes[name]; },
    addEventListener(name, callback) { this.listeners[name] = callback; },
    append(...children) { this.children.push(...children); },
    focus() { this.focused = true; }
  });
  const search = element();
  const optionsBox = element();
  optionsBox.querySelectorAll = () => [
    { classList: { toggle() {} }, scrollIntoView() {} }
  ];
  const created = [];
  const document = {
    createElement() {
      const item = element();
      item.querySelector = selector => selector === "input" ? search : optionsBox;
      created.push(item);
      return item;
    },
    addEventListener() {}
  };
  class Select {
    constructor() {
      this.options = [
        { value: "", textContent: "Selecione" },
        { value: "a", textContent: "Água doce" },
        { value: "b", textContent: "Água salgada", disabled: true }
      ];
      this._value = "";
      this.classList = { add() {} };
      this.listeners = {};
    }
    get value() { return this._value; }
    set value(value) { this._value = value; }
    get selectedOptions() { return this.options.filter(option => option.value === this.value); }
    replaceWith() {}
    addEventListener(name, callback) { this.listeners[name] = callback; }
    dispatchEvent(event) { this.listeners[event.type]?.(event); this.lastEvent = event.type; }
  }
  const shared = await loadModule("../js/modules/shared.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": { modal() {}, run() {}, state: {}, toast() {} }
  }, {
    document, HTMLSelectElement: Select,
    Event: class { constructor(type) { this.type = type; } },
    MutationObserver: class { observe() {} }
  });
  const select = new Select();
  shared.enhanceCatalogSelect(select, "tipo");
  const picker = created[1];
  const panel = created[2];
  picker.listeners.click();
  search.value = "agua";
  search.listeners.input();
  assert.match(optionsBox.innerHTML, /Água doce/);
  assert.doesNotMatch(optionsBox.innerHTML, /Água salgada/);
  const key = name => search.listeners.keydown({ key: name, preventDefault() {}, stopPropagation() {} });
  key("ArrowDown");
  assert.match(search.attributes["aria-activedescendant"], /-0$/);
  key("Enter");
  assert.equal(select.value, "a");
  assert.equal(select.lastEvent, "change");
  assert.equal(panel.hidden, true);
  assert.equal(picker.attributes["aria-expanded"], "false");
  assert.equal(picker.focused, true);

  picker.listeners.click();
  search.value = "sem resultado";
  search.listeners.input();
  let prevented = false;
  search.listeners.keydown({ key: "Enter", preventDefault() { prevented = true; }, stopPropagation() {} });
  assert.equal(prevented, true);
  assert.equal(panel.hidden, false);
  assert.equal(select.value, "a");
  key("Escape");
  assert.equal(select.value, "a");
  assert.equal(search.attributes["aria-expanded"], "false");
  assert.equal(search.attributes["aria-activedescendant"], undefined);
});

test("campo de foto permite escolher arquivo ou capturar imagem e libera a câmera", async () => {
  const dialogs = [];
  const createElement = tag => ({
    tagName: tag,
    children: [],
    attributes: {},
    listeners: {},
    classList: { add() {} },
    append(...children) { this.children.push(...children); },
    addEventListener(type, handler) { this.listeners[type] = handler; },
    click() {
      this.clickCount = (this.clickCount || 0) + 1;
      return this.listeners.click?.();
    },
    setAttribute(name, value) { this.attributes[name] = value; },
    removeAttribute(name) { delete this.attributes[name]; },
    focus() {},
    remove() { this.removed = true; },
    play() { return Promise.resolve(); },
    showModal() { dialogs.push(this); },
    close() { this.listeners.close?.(); },
    querySelector(selector) {
      this.elements ||= {};
      return this.elements[selector] ||= createElement(selector);
    }
  });
  let stopped = 0;
  let cameraError;
  const stream = { getTracks: () => [{ stop() { stopped++; } }] };
  const field = createElement("div");
  field.querySelectorAll = () => [];
  const shared = await loadModule("../js/modules/shared.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": { modal() {}, run() {}, state: {}, toast() {} }
  }, {
    document: { createElement, body: {} },
    navigator: { mediaDevices: { async getUserMedia() { if (cameraError) throw cameraError; return stream; } } },
    MutationObserver: class { observe() {} disconnect() {} },
    console: { error() {} }
  });
  const input = createElement("input");
  input.id = "photo";
  input.required = true;
  input.files = [];
  input.closest = () => field;
  input.before = element => { input.choose = element; };
  input.after = element => { input.preview = element; };
  input.setCustomValidity = () => {};
  input.isConnected = true;
  shared.attachImagePreview(input);

  assert.equal(input.required, true);
  assert.match(input.choose.innerHTML, /Incluir foto/);
  input.choose.click();
  dialogs.at(-1).querySelector("[data-files]").click();
  assert.equal(input.clickCount, 1);
  input.choose.click();
  dialogs.at(-1).querySelector("[data-camera]").click();
  await Promise.resolve();
  const camera = dialogs.at(-1);
  assert.equal(camera.querySelector("video").srcObject, stream);
  camera.querySelector("[data-cancel]").click();
  assert.equal(stopped, 1);

  cameraError = { name: "NotAllowedError" };
  input.choose.click();
  dialogs.at(-1).querySelector("[data-camera]").click();
  await new Promise(resolve => setImmediate(resolve));
  assert.match(dialogs.at(-1).querySelector(".image-camera-error").textContent, /negado/);
  dialogs.at(-1).close();
});

test("Minha Conta cadastra ou troca senha, validando confirmação e senha atual", async () => {
  for (const initialPassword of [false, true]) {
    let hasPassword = initialPassword;
    let verificationError = null;
    let verificationCalls = 0;
    let verificationSignOuts = 0;
    const updates = [];
    const messages = [];
    const elements = new Map();
    const element = () => ({
      value: "", disabled: false, textContent: "", listeners: {},
      addEventListener(type, handler) { this.listeners[type] = handler; }
    });
    const root = {
      innerHTML: "",
      querySelector(selector) {
        if (!elements.has(selector)) elements.set(selector, element());
        return elements.get(selector);
      }
    };
    const form = element();
    const submit = element();
    form.querySelector = () => submit;
    form.values = { senha_atual: "atual123", nova_senha: "nova123", confirmar_senha: "diferente" };
    let modalHtml;
    let removed = false;
    const supabase = {
      from(table) {
        return {
          select() { return this; }, eq() { return this; },
          async single() { return { data: { nome: "Teste", email: "teste@example.invalid", telefone: "21999999999", status_conta: "ativo" }, error: null }; },
          async maybeSingle() { return { data: { tarifa_kwh: 1 }, error: null }; }
        };
      },
      async rpc() { return { data: hasPassword, error: null }; },
      auth: { async updateUser(values) { updates.push(values); hasPassword = true; return { error: null }; } }
    };
    const configuracoes = await loadModule("../js/modules/configuracoes.js", {
      "../supabaseClient.js": {
        supabase,
        createPasswordVerificationClient: () => ({ auth: { async signInWithPassword(values) {
          verificationCalls++;
          assert.equal(values.password, "atual123");
          return { data: { user: { id: "usuario" } }, error: verificationError };
        }, async signOut(options) {
          assert.equal(options.scope, "local");
          verificationSignOuts++;
          return { error: null };
        } } })
      },
      "../app.js": {
        state: { user: { id: "usuario", email: "teste@example.invalid" } },
        toast: message => messages.push(message),
        async run(action) { try { return await action(); } catch (error) { messages.push(error.message); throw error; } },
        modal(_title, html) { modalHtml = html; return { querySelector: () => form, remove() { removed = true; } }; }
      },
      "./shared.js": { aquariumOptions() {}, brl() {}, dateBR() {}, esc: value => String(value ?? ""), fetchWaterParameters() {}, localDate() {} }
    }, {
      document: { querySelector: () => root },
      FormData: class { constructor(f) { this.values = f.values; } get(name) { return this.values[name] ?? null; } }
    });
    await configuracoes.renderConfiguracoes();
    const swSource = await readFile(new URL("../sw.js", import.meta.url), "utf8");
    const cacheVersion = swSource.match(/const CACHE = "controle-aquario-(v\d+)";/);
    assert.ok(cacheVersion);
    assert.match(root.innerHTML, /Exclusão da conta[\s\S]*id="delete-account"/);
    const readVersionFile = path => readFile(new URL("../" + path, import.meta.url), "utf8");
    const {version} = JSON.parse(await readVersionFile("package.json"));
    const lock = JSON.parse(await readVersionFile("package-lock.json"));
    assert.equal(lock.version, version);
    assert.equal(lock.packages[""].version, version);
    assert.ok((await readVersionFile("android/app/build.gradle")).includes('versionName "' + version + '"'));
    assert.ok(root.innerHTML.includes(`<footer>Versão do app · ${version} (${cacheVersion[1]})</footer>`));
    assert.doesNotMatch(root.innerHTML, /<span>Conta<\/span>|value="ativo"/);
    const button = root.querySelector("#password-action");
    assert.equal(button.textContent, initialPassword ? "Trocar senha" : "Cadastrar senha");
    button.listeners.click();
    assert.equal(modalHtml.includes('name="senha_atual"'), initialPassword);
    assert.match(modalHtml, /name="nova_senha"[\s\S]*name="confirmar_senha"/);
    const send = () => form.listeners.submit({ preventDefault() {} });
    await send();
    assert.match(messages.at(-1), /não coincidem/);
    assert.equal(updates.length, 0);
    form.values.confirmar_senha = "nova123";
    hasPassword = !initialPassword;
    await send();
    assert.match(messages.at(-1), /situação da senha mudou/);
    assert.equal(updates.length, 0);
    hasPassword = initialPassword;
    if (initialPassword) {
      verificationError = { code: "invalid_credentials" };
      await send();
      assert.equal(messages.at(-1), "Senha atual incorreta.");
      assert.equal(updates.length, 0);
      verificationError = null;
    }
    await send();
    assert.equal(verificationCalls, initialPassword ? 2 : 0);
    assert.equal(verificationSignOuts, initialPassword ? 1 : 0);
    assert.equal(updates[0].password, "nova123");
    assert.equal(updates[0].current_password, initialPassword ? "atual123" : undefined);
    assert.equal(removed, true);
    assert.equal(messages.at(-1), initialPassword ? "Senha alterada." : "Senha cadastrada.");
    if (!initialPassword) assert.equal(button.textContent, "Trocar senha");
  }
});

test("Minha Conta desabilita o gerenciamento se não puder verificar a senha", async () => {
  const elements = new Map();
  const root = { innerHTML: "", querySelector(selector) {
    if (!elements.has(selector)) elements.set(selector, { value: "", disabled: false, textContent: "", addEventListener() {} });
    return elements.get(selector);
  } };
  const supabase = {
    from() { return { select() { return this; }, eq() { return this; },
      async single() { return { data: { nome: "Teste", email: "teste@example.invalid", telefone: "", status_conta: "ativo" }, error: null }; },
      async maybeSingle() { return { data: null, error: null }; } }; },
    async rpc() { return { data: null, error: new Error("Função indisponível") }; }
  };
  const module = await loadModule("../js/modules/configuracoes.js", {
    "../supabaseClient.js": { supabase, createPasswordVerificationClient() {} },
    "../app.js": { state: { user: { id: "usuario" } }, modal() {}, run() {}, toast() {} },
    "./shared.js": { aquariumOptions() {}, brl() {}, dateBR() {}, esc: value => String(value ?? ""), fetchWaterParameters() {}, localDate() {} }
  }, { document: { querySelector: () => root }, console: { error() {} } });
  await module.renderConfiguracoes();
  assert.equal(root.querySelector("#password-action").disabled, true);
  assert.match(root.querySelector("#password-status").textContent, /Não foi possível verificar/);
  assert.equal(typeof root.querySelector("#profile-form").onsubmit, "function");
});

test("backup e ficha técnica incluem alocações e itens sem vínculo", async () => {
  const elements = new Map();
  const root = { innerHTML: "", querySelector(selector) {
    if (!elements.has(selector)) elements.set(selector, { ...fakeElement(), value: "" });
    return elements.get(selector);
  } };
  const fixtures = {
    itens: [
      { id: "i", aquario_id: "b", subcategoria_item: "Filtro", categoria: "Equipamento", quantidade_compra: 3, potencia_watts: 10, catalogo_itens: { usa_energia: true } },
      { id: "n", aquario_id: "a", subcategoria_item: "Pedra", categoria: "Ornamento", quantidade_compra: 2, catalogo_itens: { usa_energia: false } },
      { id: "x", aquario_id: null, subcategoria_item: "Areia", categoria: "Ornamento", quantidade_compra: 1, catalogo_itens: { usa_energia: false } }
    ],
    itens_energia_aquarios: [
      { item_id: "i", posicao: 1, aquario_id: "a" },
      { item_id: "i", posicao: 2, aquario_id: "b" },
      { item_id: "i", posicao: 3, aquario_id: null },
      { item_id: "n", posicao: 4, aquario_id: "b" }
    ]
  };
  const queried = [];
  const supabase = { from(table) {
    queried.push(table);
    return {
      select() { return this; }, eq() { return this; }, neq() { return this; }, order() { return this; },
      async single() { return { data: { nome: "Teste", email: "teste@example.invalid" }, error: null }; },
      async maybeSingle() { return { data: { tarifa_kwh: 1 }, error: null }; },
      then(resolve, reject) { return Promise.resolve({ data: fixtures[table] || [], error: null }).then(resolve, reject); }
    };
  }, async rpc() { return { data: false, error: null }; } };
  const choice = { dataset: { csvTable: "aquarios" } };
  const submit = { disabled: true };
  const status = {};
  const calls = [];
  let verification;
  supabase.functions = { async invoke(name, { body }) {
    calls.push([name, body.table, body.token]);
    return { data: { owner: "u", data: { aquarios: [] }, counts: { aquarios: 0 } } };
  } };
  let csvHtml = "";
  let report = "";
  const reportWindow = { document: { write(value) { report = value; }, close() {} }, close() {} };
  const module = await loadModule("../js/modules/configuracoes.js", {
    "../supabaseClient.js": { supabase, createPasswordVerificationClient() {} },
    "../app.js": {
      state: { user: { id: "u" } }, run: action => action(), toast() {},
      modal(_title, html) {
        csvHtml = html;
        return { isConnected: true, querySelectorAll: () => [choice],
          querySelector: selector => selector === "[data-download]" ? submit : status };
      }
    },
    "./shared.js": {
      aquariumOptions: async () => [{ id: "a", nome: "A" }, { id: "b", nome: "B" }],
      brl: value => String(value ?? 0), dateBR: value => value || "—", esc: value => String(value ?? ""),
      fetchWaterParameters: async () => [], localDate: () => "2026-11-26"
    }
  }, { document: { querySelector: () => root }, window: {
    open: () => reportWindow, turnstile: { render(_, config) { verification = config; } }
  }, MutationObserver: class { observe() {} } });
  await module.renderConfiguracoes();
  const beforeCsv = queried.length;
  await elements.get("#backup-csv").onclick();
  assert.equal(queried.length, beforeCsv);
  assert.match(csvHtml, /itens_energia_aquarios/);
  choice.onclick();
  await Promise.resolve();
  verification["error-callback"]();
  await submit.onclick();
  assert.equal(submit.disabled, true);
  assert.equal(calls.length, 0);
  verification.callback("valid");
  assert.equal(submit.disabled, false);
  await Promise.all([submit.onclick(), submit.onclick()]);
  assert.deepEqual(calls, [["exportar-dados", "aquarios", "valid"]]);
  assert.match(status.textContent, /possui registros/);
  assert.equal(elements.get("#backup-json").disabled, false);

  assert.equal(queried.some(table => /itens_(unidades|estoque|historico|movimentacoes)/.test(table)), false);
  await elements.get("#technical-sheet").onclick();
  const a = report.split("<h2>A</h2>")[1].split("<h2>B</h2>")[0];
  const b = report.split("<h2>B</h2>")[1].split("<h2>Itens sem aquário vinculado</h2>")[0];
  const standalone = report.split("<h2>Itens sem aquário vinculado</h2>")[1].split("<h2>Tarefas pendentes</h2>")[0];
  assert.match(a, /Filtro · 1/);
  assert.match(a, /Pedra/);
  assert.doesNotMatch(a, /Filtro · 2|Filtro · 3/);
  assert.match(b, /Filtro · 2/);
  assert.doesNotMatch(b, /Pedra|Filtro · 1/);
  assert.match(standalone, /Filtro · 3/);
  assert.match(standalone, /Areia/);
  assert.doesNotMatch(report, /<th>Status<\/th>/);
});

test("service worker atualiza o cache dos arquivos alterados", async () => {
  const handlers = {};
  let cacheName;
  let requests;
  let installation;
  const context = vm.createContext({
    URL,
    self: { registration: { scope: "http://localhost:5500/" }, addEventListener: (name, handler) => { handlers[name] = handler; }, skipWaiting() {} },
    caches: { open: async name => {
      cacheName = name;
      return { addAll: async items => { requests = items; } };
    } },
    Request: class { constructor(path, options) { this.path = path; this.cache = options.cache; } }
  });
  new vm.Script(await readFile(new URL("../sw.js", import.meta.url), "utf8")).runInContext(context);
  handlers.install({ waitUntil: promise => { installation = promise; } });
  await installation;
  assert.notEqual(cacheName, "controle-aquario-v38");
  for (const path of ["./js/app.js", "./js/modules/configuracoes.js", "./js/modules/aquarios.js", "./js/modules/fauna.js", "./js/modules/itens.js", "./js/modules/parametros.js", "./js/modules/financeiro.js", "./js/modules/rotinas.js", "./css/style.css", "./icons/edit.svg", "./icons/delete.svg", "./icons/add-purchase.svg", "./icons/filter.svg", "./icons/filter-off.svg"]) {
    assert.ok(requests.some(request => request.path === path && request.cache === "reload"), path);
  }
});

test("service worker busca arquivos atuais e mantém alternativa offline", async () => {
  const handlers = {};
  const stored = new Map();
  const cache = { async put(request, response) { stored.set(request.url, response); } };
  let online = true;
  let status = 200;
  let fetchOptions;
  const context = vm.createContext({
    URL,
    console,
    self: { registration: { scope: "http://localhost:5500/" }, addEventListener: (name, handler) => { handlers[name] = handler; } },
    caches: { open: async () => cache, match: async request => stored.get(request.url) },
    async fetch(_request, options) {
      fetchOptions = options;
      if (!online) throw new Error("Sem conexão");
      return { ok: status === 200, status, clone() { return { status: this.status }; } };
    }
  });
  new vm.Script(await readFile(new URL("../sw.js", import.meta.url), "utf8")).runInContext(context);
  const request = { method: "GET", url: "http://localhost:5500/js/modules/shared.js" };
  const requestFile = async () => {
    let response;
    handlers.fetch({ request, respondWith(promise) { response = promise; } });
    return response;
  };
  stored.set(request.url, { status: 201 });
  assert.equal((await requestFile()).status, 200);
  assert.equal(fetchOptions.cache, "no-cache");
  assert.equal(stored.get(request.url).status, 200);
  status = 404;
  assert.equal((await requestFile()).status, 404);
  assert.equal(stored.get(request.url).status, 200);
  online = false;
  assert.equal((await requestFile()).status, 200);
  stored.clear();
  await assert.rejects(requestFile(), /Sem conexão/);
  let intercepted = false;
  handlers.fetch({ request: { method: "GET", url: "http://localhost:5500/api/dados" }, respondWith() { intercepted = true; } });
  assert.equal(intercepted, false);
});

test("aplicativo verifica atualizações e recarrega ao trocar service worker", async () => {
  for (const controlled of [false, true]) {
    const listeners = {};
    const workerListeners = {};
    let reloads = 0;
    let updates = 0;
    let registrationOptions;
    const serviceWorker = {
      controller: controlled ? {} : null,
      addEventListener(name, callback) { workerListeners[name] = callback; },
      async register(path, options) {
        assert.equal(path, "./sw.js");
        registrationOptions = options;
        return { async update() { updates++; } };
      }
    };
    await loadModule("../js/app.js", {
      "./supabaseClient.js": { supabase: { auth: {
        onAuthStateChange() {},
        async getSession() { return { data: { session: null }, error: null }; }
      } }, friendlyError: error => error.message },
      "./modules/auth.js": { RECOVERY_SESSION_KEY: "recovery", renderAuth() {} },
      "./modules/aquarios.js": { renderAquarios() {} },
      "./modules/fauna.js": { renderFauna() {} },
      "./modules/itens.js": { renderItens() {} },
      "./modules/parametros.js": { renderParametros() {} },
      "./modules/financeiro.js": { renderFinanceiro() {} },
      "./modules/rotinas.js": { renderRotinas() {} },
      "./modules/configuracoes.js": { renderConfiguracoes() {} },
      "./modules/notificacoes.js": { initializeNotificationBell() {} }
    }, {
      window: { addEventListener(name, callback) { listeners[name] = callback; }, location: { reload() { reloads++; } } },
      navigator: { serviceWorker },
      sessionStorage: { removeItem() {} }
    });
    await listeners.load();
    assert.equal(registrationOptions.updateViaCache, "none");
    assert.equal(updates, 1);
    workerListeners.controllerchange();
    assert.equal(reloads, controlled ? 1 : 0);
    if (!controlled) {
      workerListeners.controllerchange();
      assert.equal(reloads, 1);
    }
  }
});

test("navegação principal e menu de conta mantêm destinos e saída", async () => {
  const listeners = {};
  const location = { hash: "#configuracoes" };
  const summary = { focused: false, focus() { this.focused = true; } };
  const menu = { open: false, contains: target => target === summary, querySelector: () => summary };
  const buttons = [];
  const appElement = {
    set innerHTML(value) {
      this.html = value;
      buttons.length = 0;
      for (const match of value.matchAll(/data-tab="([^"]+)"/g)) buttons.push({ dataset: { tab: match[1] } });
    }
  };
  const signout = {};
  const rendered = [];
  let signedOut = false;
  let authShown = false;
  const user = { id: "user", email: "usuario@exemplo.test" };
  const supabase = {
    auth: {
      async getSession() { return { data: { session: { user } }, error: null }; },
      onAuthStateChange() {},
      async signOut() { signedOut = true; return { error: null }; }
    },
    from() {
      return {
        select() { return this; },
        eq() { return this; },
        async single() { return { data: { cadastro_completo: true, nome: "Nome de teste" }, error: null }; },
        async order() { return { data: [], error: null }; }
      };
    }
  };
  const renderer = tab => aquariumId => { rendered.push({ tab, aquariumId }); };
  const app = await loadModule("../js/app.js", {
    "./supabaseClient.js": { supabase, friendlyError: error => error.message },
    "./modules/auth.js": { RECOVERY_SESSION_KEY: "recovery", renderAuth() { authShown = true; } },
    "./modules/aquarios.js": { renderAquarios: renderer("aquarios") },
    "./modules/fauna.js": { renderFauna: renderer("fauna") },
    "./modules/itens.js": { renderItens: renderer("itens") },
    "./modules/parametros.js": { renderParametros: renderer("parametros") },
    "./modules/financeiro.js": { renderFinanceiro: renderer("financeiro") },
    "./modules/rotinas.js": { renderRotinas: renderer("rotinas") },
    "./modules/configuracoes.js": { renderConfiguracoes: renderer("configuracoes") },
    "./modules/notificacoes.js": { initializeNotificationBell() {} }
  }, {
    document: {
      querySelector: selector => ({
        "#app": appElement, "#account-menu": menu, "#signout": signout
      })[selector],
      querySelectorAll: () => buttons
    },
    window: { addEventListener: (name, callback) => { listeners[name] = callback; } },
    navigator: {},
    location,
    sessionStorage: { getItem: () => null, removeItem() {} }
  });
  await new Promise(resolve => setImmediate(resolve));
  const html = appElement.html;
  assert.doesNotMatch(html, /Nome de teste|usuario@exemplo\.test/);
  assert.doesNotMatch(html, /id="global-aquarium"/);
  const ids = section => Array.from(section.matchAll(/data-tab="([^"]+)"/g), match => match[1]);
  assert.deepEqual(ids(html.match(/<aside class="side">([\s\S]*?)<\/aside>/)[1]), ["aquarios", "fauna", "parametros"]);
  assert.deepEqual(ids(html.match(/<nav class="bottom">([\s\S]*?)<\/nav>/)[1]), ["aquarios", "fauna", "parametros"]);
  const dropdown = html.match(/<div class="account-dropdown">([\s\S]*?)<\/div>/)[1];
  assert.deepEqual(ids(dropdown), ["configuracoes", "itens", "rotinas", "financeiro"]);
  assert.match(dropdown, /fa-user.*Minha Conta[\s\S]*fa-boxes-stacked.*Itens & Estoque[\s\S]*fa-calendar-check.*Rotinas[\s\S]*fa-chart-line.*Financeiro[\s\S]*fa-right-from-bracket.*Sair/);
  assert.match(html, /account-menu-toggle[^>]*>[\s\S]*?fa-gear/);
  assert.match(dropdown, /account-menu-item active" data-tab="configuracoes"/);

  menu.open = true;
  listeners.click({ target: summary });
  assert.equal(menu.open, true);
  listeners.click({ target: {} });
  assert.equal(menu.open, false);
  menu.open = true;
  listeners.keydown({ key: "Escape" });
  assert.equal(menu.open, false);
  assert.equal(summary.focused, true);
  menu.open = true;
  buttons.find(button => button.dataset.tab === "configuracoes").onclick();
  assert.equal(menu.open, false);
  assert.equal(location.hash, "configuracoes");
  buttons.find(button => button.dataset.tab === "rotinas").onclick();
  assert.equal(location.hash, "rotinas");
  for (const tab of ["fauna", "itens", "parametros"]) {
    app.navigateToAquarium(tab, "aquario-1");
    location.hash = `#${location.hash}`;
    listeners.hashchange();
    assert.deepEqual(rendered.at(-1), { tab, aquariumId: "aquario-1" });
    location.hash = "#aquarios";
    listeners.hashchange();
    assert.deepEqual(rendered.at(-1), { tab: "aquarios", aquariumId: "" });
    location.hash = `#${tab}`;
    listeners.hashchange();
    assert.deepEqual(rendered.at(-1), { tab, aquariumId: "" });
  }
  app.navigateToRoutine("2026-10-25");
  assert.equal(location.hash, "rotinas");
  location.hash = "#rotinas";
  listeners.hashchange();
  assert.deepEqual(rendered.at(-1), { tab: "rotinas", aquariumId: "2026-10-25" });
  app.navigateToRoutine("2026-09-10");
  assert.deepEqual(rendered.at(-1), { tab: "rotinas", aquariumId: "2026-09-10" });
  location.hash = "#aquarios";
  listeners.hashchange();
  location.hash = "#rotinas";
  listeners.hashchange();
  assert.deepEqual(rendered.at(-1), { tab: "rotinas", aquariumId: null });
  await signout.onclick();
  assert.equal(signedOut, true);
  assert.equal(authShown, true);
});

test("alertas de rotinas incluem TPAs e tarefas vencidas ou previstas para hoje", async () => {
  const today = new Date();
  const toDate = date => {
    const offset = date.getTimezoneOffset() * 60000;
    return new Date(date.getTime() - offset).toISOString().slice(0, 10);
  };
  const todayString = toDate(today);
  const yesterday = new Date(`${todayString}T12:00:00`);
  yesterday.setDate(yesterday.getDate() - 1);
  const yesterdayString = toDate(yesterday);
  const module = await loadModule("../js/modules/rotinas.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": { modal() {}, run() {}, state: { user: null }, toast() {} },
    "./shared.js": {
      dateBR: value => value,
      esc: value => String(value),
      localDate: () => todayString
    }
  });
  const client = {
    from(table) {
      const builder = {
        select() { return this; },
        eq() { return this; },
        lte() { return this; },
        then(resolve) {
          resolve({
            error: null,
            data: table === "aquarios"
              ? [{ nome: "Tanque", proxima_tpa_prevista: yesterdayString }]
              : [{ titulo: "Limpar filtro", tipo_rotina: "pontual", data_referencia: todayString }]
          });
        }
      };
      return builder;
    }
  };
  const alerts = await module.getAlertasRotinas(client, "user-id");
  assert.equal(alerts.length, 2);
  assert.equal(alerts[0].title, "Atrasada há 1 dia — TPA");
  assert.equal(alerts[1].title, "Fazer hoje — Limpar filtro");
  assert.ok(alerts.every(alert => alert.href === "#rotinas" && alert.type === "routine"));
  assert.equal(alerts[0].date, yesterdayString);
  assert.equal(alerts[1].date, todayString);
});

test("rotinas seleciona a data solicitada e o mês correspondente", async () => {
  const elements = new Map();
  const root = {
    innerHTML: "",
    addEventListener() {},
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, fakeElement());
      return elements.get(selector);
    }
  };
  const supabase = {
    from() {
      return {
        select() { return this; },
        eq() { return this; },
        async order() { return { data: [], error: null }; }
      };
    }
  };
  const module = await loadModule("../js/modules/rotinas.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": { modal() {}, run() {}, state: { user: { id: "user" } }, toast() {} },
    "./shared.js": { dateBR: value => value, esc: value => String(value), localDate: () => "2026-12-14" }
  }, { document: { querySelector: () => root } });
  await module.renderRotinas("2026-10-25");
  assert.equal(elements.get("#routine-day-title").textContent, "Eventos de 2026-10-25");
  assert.match(elements.get("#routine-month-title").textContent, /outubro de 2026/i);
  assert.match(elements.get("#routine-calendar-grid").innerHTML, /is-selected"\s+data-calendar-date="2026-10-25"/);
  await module.renderRotinas();
  assert.equal(elements.get("#routine-day-title").textContent, "Eventos de 2026-12-14");
});

test("recorrências projetam somente as datas válidas e concluem ocorrências independentes", async () => {
  const elements = new Map();
  const listeners = {};
  const root = {
    innerHTML: "",
    addEventListener(name, callback) { listeners[name] = callback; },
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, fakeElement());
      return elements.get(selector);
    }
  };
  const routine = {
    id: "r", tipo_rotina: "recorrente", titulo: "Limpar", aquario_id: null,
    data_referencia: "2026-12-17", data_fim: "2026-12-30",
    frequencia_valor: 1, frequencia_unidade: "diaria", status: "pendente",
    observacoes: "<detalhe>"
  };
  const fixtures = {
    aquarios: [],
    rotinas: [routine],
    rotinas_historico_execucoes: [{ rotina_id: "r", data_prevista: "2026-12-19", data_conclusao: "2026-12-17", titulo_snapshot: "Limpar", aquario_id: null }]
  };
  let completion;
  const supabase = {
    from(table) {
      return { select() { return this; }, eq() { return this; }, async order() { return { data: fixtures[table], error: null }; } };
    },
    async rpc(_name, args) { completion = args; return { error: null }; }
  };
  const module = await loadModule("../js/modules/rotinas.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": { modal() {}, run: action => action(), state: { user: { id: "user" } }, toast() {} },
    "./shared.js": { dateBR: value => value, esc: value => String(value).replaceAll("<", "&lt;").replaceAll(">", "&gt;"), localDate: () => "2026-12-17" }
  }, { document: { querySelector: () => root } });
  await module.renderRotinas("2026-12-18");
  const calendar = elements.get("#routine-calendar-grid").innerHTML;
  const marked = [...calendar.matchAll(/data-calendar-date="([^"]+)"[^>]*>[\s\S]*?routine-event-dot([^"]*)"/g)]
    .filter(match => match[2].includes("has-event")).map(match => match[1]);
  assert.equal(marked.length, 14);
  assert.equal(marked[0], "2026-12-17");
  assert.equal(marked.at(-1), "2026-12-30");
  assert.match(elements.get("#routine-day-events").innerHTML, /&lt;detalhe&gt;/);
  listeners.click({ target: { closest: () => ({ dataset: { completeRoutine: "r" } }) } });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(completion.p_data_prevista, "2026-12-18");
  assert.equal(completion.p_data_conclusao, "2026-12-17");
  listeners.click({ target: { closest: () => ({ dataset: { calendarDate: "2026-12-19" } }) } });
  assert.match(elements.get("#routine-day-events").innerHTML, /Concluídas/);
  assert.match(elements.get("#routine-day-events").innerHTML, /data-view-task="r"/);
  assert.doesNotMatch(elements.get("#routine-day-events").innerHTML, /data-delete-routine/);
  assert.doesNotMatch(elements.get("#routine-day-events").innerHTML, /data-complete-routine/);
  listeners.click({ target: { closest: () => ({ dataset: { calendarDate: "2026-12-31" } }) } });
  assert.match(elements.get("#routine-day-events").innerHTML, /Nenhum evento previsto/);
});

test("visualizar, editar e excluir tarefa preservam tipo e exigem confirmação", async () => {
  const elements = new Map();
  const listeners = {};
  const root = {
    innerHTML: "",
    addEventListener(name, callback) { listeners[name] = callback; },
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, fakeElement());
      return elements.get(selector);
    }
  };
  const routine = {
    id: "r", tipo_rotina: "recorrente", titulo: "Filtro", aquario_id: null,
    data_referencia: "2026-12-17", data_fim: "2026-12-30", frequencia_valor: 2,
    frequencia_unidade: "diaria", status: "pendente", observacoes: "Detalhes"
  };
  let rpcCall;
  let deletedId;
  let confirmation = true;
  const supabase = {
    from(table) {
      return { deleting: false, delete() { this.deleting = true; return this; },
        select() { return this.deleting ? Promise.resolve({ data: [{ id: deletedId }], error: null }) : this; },
        eq(_column, value) { if (this.deleting) deletedId = value; return this; },
        async order() { return { data: table === "rotinas" ? [routine] : [], error: null }; } };
    },
    async rpc(name, args) { rpcCall = { name, args }; return { error: null }; }
  };
  const modals = [];
  function modal(title, html) {
    const fields = Object.fromEntries(["aquario_id", "titulo", "descricao", "pontual_date", "recurring_date",
      "recurring_end", "frequencia_valor", "frequencia_unidade"].map(name => [name, {
      value: "", addEventListener() {}
    }]));
    const save = { isConnected: true };
    const handlers = {};
    const form = {
      elements: { namedItem: name => fields[name] },
      querySelector: selector => selector === '[type="submit"]' ? save : {},
      querySelectorAll: () => [],
      addEventListener: (name, callback) => { handlers[name] = callback; },
      reportValidity: () => true
    };
    const buttons = {};
    const counters = {};
    const container = {
      classList: { add() {} }, remove() { this.removed = true; },
      querySelector(selector) {
        if (selector === "form") return form;
        if (selector.startsWith("#")) return counters[selector] ||= {};
        if (!html.includes(selector.slice(1, -1))) return null;
        return buttons[selector] ||= { addEventListener(name, callback) { this[name] = callback; } };
      }
    };
    modals.push({ title, html, fields, buttons, handlers, container });
    return container;
  }
  const module = await loadModule("../js/modules/rotinas.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": { modal, run: action => action(), state: { user: { id: "user" } }, toast() {} },
    "./shared.js": { dateBR: value => value, esc: String, localDate: () => "2026-12-17" }
  }, { document: { querySelector: () => root }, window: { confirm: () => confirmation } });
  await module.renderRotinas();
  listeners.click({ target: { closest: () => ({ dataset: { viewTask: "r" } }) } });
  const view = modals[0];
  assert.equal(view.title, "Visualizando tarefa");
  assert.match(view.html, /Tarefa: Recorrente/);
  assert.doesNotMatch(view.html, /class="form-actions"/);
  assert.equal(view.fields.titulo.value, "Filtro");
  assert.equal(view.fields.descricao.value, "Detalhes");
  assert.equal(view.fields.recurring_end.value, "2026-12-30");
  assert.ok(Object.values(view.fields).every(field => field.disabled));
  await view.buttons["[data-edit-task]"].click();
  const edit = modals[1];
  assert.equal(edit.title, "Editando tarefa");
  assert.doesNotMatch(edit.html, /data-task-type=/);
  edit.fields.titulo.value = "Novo nome";
  await edit.handlers.submit({ preventDefault() {} });
  assert.equal(rpcCall.name, "editar_rotina_tarefa");
  assert.equal(rpcCall.args.p_rotina_id, "r");
  assert.equal(rpcCall.args.p_titulo, "Novo nome");
  assert.equal(rpcCall.args.p_frequencia_valor, 2);
  assert.equal(rpcCall.args.p_data_fim, "2026-12-30");
  assert.equal(edit.container.removed, true);
  listeners.click({ target: { closest: () => ({ dataset: { viewTask: "r" } }) } });
  const secondView = modals[2];
  confirmation = false;
  await secondView.buttons["[data-delete-task]"].click();
  assert.equal(deletedId, undefined);
  confirmation = true;
  await secondView.buttons["[data-delete-task]"].click();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(deletedId, "r");
  assert.equal(secondView.container.removed, true);
  assert.match(root.innerHTML, /<details class="routine-menu"[\s\S]*data-quick-add="tpa"[\s\S]*data-quick-add="task"/);
  const menu = root.querySelector("#routine-menu");
  menu.open = true;
  await listeners.click({ target: { closest: () => ({ dataset: { quickAdd: "task" } }) } });
  assert.equal(menu.open, false);
  assert.equal(modals.at(-1).title, "Criar Tarefa");
});

test("alertas recorrentes excluem ocorrências concluídas e respeitam o limite final", async () => {
  const module = await loadModule("../js/modules/rotinas.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": { modal() {}, run() {}, state: {}, toast() {} },
    "./shared.js": { dateBR: value => value, esc: String, localDate: () => "2026-12-21" }
  });
  const fixtures = {
    aquarios: [],
    rotinas: [{ id: "r", titulo: "Filtro", tipo_rotina: "recorrente", data_referencia: "2026-12-17",
      data_fim: "2026-12-20", frequencia_valor: 1, frequencia_unidade: "diaria" }],
    rotinas_historico_execucoes: [{ rotina_id: "r", data_prevista: "2026-12-19" }]
  };
  const client = {
    from(table) {
      return {
        select() { return this; }, eq() { return this; }, lte() { return this; },
        then(resolve) { resolve({ data: fixtures[table], error: null }); }
      };
    }
  };
  const alerts = await module.getAlertasRotinas(client, "user");
  assert.deepEqual(Array.from(alerts, alert => alert.date), ["2026-12-17", "2026-12-18", "2026-12-20"]);
});

test("recorrências mensal e anual respeitam fins de mês e frequência", async () => {
  const elements = new Map();
  const root = {
    innerHTML: "",
    addEventListener() {},
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, fakeElement());
      return elements.get(selector);
    }
  };
  const fixtures = {
    aquarios: [], rotinas_historico_execucoes: [],
    rotinas: [
      { id: "m", tipo_rotina: "recorrente", titulo: "Mensal", status: "pendente",
        data_referencia: "2026-01-31", data_fim: null, frequencia_valor: 1, frequencia_unidade: "mensal" },
      { id: "a", tipo_rotina: "recorrente", titulo: "Anual", status: "pendente",
        data_referencia: "2024-02-29", data_fim: null, frequencia_valor: 1, frequencia_unidade: "anual" }
    ]
  };
  const supabase = { from(table) {
    return { select() { return this; }, eq() { return this; }, async order() { return { data: fixtures[table], error: null }; } };
  } };
  const module = await loadModule("../js/modules/rotinas.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": { modal() {}, run() {}, state: { user: { id: "user" } }, toast() {} },
    "./shared.js": { dateBR: value => value, esc: String, localDate: () => "2026-02-28" }
  }, { document: { querySelector: () => root } });
  await module.renderRotinas("2026-02-28");
  assert.match(elements.get("#routine-day-events").innerHTML, /Mensal/);
  assert.match(elements.get("#routine-day-events").innerHTML, /Anual/);
  await module.renderRotinas("2026-03-31");
  assert.match(elements.get("#routine-day-events").innerHTML, /Mensal/);
  assert.doesNotMatch(elements.get("#routine-day-events").innerHTML, /Anual/);
});

test("financeiro filtra aquário e despesas pelo mês correto", async () => {
  const elements = new Map();
  const root = {
    innerHTML: "",
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, fakeElement());
      return elements.get(selector);
    }
  };
  const fixtures = {
    aquarios: [{ id: "a", custo_aquisicao: 100 }, { id: "b", custo_aquisicao: 200 }],
    itens: [
      { id: "item", aquario_id: "b", subcategoria_item: "Filtro", data_compra: "2026-11-02", custo_aquisicao: 120, quantidade_compra: 4, catalogo_itens: { usa_energia: true }, potencia_watts: 10, horas_uso_dia: 24 },
      { id: "outro", aquario_id: "a", subcategoria_item: "Pedra", data_compra: "2026-11-02", custo_aquisicao: 30, quantidade_compra: 2, catalogo_itens: { usa_energia: false } },
      { id: "desmarcado", aquario_id: null, subcategoria_item: "Antigo", custo_aquisicao: 0, quantidade_compra: 1, catalogo_itens: { usa_energia: false }, potencia_watts: 100, horas_uso_dia: 24 }
    ],
    itens_energia_aquarios: [
      { item_id: "item", posicao: 1, aquario_id: "a" },
      { item_id: "item", posicao: 2, aquario_id: "a" },
      { item_id: "item", posicao: 3, aquario_id: "b" },
      { item_id: "item", posicao: 4, aquario_id: null },
      { item_id: "desmarcado", posicao: 1, aquario_id: "a" }
    ],
    fauna: [{ aquario_id: "a", custo_total: 10 }, { aquario_id: "b", custo_total: 500 }],
    fauna_entradas: [{ aquario_id: "a", custo_total: 20 }, { aquario_id: "b", custo_total: 600 }],
    custos_manutencao: [
      { aquario_id: "a", data_custo: "2026-11-02", valor: 8 },
      { aquario_id: "a", data_custo: "2026-12-01", valor: 80 }
    ],
    user_settings: { tarifa_kwh: 1, moeda: "BRL" }
  };
  let writeError = null;
  const requestedTables = [];
  const supabase = {
    from(table) {
      requestedTables.push(table);
      return {
        select() { return this; },
        order() { return this; },
        in() { return this; },
        maybeSingle() { return this; },
        insert() { return Promise.resolve({ error: writeError }); },
        then(resolve, reject) { return Promise.resolve({ data: fixtures[table], error: null }).then(resolve, reject); }
      };
    }
  };
  let form;
  const module = await loadModule("../js/modules/financeiro.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": { run: action => action(), toast() {} },
    "./shared.js": {
      aquariumOptions: async () => [{ id: "a", nome: "A" }, { id: "b", nome: "B" }],
      brl: value => `R$ ${Number(value)}`,
      dateBR: value => value,
      esc: value => String(value ?? ""),
      attachCatalogManager() {}, enhanceCatalogSelect() {}, openCatalogList() {},
      fetchCatalogOptions: async () => [],
      formModal: async options => { form = options; },
      localDate: () => "2026-11-26"
    }
  }, { document: { querySelector: () => root } });

  await module.renderFinanceiro();
  assert.match(root.innerHTML, /<h1>Financeiro<\/h1>/);
  assert.doesNotMatch(root.innerHTML, /Financeiro & Rotinas|Rotinas de manutenção/);
  assert.equal(requestedTables.includes("cronogramas_manutencao"), false);
  assert.equal(requestedTables.some(table => /itens_(unidades|estoque|historico)/.test(table)), false);
  const filter = elements.get("#finance-aquarium");
  assert.match(filter.innerHTML, /Todos os aquários[\s\S]*>A<\/option>[\s\S]*>B<\/option>/);
  assert.match(elements.get("#finance-kpis").innerHTML, /Investido em fauna<\/span><strong>R\$ 1130/);
  assert.match(elements.get("#finance-kpis").innerHTML, /Investido em aquários e itens<\/span><strong>R\$ 450/);
  assert.match(elements.get("#finance-kpis").innerHTML, /21\.60 kWh/);
  assert.doesNotMatch(elements.get("#energy-rows").innerHTML, /Antigo|Filtro · 4/);
  filter.value = "a";
  filter.onchange();
  const kpis = elements.get("#finance-kpis").innerHTML;
  assert.match(kpis, /Investido em aquários e itens<\/span><strong>R\$ 190/);
  assert.match(kpis, /Investido em fauna<\/span><strong>R\$ 30/);
  assert.match(kpis, /Despesas neste mês<\/span><strong>R\$ 98/);
  assert.match(kpis, /14\.40 kWh/);
  assert.match(elements.get("#energy-rows").innerHTML, /Filtro · 1/);
  filter.value = "b";
  filter.onchange();
  assert.match(elements.get("#finance-kpis").innerHTML, /Investido em fauna<\/span><strong>R\$ 1100/);
  assert.match(elements.get("#finance-kpis").innerHTML, /Investido em aquários e itens<\/span><strong>R\$ 230/);
  assert.match(elements.get("#energy-rows").innerHTML, /Filtro · 3/);
  assert.doesNotMatch(elements.get("#energy-rows").innerHTML, /Filtro · 1/);
  assert.doesNotMatch(elements.get("#cost-rows").innerHTML, /2026-11-02/);
  filter.value = "";
  filter.onchange();
  assert.match(elements.get("#finance-kpis").innerHTML, /Investido em fauna<\/span><strong>R\$ 1130/);

  filter.value = "a";
  filter.onchange();
  await elements.get("#cost-add").onclick();
  let removed = false;
  const modal = { remove() { removed = true; } };
  writeError = new Error("Falha ao salvar");
  await assert.rejects(form.onSave({ valor: "1" }, {}, modal), /Falha ao salvar/);
  assert.equal(removed, false);
  writeError = null;
  fixtures.itens_energia_aquarios[0].aquario_id = null;
  await form.onSave({ valor: "1" }, {}, modal);
  assert.equal(removed, true);
  assert.match(elements.get("#finance-kpis").innerHTML, /Investido em fauna<\/span><strong>R\$ 30/);
  assert.match(elements.get("#finance-kpis").innerHTML, /Investido em aquários e itens<\/span><strong>R\$ 160/);
  assert.match(elements.get("#finance-kpis").innerHTML, /7\.20 kWh/);
});

test("energia dos aquários considera alocações e a configuração atual do catálogo", async () => {
  const elements = new Map();
  const grid = {
    ...fakeElement(),
    dataset: {},
    addEventListener(name, callback) { this[name] = callback; }
  };
  elements.set("#aquarium-grid", grid);
  const columnControl = () => ({
    ...fakeElement(), attributes: {}, listeners: {}, hidden: false,
    setAttribute(name, value) { this.attributes[name] = value; },
    removeAttribute(name) { delete this.attributes[name]; },
    addEventListener(name, callback) { this.listeners[name] = callback; },
    focus() {}, select() {}, contains() { return false; }
  });
  const columnOptions = ["1", "2", "3"].map(value => ({
    ...columnControl(), id: `aquarium-columns-option-${value}`, dataset: { columns: value },
    textContent: `${value} ${value === "1" ? "bloco" : "blocos"}`,
    classList: { add() {}, remove() {} }, scrollIntoView() {}
  }));
  const columnInput = columnControl();
  const columnPopup = columnControl();
  const columnList = { ...columnControl(), querySelectorAll: () => columnOptions };
  const columnPicker = { ...columnControl(), value: "", dispatchEvent(event) { this.onchange(event); } };
  elements.set("#aquarium-columns", columnPicker);
  elements.set("#aquarium-columns-input", columnInput);
  elements.set("#aquarium-columns-options", columnList);
  elements.set(".aquarium-columns-popup", columnPopup);
  elements.set(".aquarium-columns-empty", columnControl());
  elements.set(".aquarium-columns-toggle", columnControl());
  elements.set(".aquarium-columns-combobox", columnControl());
  const root = {
    innerHTML: "",
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, { ...fakeElement(), value: "" });
      return elements.get(selector);
    }
  };
  const aquarium = {
    id: "a", nome: "A", categoria_agua: "doce", status: "ativo",
    comprimento_cm: 40, largura_cm: 30, altura_cm: 30, tipo_filtragem: "Sump", custo_aquisicao: 0
  };
  const fixtures = {
    aquarios: [aquarium], fauna_saldos: [{ aquario_id: "a", quantidade: 7 }], parametros_agua: [], custos_manutencao: [],
    user_settings: [{ user_id: "user", tarifa_kwh: 1 }],
    itens: [
      { id: "i", aquario_id: "b", catalogo_itens: { usa_energia: true }, potencia_watts: 10, horas_uso_dia: 24 },
      { id: "n", aquario_id: "a", catalogo_itens: { usa_energia: false }, potencia_watts: 100, horas_uso_dia: 24 }
    ],
    itens_energia_aquarios: [
      { item_id: "i", posicao: 1, aquario_id: "a" },
      { item_id: "i", posicao: 2, aquario_id: "a" },
      { item_id: "i", posicao: 3, aquario_id: "b" },
      { item_id: "i", posicao: 4, aquario_id: null },
      { item_id: "n", posicao: 1, aquario_id: "a" }
    ]
  };
  const supabase = {
    from(table) {
      const filters = [];
      const data = () => fixtures[table].filter(row => filters.every(([key, value]) => row[key] === value));
      return {
        select() { return this; },
        order() { return this; },
        eq(key, value) { filters.push([key, value]); return this; },
        async maybeSingle() { return { data: data()[0] || null, error: null }; },
        async single() { return { data: data()[0] || null, error: null }; },
        then(resolve, reject) { return Promise.resolve({ data: data(), error: null }).then(resolve, reject); }
      };
    }
  };
  let detailBody = "";
  let rangeBody = "";
  let detailsModal;
  let rangesModal;
  let rangeForm;
  const modalTitles = [];
  const state = { user: { id: "user" } };
  let navigation;
  const makeModal = () => {
    const controls = new Map();
    const tabs = ["fauna", "itens", "parametros"].map(tab => ({ dataset: { tabLink: tab } }));
    return {
      classList: { add() {} },
      removed: false,
      remove() { this.removed = true; },
      querySelector(selector) {
        if (!controls.has(selector)) controls.set(selector, fakeElement());
        return controls.get(selector);
      },
      querySelectorAll: selector => selector === "[data-tab-link]" ? tabs : []
    };
  };
  let savedColumns;
  const module = await loadModule("../js/modules/aquarios.js", {
    "../supabaseClient.js": { supabase, BUCKET: "", deleteMedia() {}, uploadMedia() {}, signedMediaUrl() {} },
    "../app.js": {
      modal(title, body) {
        modalTitles.push(title);
        if (title.startsWith("Faixas ideais")) {
          rangeBody = body;
          rangesModal = makeModal();
          return rangesModal;
        }
        detailBody = body;
        detailsModal = makeModal();
        return detailsModal;
      },
      navigateToAquarium: (tab, id) => { navigation = { tab, id }; },
      run: action => action(), state, toast() {}
    },
    "./shared.js": {
      aquariumOptions: async () => [], attachImagePreview() {}, brl: value => `R$ ${Number(value)}`,
      dateBR: value => value || "—", esc: value => String(value ?? ""),
      fetchRows: async () => [{ id: "r", aquario_id: "a", parametro_chave: "ph", valor_min: 6.5, valor_max: 7.5 }],
      fetchWaterParameters: async () => [
        { chave: "ph", nome: "pH do catálogo" }, { chave: "temperatura", nome: "Temperatura (°C)" },
        { chave: "cloro", nome: "Cloro", legado: false }
      ],
      formModal: async options => { rangeForm = options; return { querySelector: () => null }; }, localDate() {}
    }
  }, {
    document: { querySelector: () => root },
    localStorage: { getItem: () => null, setItem(_key, value) { savedColumns = value; } },
    Event: class { constructor(type) { this.type = type; } }
  });
  await module.renderAquarios();
  assert.equal(columnInput.value, "3 Blocos");
  columnInput.listeners.focus();
  columnInput.value = "2";
  columnInput.listeners.input();
  assert.equal(columnOptions[0].hidden, true);
  assert.equal(columnOptions[1].hidden, false);
  const columnKey = key => columnInput.listeners.keydown({ key, preventDefault() {}, stopPropagation() {} });
  columnKey("ArrowDown");
  assert.equal(columnInput.attributes["aria-activedescendant"], "aquarium-columns-option-2");
  columnKey("Enter");
  assert.equal(columnPicker.value, "2");
  assert.equal(savedColumns, "2");
  assert.equal(grid.dataset.columns, "2");
  assert.equal(columnPopup.hidden, true);
  columnInput.listeners.focus();
  columnInput.value = "não existe";
  columnInput.listeners.input();
  columnKey("Escape");
  assert.equal(columnInput.value, "2 Blocos");
  assert.match(grid.innerHTML, /Fauna ativa<\/small><strong>7<\/strong>/);
  assert.match(grid.innerHTML, /R\$ 14\.4/);
  assert.match(grid.innerHTML, /14\.40 kWh/);
  assert.match(grid.innerHTML, /class="aquarium-detail-trigger" data-detail="a"/);
  assert.match(grid.innerHTML, /aquarium-status[\s\S]*data-edit="a"[\s\S]*data-delete="a"/);
  grid.click({ target: { closest: selector => selector === "[data-edit]" ? { dataset: { edit: "a" } } : null } });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(rangeForm.title, "Editar aquário");
  assert.equal(modalTitles.length, 0);
  grid.click({ target: { closest: selector => selector === "[data-delete]" ? { dataset: { delete: "a" } } : null } });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(modalTitles[0], "Excluir A");
  grid.click({ target: { closest: selector => selector === "[data-detail]" ? { dataset: { detail: "a" } } : null } });
  await new Promise(resolve => setImmediate(resolve));
  assert.match(detailBody, /R\$ 14\.4 \/ mês/);
  assert.match(detailsModal.querySelector(".modalhead h2").innerHTML, /status-ativo">Ativo/);
  assert.match(detailBody, /Observações/);
  assert.match(detailBody, /id="details-gallery"[^>]*>[\s\S]*? Galeria<\/button>/);
  assert.doesNotMatch(detailBody, />Ver (fauna|itens|parâmetros)</);
  await detailsModal.querySelector("#details-ranges").onclick();
  assert.match(rangeBody, /pH do catálogo/);
  await rangesModal.querySelector("#range-add").onclick();
  assert.ok(rangeForm.fields[0].options.some(option => option.value === "cloro" && option.label === "Cloro"));
  for (const tab of ["fauna", "itens", "parametros"]) {
    const currentDetails = detailsModal;
    currentDetails.querySelectorAll("[data-tab-link]").find(button => button.dataset.tabLink === tab).onclick();
    assert.equal(currentDetails.removed, true);
    assert.deepEqual(navigation, { tab, id: "a" });
    if (tab !== "parametros") {
      grid.click({ target: { closest: selector => selector === "[data-detail]" ? { dataset: { detail: "a" } } : null } });
      await new Promise(resolve => setImmediate(resolve));
    }
  }
});

test("catálogo de parâmetros é carregado do banco na ordem configurada e informa erros", async () => {
  const rows = [{ chave: "cloro", nome: "Cloro", ordem: 16, legado: false }];
  let failure = null;
  let ordering;
  const supabase = { from(table) {
    assert.equal(table, "catalogo_parametros_agua");
    return {
      select() { return this; },
      async order(column, options) {
        ordering = [column, options.ascending];
        return { data: rows, error: failure };
      }
    };
  } };
  const module = await loadModule("../js/modules/shared.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": { modal() {}, run() {}, state: {}, toast() {} }
  });
  assert.equal(await module.fetchWaterParameters(), rows);
  assert.deepEqual(ordering, ["ordem", true]);
  failure = new Error("Falha ao carregar catálogo");
  await assert.rejects(module.fetchWaterParameters(), /Falha ao carregar catálogo/);
});

test("parâmetros validam medição e período personalizado preservando dados legados", async () => {
    const catalog = [
      { chave: "ph", nome: "pH", legado: false },
      { chave: "oxigenio_dissolvido", nome: "Oxigênio Dissolvido", legado: false },
      { chave: "cloro", nome: "Cloro", legado: false },
      { chave: "reserva_alcalina", nome: "Reserva alcalina", legado: true }
    ];
    const elements = new Map();
    const root = {
      innerHTML: "",
      querySelector(selector) {
        if (!elements.has(selector)) {
          let html = "";
          const element = {
            ...fakeElement(), value: "", hidden: false,
            set innerHTML(value) {
              html = value;
              if (selector === "#chart-parameter") this.value = value.match(/<option value="([^"]+)"/)?.[1] || "";
            },
            get innerHTML() { return html; }
          };
          if (selector === "#chart-period") element.value = "10";
          elements.set(selector, element);
        }
        return elements.get(selector);
      }
    };
    const rows = [
      { id: "2", aquario_id: "a", data_hora: "2026-01-02T12:00:00", ph: 8 },
      { id: "1", aquario_id: "a", data_hora: "2025-01-01T12:00:00", ph: 7, reserva_alcalina: 2 }
    ];
    let inserted;
    const supabase = {
      from(table) {
        return {
          select() { return this; }, order() { return this; }, eq() { return this; },
          insert(payload) { inserted = payload; return Promise.resolve({ error: null }); },
          then(resolve, reject) {
            return Promise.resolve({ data: table === "parametros_agua" ? rows : [], error: null }).then(resolve, reject);
          }
        };
      }
    };
    let form;
    let chart;
    let order;
    const module = await loadModule("../js/modules/parametros.js", {
      "../supabaseClient.js": { supabase },
      "../app.js": { run: action => action(), toast() {} },
      "./shared.js": {
        aquariumOptions: async value => { order = value; return [{ id: "a", nome: "Primeiro" }, { id: "b", nome: "Segundo" }]; },
        esc: value => String(value ?? ""), formModal: async options => { form = options; },
        localDate: date => {
          const d = date || new Date();
          return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
        },
        fetchWaterParameters: async () => catalog
      }
    }, {
      document: { querySelector: () => root },
      Date: class extends Date {
        constructor(...args) { super(...(args.length ? args : [2026, 0, 15, 12])); }
      },
      window: { Chart: class { constructor(_canvas, config) { chart = config; } destroy() {} } }
    });
    await module.renderParametros();
    assert.equal(order, "created_at");
    assert.equal(elements.get("#parameter-aquarium").value, "a");
    assert.equal(elements.get("#chart-parameter").value, "ph");
    assert.match(elements.get("#measurement-head").innerHTML, /Oxigênio Dissolvido/);
    assert.match(elements.get("#measurement-head").innerHTML, /Cloro/);
    assert.match(elements.get("#measurement-head").innerHTML, /Reserva alcalina/);

    await elements.get("#measurement-add").onclick();
    assert.equal(form.record.aquario_id, undefined);
    assert.equal(form.fields[0].required, true);
    assert.deepEqual(Array.from(form.fields.slice(2, -1), field => field.name), ["ph", "oxigenio_dissolvido", "cloro"]);
    const modal = { remove() {} };
    const base = { aquario_id: "a", data_hora: "2026-01-02T12:00", observacoes: "teste" };
    await assert.rejects(form.onSave(base, {}, modal), /ao menos um parâmetro/);
    await assert.rejects(form.onSave({ ...base, aquario_id: "", ph: "7" }, {}, modal), /Selecione um aquário/);
    await form.onSave({ ...base, aquario_id: "b", cloro: "0" }, {}, modal);
    assert.equal(inserted.aquario_id, "b");
    assert.equal(inserted.cloro, "0");

    elements.get("#chart-period").value = "custom";
    elements.get("#chart-period").onchange();
    assert.equal(elements.get("#start-field").hidden, false);
    assert.equal(elements.get("#chart-start").value, "2025-12-16");
    assert.equal(elements.get("#chart-end").value, "2026-01-15");
    assert.equal(elements.get("#period-error").hidden, true);
    elements.get("#chart-start").value = "";
    elements.get("#chart-start").onchange();
    assert.match(elements.get("#period-error").textContent, /Informe as datas/);
    elements.get("#chart-start").value = "2025-01-01";
    elements.get("#chart-end").value = "2026-01-02";
    elements.get("#chart-end").onchange();
    assert.equal(elements.get("#period-error").hidden, true);
    assert.deepEqual(Array.from(chart.data.datasets[0].data), [7, 8]);
    elements.get("#chart-end").value = "2026-01-03";
    elements.get("#chart-end").onchange();
    assert.match(elements.get("#period-error").textContent, /366 dias/);
    elements.get("#chart-end").value = "2024-12-31";
    elements.get("#chart-end").onchange();
    assert.equal(elements.get("#period-error").hidden, false);
    await module.renderParametros("b");
    assert.equal(elements.get("#parameter-aquarium").value, "b");
    await module.renderParametros("inexistente");
    assert.equal(elements.get("#parameter-aquarium").value, "a");
});

test("fauna agrupa por nome, categoria e nome científico sem misturar espécies", async () => {
  const module = await loadModule("../js/modules/fauna.js", {
    "../supabaseClient.js": { supabase: {}, deleteMedia() {}, signedMediaUrl() {}, uploadMedia() {} },
    "../app.js": { modal() {}, run() {}, setAquariumContext() {}, state: {}, toast() {} },
    "./shared.js": { aquariumOptions() {}, attachFilterToggle() {}, attachImagePreview() {}, brl() {}, dateBR() {}, esc() {}, formModal() {}, localDate() {} }
  });
  const records = [
    { id: "a", categoria_fauna: "peixe", nome_popular: "Lambari", especie_cientifica: "Astyanax lacustris" },
    { id: "b", categoria_fauna: "peixe", nome_popular: " lambari ", especie_cientifica: "ASTYANAX  LACUSTRIS" },
    { id: "c", categoria_fauna: "peixe", nome_popular: "Lambari", especie_cientifica: "Outra espécie" },
    { id: "d", categoria_fauna: "peixe", nome_popular: "Lambari", especie_cientifica: null },
    { id: "e", categoria_fauna: "planta", nome_popular: "Lambari", especie_cientifica: "Astyanax lacustris" }
  ];
  const groups = module.groupFauna(records);
  assert.equal(groups.length, 4);
  assert.deepEqual(Array.from(groups[0].records, row => row.id), ["a", "b"]);
  assert.notEqual(module.faunaGroupKey(records[0]), module.faunaGroupKey(records[2]));
  assert.notEqual(module.faunaGroupKey(records[0]), module.faunaGroupKey(records[3]));
  assert.notEqual(module.faunaGroupKey(records[0]), module.faunaGroupKey(records[4]));
});

test("fauna usa saldo agregado e apresenta aquários, entradas e movimentações", async () => {
  const elements = new Map();
  const root = {
    innerHTML: "",
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, {
        value: "", innerHTML: "", listeners: {},
        addEventListener(name, callback) { this.listeners[name] = callback; }
      });
      return elements.get(selector);
    }
  };
  const fixtures = {
    fauna_grupos: [{ id: "g", nome_popular: "Lambari", especie_cientifica: "Astyanax", categoria_fauna: "peixe" }],
    fauna_saldos: [{ grupo_id: "g", aquario_id: "1", quantidade: 2 }, { grupo_id: "g", aquario_id: "2", quantidade: 3 }],
    fauna_entradas: [{ id: "e", grupo_id: "g", aquario_nome: "Azul", quantidade: 5, tipo_entrada: "compra",
      data_entrada: "2026-01-01", created_at: "2026-01-01", custo_unitario: 10, custo_total: 50, movimentada: true }],
    fauna_movimentos: [{ grupo_id: "g", tipo: "transferencia", quantidade: 3, origem_nome: "Azul", destino_nome: "Verde",
      data_movimento: "2026-02-03", registrado_em: "2026-02-03" }],
    fauna: [{ id: "old", grupo_id: "g", aquario_id: "1", status: "morto", quantidade: 1, data_entrada: "2025-01-01", custo_unitario: 2, custo_total: 2 }],
    fauna_movimentacoes_log: [{ fauna_id: "old", tipo_evento: "baixa_morte", quantidade_movimentada: 1, registrado_em: "2025-02-01" }]
  };
  const supabase = { from(table) {
    const query = {
      select() { return this; },
      in(_column, ids) { this.ids = ids; return this; },
      order() { return this; },
      then(resolve, reject) {
        const data = this.ids ? fixtures[table].filter(row => this.ids.includes(row.fauna_id)) : fixtures[table];
        return Promise.resolve({ data, error: null }).then(resolve, reject);
      }
    };
    return query;
  } };
  const detail = { innerHTML: "" };
  let modalClick;
  let latestRun;
  const module = await loadModule("../js/modules/fauna.js", {
    "../supabaseClient.js": { supabase, deleteMedia() {}, signedMediaUrl() {}, uploadMedia() {} },
    "../app.js": {
      modal: () => ({ isConnected: true, querySelector: () => detail, addEventListener(_name, listener) { modalClick = listener; } }),
      run: action => { latestRun = Promise.resolve().then(action); return latestRun; },
      setAquariumContext() {}, state: { aquarioId: "" }, toast() {}
    },
    "./shared.js": {
      aquariumOptions: async () => [{ id: "1", nome: "Azul" }, { id: "2", nome: "Verde" }],
      attachFilterToggle() {}, attachImagePreview() {}, brl: value => String(value), dateBR: value => value,
      esc: value => String(value ?? ""), formModal() {}, localDate() {}
    }
  }, { document: { querySelector: () => root } });
  await module.renderFauna();
  assert.match(root.innerHTML, /id="fauna-filter-toggle"[^>]*aria-expanded="false"[^>]*aria-controls="fauna-filters"/);
  assert.match(root.innerHTML, /id="fauna-filters" hidden/);
  const grid = elements.get("#fauna-cards");
  assert.match(grid.innerHTML, /5<\/strong> ativos no total/);
  assert.equal((grid.innerHTML.match(/data-fauna-group=/g) || []).length, 1);
  elements.get("#fauna-aquarium").value = "1";
  elements.get("#fauna-aquarium").onchange();
  await latestRun;
  assert.match(grid.innerHTML, /2<\/strong> ativos neste aquário/);
  await module.renderFauna("2");
  assert.equal(elements.get("#fauna-aquarium").value, "2");
  assert.match(grid.innerHTML, /3<\/strong> ativos neste aquário/);
  await module.renderFauna();
  assert.equal(elements.get("#fauna-aquarium").value, "");
  assert.match(grid.innerHTML, /5<\/strong> ativos no total/);

  grid.listeners.click({ target: { closest: () => ({ dataset: { faunaGroup: "0" } }) } });
  await latestRun;
  assert.match(detail.innerHTML, /Total: <strong>5/);
  assert.match(detail.innerHTML, /Azul/);
  assert.match(detail.innerHTML, /Verde/);
  assert.match(detail.innerHTML, /data-action="transfer"/);
  assert.match(detail.innerHTML, /data-action="discharge"/);
  const changeTab = async tab => {
    modalClick({ target: { closest: selector => selector === "[data-tab]" ? { dataset: { tab } } : null } });
    await latestRun;
  };
  await changeTab("entradas");
  assert.match(detail.innerHTML, /2026-01-01/);
  assert.match(detail.innerHTML, /Unitário: 10 · Total: 50/);
  assert.match(detail.innerHTML, /data-delete-entry="e"[^>]*disabled/);
  assert.match(detail.innerHTML, /não representam necessariamente entradas/);
  await changeTab("movimentacoes");
  assert.match(detail.innerHTML, /Transferência/);
  assert.match(detail.innerHTML, /Origem: Azul/);
  assert.match(detail.innerHTML, /Destino: Verde/);
  assert.match(detail.innerHTML, /Histórico anterior/);

  fixtures.fauna_grupos.unshift(
    { id: "h", nome_popular: "Histórico", categoria_fauna: "peixe" },
    { id: "outro", nome_popular: "Outro aquário", categoria_fauna: "peixe" }
  );
  fixtures.fauna_saldos.push({ grupo_id: "outro", aquario_id: "2", quantidade: 1 });
  fixtures.fauna_movimentos.push(
    { grupo_id: "h", aquario_origem_id: "1", status: "morto", tipo: "baixa", data_movimento: "2026-03-01", registrado_em: "2026-03-01" },
    { grupo_id: "outro", aquario_origem_id: "1", tipo: "transferencia", data_movimento: "2026-03-01", registrado_em: "2026-03-01" }
  );
  await module.renderFauna();
  assert.ok(grid.innerHTML.indexOf("Outro aquário") < grid.innerHTML.indexOf("Lambari"));
  assert.ok(grid.innerHTML.indexOf("Lambari") < grid.innerHTML.indexOf("Histórico</strong>"));
  assert.match(grid.innerHTML, /fauna-card--historical[\s\S]*fauna-card-status">Histórico[\s\S]*Nenhum ativo[\s\S]*Ver detalhes/);
  assert.doesNotMatch(grid.innerHTML, />0<\/strong> ativos/);

  elements.get("#fauna-aquarium").value = "1";
  elements.get("#fauna-aquarium").onchange();
  await latestRun;
  assert.ok(grid.innerHTML.indexOf("Lambari") < grid.innerHTML.indexOf("Histórico</strong>"));
  assert.ok(grid.innerHTML.indexOf("Histórico</strong>") < grid.innerHTML.indexOf("Outro aquário"));
  assert.equal((grid.innerHTML.match(/fauna-card--historical/g) || []).length, 2);
  grid.listeners.click({ target: { closest: () => ({ dataset: { faunaGroup: "1" } }) } });
  await latestRun;
  assert.match(detail.innerHTML, /Nenhum indivíduo ativo em aquários/);
  await changeTab("movimentacoes");
  assert.match(detail.innerHTML, /Baixa/);

  elements.get("#fauna-status").value = "ativo";
  elements.get("#fauna-status").onchange();
  await latestRun;
  assert.doesNotMatch(grid.innerHTML, /fauna-card--historical/);
  assert.match(grid.innerHTML, /Lambari/);
});

test("seletor pesquisável mostra opções e mantém validação e identificador do aquário", async () => {
  const field = { classList: { add() {} } };
  const input = {
    id: "aquario", value: "Recife", dataset: { searchSelect: "aquario_id" }, listeners: {}, attributes: {},
    setAttribute(name, value) { this.attributes[name] = value; },
    removeAttribute(name) { delete this.attributes[name]; },
    setCustomValidity(message) { this.validationMessage = message; },
    addEventListener(name, callback) { (this.listeners[name] ||= []).push(callback); },
    emit(name, event = {}) { (this.listeners[name] || []).forEach(callback => callback(event)); },
    dispatchEvent(event) { this.emit(event.type, event); },
    closest() { return field; },
    after(list) { this.list = list; },
    select() {}
  };
  const hidden = { value: "r" };
  const button = { dataset: {}, textContent: "Salvar", isConnected: true };
  const form = {
    elements: { namedItem: () => hidden },
    querySelector: () => button,
    reportValidity: () => !input.validationMessage,
    addEventListener(name, callback) { this[name] = callback; }
  };
  let saved;
  const module = await loadModule("../js/modules/shared.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": {
      modal: () => ({ querySelector: () => form, querySelectorAll: () => [input] }),
      run: action => action(), state: {}, toast() {}
    }
  }, {
    document: { createElement: () => ({
      innerHTML: "", hidden: false, listeners: {},
      setAttribute() {},
      addEventListener(name, callback) { this.listeners[name] = callback; },
      querySelectorAll: () => []
    }) },
    Event: class { constructor(type) { this.type = type; } }
  });
  await module.formModal({
    title: "Teste",
    fields: [{ name: "aquario_id", label: "Aquário", type: "search-select", options: [
      { value: "r", label: "Recife" }, { value: "d", label: "Água doce" }
    ] }],
    record: { aquario_id: "r" },
    onSave: values => { saved = values; }
  });
  input.emit("click");
  assert.match(input.list.innerHTML, /Recife/);
  assert.match(input.list.innerHTML, /Água doce/);
  assert.equal(hidden.value, "r");

  input.value = "agua";
  input.emit("input");
  assert.match(input.list.innerHTML, /Água doce/);
  assert.doesNotMatch(input.list.innerHTML, /Recife/);
  assert.equal(hidden.value, "");
  assert.equal(input.validationMessage, "Selecione uma opção da lista.");
  await form.submit({ preventDefault() {} });
  assert.equal(saved, undefined);

  input.list.listeners.click({ target: { closest: () => ({ dataset: { optionIndex: "0" } }) } });
  assert.equal(input.value, "Água doce");
  assert.equal(hidden.value, "d");
  assert.equal(input.validationMessage, "");
  await form.submit({ preventDefault() {} });
  assert.equal(saved.aquario_id, "d");

  input.value = "";
  input.emit("input");
  await form.submit({ preventDefault() {} });
  assert.equal(saved.aquario_id, null);
});

test("itens agrupam por grupo e item, separando unidades", async () => {
  const module = await loadModule("../js/modules/itens.js", {
    "../supabaseClient.js": { supabase: {}, deleteMedia() {}, signedMediaUrl() {}, uploadMedia() {} },
    "../app.js": { modal() {}, run() {}, setAquariumContext() {}, state: {}, toast() {} },
    "./shared.js": { aquariumOptions() {}, attachCatalogManager() {}, attachFilterToggle() {}, enhanceCatalogSelect() {}, openCatalogList() {}, attachImagePreview() {}, brl() {}, dateBR() {}, esc() {}, fetchCatalogOptions: async () => [], formModal() {}, localDate() {}, normalizeSuggestion() {} },
    "./patrimonio.js": { openPatrimonio() {} }
  });
  const base = { grupo_item: "alimentacao", subcategoria_item: "Flocos" };
  const groups = module.groupItems([
    { ...base, marca: "A", quantidade_compra: 2, quantidade_atual: 0, unidade_medida: "un" },
    { ...base, subcategoria_item: "FLOCOS", marca: "B", quantidade_compra: 3, unidade_medida: "un" },
    { ...base, quantidade_compra: 0.5, unidade_medida: "kg" },
    { ...base, subcategoria_item: "Artêmia salina", quantidade_compra: 1, unidade_medida: "un" }
  ]);
  assert.equal(groups.length, 2);
  assert.equal(groups[0].records.length, 3);
  assert.equal(module.itemBalances(groups[0].records), "5 un · 0.5 kg");
});

test("gerenciador de itens salva unidade, validade e energia por item", async () => {
  const rows = {
    grupos_itens: [{ id: "g", nome: "Equipamentos" }],
    catalogo_itens: [{ id: "i", grupo_id: "g", nome: "Aquecedor", id_grandeza: 1, tem_validade: true, usa_energia: false }],
    grandezas: [
      { id: 1, sigla: "UN", rotulo: "Unidade (UN)", ativo: true },
      { id: 2, sigla: "KG", rotulo: "Quilograma (KG)", ativo: true }
    ],
    marcas: [], fornecedores: []
  };
  const calls = [];
  const supabase = {
    from(table) {
      return { select() { return this; }, order() { return Promise.resolve({ data: rows[table], error: null }); } };
    },
    async rpc(name, args) {
      calls.push({ name, args });
      return { data: "novo", error: null };
    }
  };
  let list;
  let form;
  const module = await loadModule("../js/modules/itens.js", {
    "../supabaseClient.js": { supabase, deleteMedia() {}, signedMediaUrl() {}, uploadMedia() {} },
    "../app.js": { modal() {}, run() {}, toast() {} },
    "./shared.js": {
      aquariumOptions() {}, attachCatalogManager() {}, attachFilterToggle() {}, attachImagePreview() {},
      brl() {}, dateBR() {}, enhanceCatalogSelect() {}, esc() {}, fetchCatalogOptions() {},
      formModal: options => { form = options; }, localDate() {}, normalizeSuggestion() {},
      openCatalogList: options => { list = options; }
    },
    "./patrimonio.js": { openPatrimonio() {} }
  }, { document: { querySelectorAll: () => [] } }, "\nexport { loadItemCatalogs, openTaxonomyManager };");
  await module.loadItemCatalogs();
  module.openTaxonomyManager("item", "g");
  assert.equal(list.rows[0].label, "Aquecedor - UN");
  list.onAdd({ remove() {} });
  assert.equal(form.record.grupo_id, "g");
  const unit = form.fields.find(field => field.name === "id_grandeza");
  assert.equal(unit.required, true);
  assert.equal(unit.type, "search-select");
  assert.equal(unit.options[1].label, "Quilograma (KG)");
  assert.equal(form.fields.find(field => field.name === "tem_validade").type, "switch");
  assert.equal(form.fields.find(field => field.name === "usa_energia").value, false);
  await assert.rejects(() => form.onSave({ nome: "Filtro", grupo_id: "g" }, {}, {}), /unidade de medida/);
  assert.equal(calls.length, 0);
  await form.onSave({ nome: "Filtro", grupo_id: "g", id_grandeza: "2", tem_validade: false, usa_energia: true }, {}, { remove() {} });
  assert.equal(calls[0].name, "salvar_item_catalogo_com_grandeza");
  assert.equal(calls[0].args.p_id, null);
  assert.equal(calls[0].args.p_id_grandeza, "2");
  assert.equal(calls[0].args.p_tem_validade, false);
  assert.equal(calls[0].args.p_usa_energia, true);
  list.onEdit(list.rows[0], { remove() {} });
  assert.equal(form.record.nome, "Aquecedor");
  assert.equal(form.record.id_grandeza, 1);
  assert.equal(form.record.tem_validade, true);
  assert.equal(form.record.usa_energia, false);
  await form.onSave({ nome: "Aquecedor novo", id_grandeza: "2", tem_validade: true, usa_energia: false }, {}, { remove() {} });
  assert.equal(calls[1].args.p_id, "i");
  assert.equal(calls[1].args.p_id_grandeza, "2");
  assert.equal(calls[1].args.p_tem_validade, true);
  assert.equal(calls[1].args.p_usa_energia, false);
  module.openTaxonomyManager("grupo");
  list.onAdd({ remove() {} });
  assert.equal(form.fields.find(field => field.name === "id_grandeza").required, true);
  assert.equal(form.fields.some(field => field.name === "permite_validade"), false);
  await form.onSave({ nome: "Novo grupo", item: "Primeiro", id_grandeza: "1" }, {}, { remove() {} });
  assert.equal(calls[2].name, "criar_grupo_catalogo_com_grandeza");
  assert.equal(calls[2].args.p_permite_validade, false);
});

test("interruptores de formulário começam desligados e salvam booleanos", async () => {
  const controls = { tem_validade: { checked: false }, usa_energia: { checked: false } };
  const button = { dataset: {}, textContent: "Salvar", isConnected: true };
  const form = {
    elements: { namedItem: name => controls[name] },
    querySelector: () => button, reportValidity: () => true,
    addEventListener(name, callback) { this[name] = callback; }
  };
  let markup;
  let saved;
  const module = await loadModule("../js/modules/shared.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": {
      modal: (_title, body) => { markup = body; return { querySelector: () => form, querySelectorAll: () => [] }; },
      run: action => action(), state: {}, toast() {}
    }
  });
  await module.formModal({
    title: "Teste",
    fields: [
      { name: "tem_validade", label: "Controlar a validade desse item?", type: "switch", value: false },
      { name: "usa_energia", label: "Esse item usa energia?", type: "switch", value: false }
    ],
    onSave: values => { saved = values; }
  });
  assert.equal((markup.match(/role="switch"/g) || []).length, 2);
  assert.doesNotMatch(markup, / checked/);
  await form.submit({ preventDefault() {} });
  assert.equal(saved.tem_validade, false);
  assert.equal(saved.usa_energia, false);
  controls.tem_validade.checked = true;
  await form.submit({ preventDefault() {} });
  assert.equal(saved.tem_validade, true);
  assert.equal(saved.usa_energia, false);
});

test("item filtra aquários e salva a compra e seus vínculos de energia", async () => {
  const panels = [];
  const makeNode = tag => ({
    focus(options) { this.focused = options.preventScroll; },
    tag, children: [], hidden: false,
    append(...children) { children.forEach(child => { child.parent = this; this.children.push(child); }); },
    prepend(child) { child.parent = this; this.children.unshift(child); },
    querySelector(selector) {
      if (selector === "h3") return this.children.find(child => child.tag === "h3");
      if (selector === 'input[type="file"]') return { files: [], addEventListener() {} };
      return null;
    },
    querySelectorAll() {
      return this.children.flatMap(child => child.control ? [child.control] : child.querySelectorAll());
    }
  });
  const elements = new Map();
  const root = {
    innerHTML: "",
    querySelector(selector) {
      if (!elements.has(selector)) {
        elements.set(selector, {
          ...fakeElement(), value: "", hidden: false,
          setAttribute() {},
          addEventListener(name, callback) { this[name] = callback; }
        });
      }
      return elements.get(selector);
    },
    querySelectorAll: () => []
  };
  const items = [{
    id: "i", aquario_id: "a", subcategoria_item: "Cilindro", categoria: "equipamento", natureza_estoque: "fixo",
    grupo_catalogo_id: "g", item_catalogo_id: "ci",
    grupo_item: "equipamentos", controles_item: ["patrimonio"], quantidade_atual: 1,
    quantidade_compra: 1, data_compra: "2026-11-26", data_validade: "2027-01-01", custo_unitario: 0,
    unidade_medida: "un", status: "em_uso", custo_aquisicao: 0
  }];
  let saved;
  const catalogRows = {
    grupos_itens: [{ id: "g", chave: "equipamentos", nome: "Equipamentos", icone: "fa-plug", permite_validade: false }],
    catalogo_itens: [
      { id: "ci", grupo_id: "g", nome: "Cilindro", id_grandeza: 1, tem_validade: true, usa_energia: true },
      { id: "sem-energia", grupo_id: "g", nome: "Pedra", id_grandeza: 1, tem_validade: false, usa_energia: false }
    ],
    grandezas: [{ id: 1, sigla: "UN", rotulo: "Unidade (UN)", ativo: true }],
    marcas: [], fornecedores: [],
    itens_energia_aquarios: [{ item_id: "i", posicao: 1, aquario_id: "a" }]
  };
  const supabase = {
    from(table) {
      return {
        select() { return this; },
        order() { return this; },
        in() { return this; },
        eq() { return this; },
        then(resolve, reject) { return Promise.resolve({ data: table === "itens" ? items : catalogRows[table] || [], error: null }).then(resolve, reject); }
      };
    },
    async rpc(name, args) {
      saved = { name, ...args };
      return { data: "i", error: null };
    }
  };
  let form;
  let dialog;
  const module = await loadModule("../js/modules/itens.js", {
    "../supabaseClient.js": { supabase, deleteMedia() {}, signedMediaUrl() {}, uploadMedia() {} },
    "../app.js": { modal() {
      dialog = { querySelector: () => ({}), addEventListener(name, callback) { this[name] = callback; }, remove() {} };
      return dialog;
    }, run: action => action(), setAquariumContext() {}, state: { aquarioId: "" }, toast() {} },
    "./shared.js": {
      aquariumOptions: async () => [{ id: "a", nome: "A" }, { id: "b", nome: "B" }], attachCatalogManager() {}, attachFilterToggle() {}, enhanceCatalogSelect: () => ({ setAttribute() {}, addEventListener() {} }), openCatalogList() {}, attachImagePreview() {}, brl: value => `R$ ${value}`,
      dateBR: value => value, esc: value => String(value ?? ""), formModal: async options => { form = options; }, localDate() {},
      fetchCatalogOptions: async () => [],
      createSuggestionList() {}, normalizeSuggestion() {}
    },
    "./patrimonio.js": { openPatrimonio() {} }
  }, { document: { querySelector: () => root, createElement: makeNode } });
  await module.renderItens("b");
  assert.match(root.innerHTML, /id="item-filter-toggle"[^>]*aria-expanded="false"[^>]*aria-controls="item-filters"/);
  assert.match(root.innerHTML, /id="item-filters" hidden/);
  assert.equal(elements.get("#item-aquarium").value, "b");
  assert.doesNotMatch(elements.get("#item-rows").innerHTML, /Cilindro/);
  elements.get("#item-aquarium").value = "a";
  await elements.get("#item-aquarium").onchange();
  assert.match(elements.get("#item-rows").innerHTML, /Cilindro/);
  await module.renderItens();
  assert.equal(elements.get("#item-aquarium").value, "");
  elements.get(".inventory-results").click({
    target: { closest: () => ({ dataset: { itemGroupDetails: "0" } }) }
  });
  await new Promise(resolve => setImmediate(resolve));
  dialog.click({ target: { closest: () => ({ dataset: { edit: "i" } }) } });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(form.fields.some(field => field.name === "natureza_estoque"), false);
  assert.equal(form.fields.some(field => field.name === "status"), false);
  const controls = Object.fromEntries(form.fields.map(field => {
    const wrapper = makeNode("field");
    const control = {
      value: String(form.record[field.name] ?? field.value ?? ""), disabled: false, listeners: {},
      addEventListener(name, callback) { (this.listeners[name] ||= []).push(callback); },
      closest(selector) {
        if (selector === ".field") return wrapper;
        let parent = wrapper;
        while (parent) { if (parent.hidden) return parent; parent = parent.parent; }
        return null;
      },
      checkValidity() { return this.valid !== false; },
      reportValidity() { this.reported = true; }
    };
    wrapper.control = control;
    wrapper.insertAdjacentHTML = () => {};
    return [field.name, control];
  }));
  const grid = {
    querySelector(selector) { return controls[selector.match(/name="([^"]+)"/)[1]]; },
    append() {}, before(panel) { panels.push(panel); }, remove() {}
  };
  const saveButton = makeNode("button");
  const actions = {
    children: [saveButton],
    querySelector: () => saveButton,
    insertBefore(button, before) { this.children.splice(this.children.indexOf(before), 0, button); }
  };
  const itemDialog = { scrollTop: 300 };
  const formNode = {
    closest: selector => selector === ".modal" ? itemDialog : null,
    querySelector: selector => selector === ".formgrid" ? grid : actions,
    addEventListener(name, callback) { this[name] = callback; }
  };
  const aquariumSearch = {};
  form.onOpen({
    querySelector(selector) {
      if (selector === "form") return formNode;
      if (selector === ".formgrid") return grid;
      if (selector === '[data-search-select="aquario_id"]') return aquariumSearch;
      return controls[selector.match(/name="([^"]+)"/)[1]];
    }
  });
  const next = actions.children.find(button => button.textContent === "Próximo");
  assert.equal(next.hidden, false);
  assert.equal(saveButton.hidden, true);
  controls.item_catalogo_id.value = "sem-energia";
  controls.item_catalogo_id.listeners.change.forEach(callback => callback());
  assert.equal(next.hidden, true);
  assert.equal(saveButton.hidden, false);
  assert.equal(aquariumSearch.disabled, false);
  controls.item_catalogo_id.value = "ci";
  controls.item_catalogo_id.listeners.change.forEach(callback => callback());
  assert.equal(next.hidden, false);
  assert.equal(aquariumSearch.disabled, true);
  controls.quantidade_atual.valid = false;
  next.onclick();
  assert.equal(controls.quantidade_atual.reported, true);
  controls.quantidade_atual.valid = true;
  next.onclick();
  assert.equal(panels[1].querySelector("h3").textContent, "2. Consumo energético");
  assert.equal(itemDialog.scrollTop, 0);
  assert.equal(panels[1].querySelector("h3").focused, true);
  itemDialog.scrollTop = 200;
  actions.children.find(button => button.textContent === "Voltar").onclick();
  assert.equal(itemDialog.scrollTop, 0);
  next.onclick();
  const modalRoot = {
    querySelector: () => ({ files: [] }),
    querySelectorAll: () => [{ value: "b" }],
    remove() {}
  };
  const values = {
    grupo_catalogo_id: "g", item_catalogo_id: "ci",
    marca_id: null, fornecedor_id: null, custo_unitario: 0, custo_aquisicao: 0,
    quantidade_atual: 1, potencia_watts: "12", horas_uso_dia: "8",
    data_validade: "2027-02-01"
  };
  await form.onSave({ ...values }, form.record, modalRoot);
  assert.equal(saved.name, "salvar_item_compra");
  assert.equal(saved.p_dados.data_validade, "2027-02-01");
  assert.equal(saved.p_dados.potencia_watts, "12");
  assert.equal(saved.p_dados.aquario_id, null);
  assert.deepEqual(Array.from(saved.p_aquarios), ["b"]);
  assert.equal("quantidade_atual" in saved.p_dados, false);
  await assert.rejects(() => form.onSave({ ...values }, { ...form.record, quantidade_compra: 1.5 }, modalRoot), /inteiro positivo/);
  catalogRows.catalogo_itens[0].tem_validade = false;
  catalogRows.catalogo_itens[0].usa_energia = false;
  await form.onSave({ ...values, aquario_id: "a" }, form.record, modalRoot);
  assert.equal(saved.p_dados.data_validade, "2027-01-01");
  assert.equal(saved.p_dados.aquario_id, "a");
  assert.equal("potencia_watts" in saved.p_dados, false);
  assert.equal(saved.p_aquarios, null);
});

test("central de notificações contabiliza, marca e exclui sem incluir avisos expirados", async () => {
  const recent = new Date().toISOString();
  const old = new Date(Date.now() - 8 * 86400000).toISOString();
  const rows = [
    { id: "1", tipo: "rotina_prevista", titulo: "Tarefa", mensagem: "Hoje", metadata: { date: "2026-12-17" }, created_at: recent, read_at: null },
    { id: "2", tipo: "estoque_baixo", titulo: "Estoque", mensagem: "Baixo", created_at: recent, read_at: null },
    { id: "3", tipo: "estoque_baixo", titulo: "Antiga", mensagem: "Expirada", created_at: old, read_at: null }
  ];
  const supabase = {
    from(table) {
      assert.equal(table, "notificacoes");
      const filters = [];
      let action = "select";
      let payload;
      let start = 0;
      let end = Infinity;
      const query = {
        select() { return this; },
        update(value) { action = "update"; payload = value; return this; },
        delete() { action = "delete"; return this; },
        gte(key, value) { filters.push(row => row[key] >= value); return this; },
        eq(key, value) { filters.push(row => row[key] === value); return this; },
        is(key, value) { filters.push(row => row[key] === value); return this; },
        order() { return this; },
        range(first, last) { start = first; end = last; return this; },
        then(resolve, reject) {
          const matching = rows.filter(row => filters.every(filter => filter(row)));
          if (action === "update") matching.forEach(row => Object.assign(row, payload));
          if (action === "delete") matching.forEach(row => rows.splice(rows.indexOf(row), 1));
          return Promise.resolve({ data: matching.slice(start, end + 1), error: null }).then(resolve, reject);
        }
      };
      return query;
    }
  };
  const bell = { ...fakeElement(), setAttribute() {} };
  const badge = fakeElement();
  const content = { innerHTML: "", addEventListener(_name, listener) { this.click = listener; } };
  let removed = false;
  let routineDate;
  const module = await loadModule("../js/modules/notificacoes.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": {
      modal() { return { querySelector: () => content, remove() { removed = true; } }; },
      navigateToRoutine(date) { routineDate = date; },
      state: { user: { id: "user" } }, toast() {}
    },
    "./shared.js": { dateBR: value => value, esc: value => String(value) }
  }, {
    document: { querySelector: selector => selector === "#notification-bell" ? bell : badge },
    window: { setInterval: () => 1 }, clearInterval() {}
  });
  module.initializeNotificationBell();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(badge.textContent, "2");
  await bell.onclick();
  assert.match(content.innerHTML, /data-routine-date="2026-12-17"/);
  assert.doesNotMatch(content.innerHTML, /Antiga/);
  const click = async (selector, element) => content.click({
    button: 0, target: { closest: current => current === selector ? element : null }, preventDefault() {}
  });
  await click("[data-read]", { dataset: { read: "1" } });
  assert.equal(badge.textContent, "1");
  assert.ok(rows[0].read_at);
  assert.match(content.innerHTML, /Histórico recente/);
  rows.push({ id: "4", tipo: "estoque_baixo", titulo: "Outro aviso", mensagem: "Baixo", created_at: recent, read_at: null });
  await click("[data-delete-notification]", { dataset: { deleteNotification: "2" } });
  assert.equal(badge.textContent, "1");
  assert.equal(rows.some(row => row.id === "2"), false);
  await click("[data-read-all]", {});
  assert.equal(badge.textContent, "0");
  assert.equal(badge.hidden, true);
  assert.ok(rows.find(row => row.id === "4").read_at);
  assert.equal(rows.find(row => row.id === "3").read_at, null);
  await click("[data-filter]", { dataset: { filter: "history" } });
  assert.match(content.innerHTML, /Histórico recente/);
  assert.doesNotMatch(content.innerHTML, /data-read="/);
  await click(".notification-content[href]", { dataset: { routineDate: "2026-12-17" } });
  assert.equal(routineDate, "2026-12-17");
  assert.equal(removed, true);
});

test("recuperação valida confirmação e atualiza senha antes de sair da tela", async () => {
  const app = fakeElement();
  const button = fakeElement();
  const form = {
    values: { senha: "senha123", confirmarSenha: "outra123" },
    querySelector(selector) { return selector === 'button[type="submit"]' ? button : null; }
  };
  const cancel = fakeElement();
  const messages = [];
  const storage = new Map([["controle-aquario-password-recovery", "user"]]);
  let updated = null;
  let updateError = null;
  let refreshes = 0;
  const auth = {
    async updateUser(values) { updated = values.password; return { error: updateError }; }
  };
  const module = await loadModule("../js/modules/auth.js", {
    "../supabaseClient.js": { supabase: { auth } },
    "../app.js": { toast: message => messages.push(message), refresh: async () => { refreshes++; } }
  }, {
    document: {
      querySelector(selector) {
        return ({ "#app": app, "#authform": form, "#cancel-recovery": cancel })[selector] || null;
      }
    },
    FormData: class extends Map { constructor(element) { super(Object.entries(element.values)); } },
    sessionStorage: { removeItem: key => storage.delete(key) }
  });
  module.renderAuth(false, {}, "recovery");
  assert.match(app.innerHTML, /Defina sua nova senha/);
  const event = { preventDefault() {} };
  await form.onsubmit(event);
  assert.equal(updated, null);
  assert.match(messages.at(-1), /senhas não coincidem/);
  assert.equal(storage.has(module.RECOVERY_SESSION_KEY), true);

  form.values.confirmarSenha = "senha123";
  updateError = new Error("Link expirado");
  await form.onsubmit(event);
  assert.match(messages.at(-1), /Link expirado/);
  assert.equal(storage.has(module.RECOVERY_SESSION_KEY), true);
  assert.equal(refreshes, 0);

  updateError = null;
  await form.onsubmit(event);
  assert.equal(updated, "senha123");
  assert.equal(storage.has(module.RECOVERY_SESSION_KEY), false);
  assert.equal(refreshes, 1);
  assert.equal(messages.at(-1), "Senha atualizada.");
});

test("evento de recuperação mantém a tela de senha durante navegação e atualização", async () => {
  const storage = new Map();
  const timers = [];
  const listeners = {};
  const elements = new Map();
  const screens = [];
  let authListener;
  let user = { id: "user", email: "usuario@exemplo.test" };
  let renders = 0;
  const supabase = {
    auth: {
      async getSession() { return { data: { session: user ? { user } : null }, error: null }; },
      onAuthStateChange(callback) { authListener = callback; }
    },
    from() {
      return {
        select() { return this; },
        eq() { return this; },
        async single() { return { data: { cadastro_completo: true, status_conta: "ativo" }, error: null }; },
        async order() { return { data: [], error: null }; }
      };
    }
  };
  const renderer = () => { renders++; };
  const app = await loadModule("../js/app.js", {
    "./supabaseClient.js": { supabase, friendlyError: error => error.message },
    "./modules/auth.js": {
      RECOVERY_SESSION_KEY: "recovery",
      renderAuth: (_onboarding, _profile, screen) => screens.push(screen || "login")
    },
    "./modules/aquarios.js": { renderAquarios: renderer },
    "./modules/fauna.js": { renderFauna: renderer },
    "./modules/itens.js": { renderItens: renderer },
    "./modules/parametros.js": { renderParametros: renderer },
    "./modules/financeiro.js": { renderFinanceiro: renderer },
    "./modules/rotinas.js": { renderRotinas: renderer },
    "./modules/configuracoes.js": { renderConfiguracoes: renderer },
    "./modules/notificacoes.js": { initializeNotificationBell() {} }
  }, {
    document: {
      querySelector(selector) {
        if (!elements.has(selector)) elements.set(selector, fakeElement());
        return elements.get(selector);
      },
      querySelectorAll: () => []
    },
    window: {
      addEventListener: (name, callback) => { listeners[name] = callback; },
      setTimeout: callback => { timers.push(callback); },
      clearTimeout() {}
    },
    navigator: {},
    location: { hash: "#itens" },
    sessionStorage: {
      getItem: key => storage.get(key) || null,
      setItem: (key, value) => storage.set(key, value),
      removeItem: key => storage.delete(key)
    }
  });
  await new Promise(resolve => setImmediate(resolve));
  authListener("INITIAL_SESSION", { user });
  assert.equal(timers.length, 0);
  authListener("PASSWORD_RECOVERY", { user });
  timers.shift()();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(screens.at(-1), "recovery");
  const rendersBeforeNavigation = renders;
  listeners.hashchange();
  await app.refresh();
  assert.equal(screens.at(-1), "recovery");
  assert.equal(renders, rendersBeforeNavigation);

  user = null;
  await app.refresh();
  assert.equal(screens.at(-1), "login");
  user = { id: "previous" };
  let finishProfile;
  const pending = new Promise(resolve => { finishProfile = resolve; });
  supabase.from = () => ({
    select() { return this; },
    eq() { return this; },
    single() { return pending; }
  });
  const previous = app.refresh();
  await new Promise(resolve => setImmediate(resolve));
  user = null;
  await app.refresh();
  finishProfile({ data: { cadastro_completo: true, status_conta: "ativo" } });
  await previous;
  assert.equal(app.state.user, null);
  assert.equal(app.state.profile, null);
  assert.equal(screens.at(-1), "login");
  assert.equal(storage.has("recovery"), false);
});

test("abertura inicia o app sem aguardar scripts externos nem baixar Chart.js", { timeout: 2000 }, async () => {
  const html = await readFile(new URL("../index.html", import.meta.url), "utf8");
  const source = html.match(/<script type="module">([\s\S]*?)<\/script>/)[1];
  const app = {};
  const scripts = [];
  const context = vm.createContext({
    location: { pathname: "/" },
    document: {
      querySelector: () => app,
      createElement: () => ({}),
      head: { append: script => scripts.push(script.src) }
    }
  });
  const imports = [];
  const route = new vm.SourceTextModule(source, {
    context,
    async importModuleDynamically(path) {
      assert.match(app.innerHTML, /class="boot"/);
      imports.push(path);
      const module = new vm.SyntheticModule([], () => {}, { context });
      await module.link(() => {});
      await module.evaluate();
      return module;
    }
  });
  await route.link(() => {});
  await route.evaluate();
  assert.deepEqual(imports, ["./js/app.js"]);
  assert.ok(!scripts.some(src => src.includes("chart.js")));
});

test("Google Android recebe o código somente na rota do aplicativo e uma única vez", async () => {
  const window = {};
  const codes = [];
  const callback = "br.com.pettricor.controleaquario://auth/callback";
  let receive, opened, options;
  const auth = {
    async signInWithOAuth(request) {
      options = request.options;
      return { data: { url: "https://example.test/google" } };
    },
    async exchangeCodeForSession(code) { codes.push(code); return {}; }
  };
  await loadModule("../scripts/native.js", {
    "../js/modules/mobilePush.js": {},
    "@capacitor/app": { App: {
      async addListener(event, fn) { assert.equal(event, "appUrlOpen"); receive = fn; },
      async getLaunchUrl() { return { url: callback + "?code=initial" }; }
    } },
    "@capacitor/browser": { Browser: { async open({ url }) { opened = url; } } },
    "../js/supabaseClient.js": { supabase: { auth } },
    "../js/app.js": { toast: assert.fail }
  }, { window, URL });
  await new Promise(resolve => setImmediate(resolve));
  await window.startGoogleLogin();
  assert.equal(options.redirectTo, callback);
  assert.equal(options.skipBrowserRedirect, true);
  assert.equal(opened, "https://example.test/google");
  await receive({ url: callback + "/wrong?code=wrong" });
  await receive({ url: callback + "?code=next" });
  await receive({ url: callback + "?code=next" });
  assert.deepEqual(codes, ["initial", "next"]);
});

test("cadastro revela a confirmação no quarto caractere e solicita os dados antes de enviar", async () => {
  const app = {};
  const button = {};
  const elements = {};
  for (const name of ["senha", "confirmarSenha", "nome", "telefone"]) {
    const field = { hidden: true };
    elements[name] = { value: "", closest: () => field, focus() {}, addEventListener(event, fn) { this[event] = fn; } };
  }
  const form = { elements, querySelector: selector => selector.startsWith("button") ? button : null };
  const document = { querySelector: selector => ({ "#app": app, "#authform": form })[selector] };
  const { renderAuth } = await loadModule("../js/modules/auth.js", {
    "../supabaseClient.js": { supabase: {} },
    "../app.js": { refresh() {}, toast: assert.fail }
  }, { document, FormData: class extends Map { constructor() { super([["senha","123456"],["confirmarSenha","123456"]]); } } });
  renderAuth(false, {}, "signup");
  assert.match(app.innerHTML, /Criar conta com o Google/);
  assert.match(app.innerHTML, /show-login[\s\S]*termos-de-servico[\s\S]*politica-de-privacidade/);
  for (const value of ["123", "1234", "123", "123456"]) {
    elements.senha.value = value;
    elements.senha.input();
    assert.equal(elements.confirmarSenha.disabled, value.length < 4);
  }
  assert.equal(elements.nome.closest().hidden, true);
  await form.onsubmit({ preventDefault() {} });
  assert.equal(elements.nome.closest().hidden, false);
  assert.equal(elements.telefone.closest().hidden, false);
  assert.equal(button.textContent, "Finalizar criação de conta");
});

test("cards paginam acima de 15 e reiniciam ao filtrar", async () => {
  const { createPager, loadingCards } = await loadModule("../js/modules/cards.js", {});
  const nav = { previousElementSibling: { scrollIntoView() {}, querySelector() {} }, querySelector() {} };
  const rows = Array.from({ length: 101 }, (_, i) => i);
  let visible;
  const page = createPager(nav, () => { visible = page(rows, "a"); });
  assert.equal(page(rows.slice(0, 15), "a").length, 15);
  assert.equal(nav.hidden, true);
  assert.equal(page(rows.slice(0, 16), "a").length, 10);
  assert.equal(nav.hidden, false);
  nav.onclick({ target: { closest: () => ({ dataset: { step: "1" } }) } });
  assert.equal(visible[0], 10);
  assert.equal(page(rows, "b")[0], 0);
  for (const value of [20, 50, 100, 10]) {
    nav.onchange({ target: { value } });
    assert.equal(visible.length, value);
  }
  for (const key of ["aquarios", "fauna"]) {
    assert.match(loadingCards(key), /skeleton/);
    assert.doesNotMatch(loadingCards(key), /skeleton/);
  }
});

test("tema acompanha o sistema e respeita a escolha manual ao reabrir", async () => {
  const code = await readFile(new URL("../js/theme.js", import.meta.url), "utf8");
  let saved, change, systemChange;
  const system = { matches: false, addEventListener(_, fn) { systemChange = fn; } };
  const dataset = {};
  const open = () => vm.runInNewContext(code, {
    window: { matchMedia: () => system },
    document: { documentElement: { dataset }, querySelector() {}, addEventListener(_, fn) { change = fn; } },
    localStorage: { getItem: () => saved, setItem(_, value) { saved = value; } }
  });
  open();
  assert.equal(dataset.theme, "light");
  system.matches = true;
  systemChange();
  assert.equal(dataset.theme, "dark");
  change({ target: { id: "theme-mode", value: "light" } });
  open();
  assert.equal(dataset.theme, "light");
  change({ target: { id: "theme-mode", value: "system" } });
  assert.equal(dataset.theme, "dark");
});

test("contato bloqueia opções inválidas, preserva texto em falha e impede envio duplo", async () => {
  const tipo = { value: "invalido", focus() {} };
  const mensagem = { value: "teste", setCustomValidity() {} };
  const button = {}, status = {}, counter = {};
  const form = { elements: { tipo, mensagem }, querySelector: key =>
    key === "#contact-count" ? counter : key.includes("submit") ? button : status };
  const sent = [];
  let removed = false;
  const supabase = { from(table) {
    assert.equal(table, "contato_usuario");
    return { async insert(data) { sent.push(data); return { error: sent.length === 1 }; } };
  } };
  const { openContact } = await loadModule("../js/modules/configuracoes.js", {
    "../supabaseClient.js": { supabase, createPasswordVerificationClient() {} },
    "../app.js": { state: { user: { id: "usuario" } }, modal() {
      return { querySelector: () => form, remove() { removed = true; } };
    }, run() {}, toast() {} },
    "./shared.js": { aquariumOptions() {}, brl() {}, dateBR() {}, esc() {}, fetchWaterParameters() {}, localDate() {} }
  }, {}, "\nexport { openContact };");
  openContact();
  const send = () => form.onsubmit({ preventDefault() {} });
  await send();
  tipo.value = "problema";
  mensagem.value = "   ";
  await send();
  mensagem.value = "x".repeat(1001);
  await send();
  assert.equal(sent.length, 0);
  mensagem.value = "x".repeat(1000);
  mensagem.oninput();
  assert.equal(counter.textContent, "1000 / 1000");
  await Promise.all([send(), send()]);
  assert.equal(sent.length, 1);
  assert.equal(status.hidden, false);
  assert.equal(mensagem.value.length, 1000);
  await send();
  assert.deepEqual(Object.keys(sent[1]), ["tipo", "mensagem"]);
  assert.equal(removed, true);
});

test("Exportação pagina, preserva chaves compostas e rejeita páginas inconsistentes", async () => {
  const { tables, collectPages } = await loadModule("../supabase/functions/exportar-dados/worker.js", {});
  assert.equal(tables.size, 18);
  const keys = tables.get("itens_energia_aquarios");
  for (const total of [0, 1, 500, 1000, 1001, 3650]) {
    const result = await collectPages(keys, total, async (offset, limit) => {
      assert.ok(limit <= 500);
      return Array.from({ length: Math.min(limit, 300) }, (_, i) => ({item_id: "a", posicao: offset + i}));
    });
    assert.equal(result.length, total);
    if (total) assert.equal(result.at(-1).posicao, total - 1);
  }
  await assert.rejects(collectPages(keys, 2, async () => []), /Contagem/);
  await assert.rejects(collectPages(keys, 2, async () => [{item_id: "a", posicao: 1}]), /duplicado/);
  await assert.rejects(collectPages(keys, 1, async () => [{}, {}]), /Contagem/);
});

test("Android pede diretamente na primeira oportunidade e explica novas tentativas sem abrir ajustes sozinho", async () => {
  const window = {};
  const storage = new Map();
  const dialogs = [];
  let requested = 0, settings = 0, receive = "prompt";
  const gate = {
    status: async () => ({ready:true, allowed:false}),
    bind: async () => {}, settings: async () => {settings++; }
  };
  const module = await loadModule("../js/modules/mobilePush.js", {
    "@capacitor/core": {registerPlugin:()=>gate},
    "@capacitor/app": {App:{addListener(){}}},
    "@capacitor/push-notifications": {PushNotifications:{
      addListener(){}, checkPermissions:async()=>({receive}),
      requestPermissions:async()=>{requested++; receive="prompt-with-rationale";}
    }},
    "../supabaseClient.js":{supabase:{rpc:async()=>({data:{muted:[]}})}},
    "../app.js":{state:{user:{id:"user"}}, toast:assert.fail, navigateToRoutine(){},
      modal(title,body) {
        dialogs.push(body);
        return {querySelector:()=>({classList:{add(){}},insertAdjacentHTML(){}})};
      }}
  }, {window,localStorage:{getItem:k=>storage.get(k),setItem:(k,v)=>storage.set(k,v)}},
  "\nexport {start};");
  await module.start("user");
  assert.equal(requested,0);
  await window.mobilePush.created("aquarios");
  assert.equal(requested,1);
  assert.equal(dialogs.length,0);
  await window.mobilePush.created("fauna");
  await window.mobilePush.created("fauna");
  assert.equal(dialogs.length,1);
  assert.doesNotMatch(dialogs[0],/Agora não/);
  assert.match(dialogs[0],/Ativar notificações/);
  receive="denied";
  await window.mobilePush.created("itens");
  assert.equal(settings,0);
  assert.equal(dialogs.length,2);
});

test("Android encaminha toques por conta, registra o aparelho e o desvincula ao sair ou revogar a permissão", async () => {
  const window = {}, location = {}, events = {}, calls = [], bindings = [], dates = [];
  const state = {user:{id:"A"}};
  const storage = new Map([["mobile:A",JSON.stringify({enabled:true,stop:true})]]);
  let allowed=true;
  const gate = {
    status:async()=>({ready:true,allowed}),
    bind:async data=>bindings.push(data.uid)
  };
  const api=await loadModule("../js/modules/mobilePush.js",{
    "@capacitor/core":{registerPlugin:()=>gate},
    "@capacitor/app":{App:{addListener:(name,cb)=>events[name]=cb}},
    "@capacitor/push-notifications":{PushNotifications:{
      addListener:(name,cb)=>events[name]=cb,
      register:async()=>{}
    }},
    "../supabaseClient.js":{supabase:{rpc:async(name,args)=>{
      assert.equal(name,"mobile_config");
      if(args.p_token) calls.push([args.p_token,args.p_enable]);
      return {data:{muted:[]}};
    }}},
    "../app.js":{state,toast:assert.fail,modal:assert.fail,navigateToRoutine:d=>dates.push(d)}
  },{window,location,localStorage:{
    getItem:k=>storage.get(k),setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)
  }},"\nexport {start,resume};");
  const tap=(category,uid="A")=>events.pushNotificationActionPerformed({
    notification:{data:{uid,category,date:"2026-12-24"}}
  });
  tap("tpa");
  assert.deepEqual(dates,[]);
  await api.start("A");
  tap("rotina_prevista");
  assert.deepEqual(dates,["2026-12-24","2026-12-24"]);
  for(const [category,hash] of [["item_validade_hoje","itens"],["item_validade_proxima","itens"],
    ["sem_medicao","parametros"],["ciclagem_concluida","aquarios"]]){
    location.hash="";
    tap(category);
    assert.equal(location.hash,hash);
  }
  tap("sem_medicao","B");
  assert.equal(location.hash,"aquarios");
  await events.registration({value:"token1"});
  allowed=false;
  await api.resume();
  assert.equal(bindings.at(-1),"");
  allowed=true;
  await api.resume();
  await events.registration({value:"token2"});
  await window.mobilePush.logout();
  assert.deepEqual(calls,[["token1",true],["token1",false],["token2",true],["token2",false]]);
  assert.equal(storage.has("mobile-token"),false);
  assert.equal(bindings.at(-1),"");
  tap("sem_medicao");
  state.user.id="B";
  await api.start("B");
  assert.equal(location.hash,"aquarios");
  await events.registration({value:"token3"});
  assert.equal(calls.length,4);
});
