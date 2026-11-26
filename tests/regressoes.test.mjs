import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import vm from "node:vm";

async function loadModule(path, imports, globals = {}) {
  const context = vm.createContext({ console, ...globals });
  const source = await readFile(new URL(path, import.meta.url), "utf8");
  const module = new vm.SourceTextModule(source, { context });
  await module.link(specifier => {
    const values = imports[specifier];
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
    "../js/app.js", "../js/modules/auth.js", "../js/modules/aquarios.js",
    "../js/modules/fauna.js", "../js/modules/itens.js", "../js/modules/patrimonio.js", "../js/modules/parametros.js", "../js/modules/financeiro.js",
    "../js/modules/notificacoes.js"
  ]) {
    const source = await readFile(new URL(path, import.meta.url), "utf8");
    new vm.SourceTextModule(source);
  }
  new vm.Script(await readFile(new URL("../sw.js", import.meta.url), "utf8"));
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
    itens: [{ id: "item", aquario_id: "a", nome: "Filtro", custo_aquisicao: 50, natureza_estoque: "fixo", status: "em_uso", potencia_watts: 10, horas_uso_dia: 24 }],
    itens_unidades: [{ id: "unit", item_id: "item", identificacao: "F-01", aquario_id: "a", status: "ativo", valor_compra: 50 }],
    fauna: [],
    cronogramas_manutencao: [],
    custos_manutencao: [
      { aquario_id: "a", data_custo: "2026-11-02", valor: 8 },
      { aquario_id: "a", data_custo: "2026-12-01", valor: 80 }
    ],
    itens_historico_compras: [
      { item_id: "item", data_compra: "2026-11-03", valor_pago: 2 },
      { item_id: "item", data_compra: "2026-12-01", valor_pago: 90 }
    ],
    user_settings: { tarifa_kwh: 1, moeda: "BRL" }
  };
  let writeError = null;
  const supabase = {
    from(table) {
      return {
        select() { return this; },
        order() { return this; },
        maybeSingle() { return this; },
        insert() { return Promise.resolve({ error: writeError }); },
        then(resolve, reject) { return Promise.resolve({ data: fixtures[table], error: null }).then(resolve, reject); }
      };
    }
  };
  let form;
  const module = await loadModule("../js/modules/financeiro.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": { run: action => action(), state: { aquarioId: "a" }, toast() {} },
    "./shared.js": {
      aquariumOptions: async () => [{ id: "a", nome: "A" }, { id: "b", nome: "B" }],
      brl: value => `R$ ${Number(value)}`,
      dateBR: value => value,
      esc: value => String(value ?? ""),
      formModal: async options => { form = options; },
      localDate: () => "2026-11-26"
    }
  }, { document: { querySelector: () => root } });

  await module.renderFinanceiro();
  const kpis = elements.get("#finance-kpis").innerHTML;
  assert.match(kpis, /Investido em aquários e itens<\/span><strong>R\$ 150/);
  assert.match(kpis, /Despesas neste mês<\/span><strong>R\$ 10/);
  assert.match(kpis, /7\.20 kWh/);
  assert.match(elements.get("#energy-rows").innerHTML, /Filtro · F-01/);

  await elements.get("#cost-add").onclick();
  let removed = false;
  const modal = { remove() { removed = true; } };
  writeError = new Error("Falha ao salvar");
  await assert.rejects(form.onSave({ valor: "1" }, {}, modal), /Falha ao salvar/);
  assert.equal(removed, false);
  writeError = null;
  await form.onSave({ valor: "1" }, {}, modal);
  assert.equal(removed, true);
});

test("energia dos aquários considera apenas equipamentos fixos em uso", async () => {
  const elements = new Map();
  const grid = {
    ...fakeElement(),
    dataset: {},
    addEventListener(name, callback) { this[name] = callback; }
  };
  elements.set("#aquarium-grid", grid);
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
    aquarios: [aquarium], fauna: [], parametros_agua: [], custos_manutencao: [], itens_unidades: [],
    user_settings: [{ user_id: "user", tarifa_kwh: 1 }],
    itens: [
      { aquario_id: "a", nome: "Ativo", natureza_estoque: "fixo", status: "em_uso", potencia_watts: 10, horas_uso_dia: 24 },
      { aquario_id: "a", nome: "Reserva", natureza_estoque: "fixo", status: "estoque_reserva", potencia_watts: 100, horas_uso_dia: 24 },
      { aquario_id: "a", nome: "Consumível", natureza_estoque: "consumivel", status: "em_uso", potencia_watts: 100, horas_uso_dia: 24 }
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
  const module = await loadModule("../js/modules/aquarios.js", {
    "../supabaseClient.js": { supabase, BUCKET: "", deleteMedia() {}, uploadMedia() {}, signedMediaUrl() {} },
    "../app.js": {
      modal(_title, body) {
        detailBody = body;
        return { querySelector: () => fakeElement(), querySelectorAll: () => [] };
      },
      run: action => action(), state: { user: { id: "user" }, aquarioId: "" }, toast() {}
    },
    "./shared.js": {
      aquariumOptions() {}, attachImagePreview() {}, brl: value => `R$ ${Number(value)}`,
      dateBR: value => value || "—", esc: value => String(value ?? ""), fetchRows() {}, formModal() {}, localDate() {}
    }
  }, {
    document: { querySelector: () => root },
    localStorage: { getItem: () => null, setItem() {} },
    location: {}
  });
  await module.renderAquarios();
  assert.match(grid.innerHTML, /R\$ 7\.2/);
  assert.match(grid.innerHTML, /7\.20 kWh/);
  grid.click({ target: { closest: selector => selector === "[data-detail]" ? { dataset: { detail: "a" } } : null } });
  await new Promise(resolve => setImmediate(resolve));
  assert.match(detailBody, /R\$ 7\.2 \/ mês/);
});

test("item salva e filtra múltiplas classificações de controle", async () => {
  const elements = new Map();
  const root = {
    innerHTML: "",
    querySelector(selector) {
      if (!elements.has(selector)) {
        elements.set(selector, {
          ...fakeElement(), value: "", hidden: false,
          addEventListener(name, callback) { this[name] = callback; }
        });
      }
      return elements.get(selector);
    },
    querySelectorAll: () => []
  };
  const items = [{
    id: "i", nome: "Cilindro", categoria: "equipamento", natureza_estoque: "fixo",
    grupo_item: "equipamentos", controles_item: ["patrimonio"], quantidade_atual: 1,
    unidade_medida: "un", status: "em_uso", custo_aquisicao: 0
  }];
  let saved;
  const supabase = {
    from() {
      return {
        select() { return this; },
        order() { return this; },
        update(values) { saved = values; return this; },
        eq() { return this; },
        then(resolve, reject) { return Promise.resolve({ data: items, error: null }).then(resolve, reject); }
      };
    }
  };
  let form;
  const module = await loadModule("../js/modules/itens.js", {
    "../supabaseClient.js": { supabase, deleteMedia() {}, signedMediaUrl() {}, uploadMedia() {} },
    "../app.js": { modal() {}, run: action => action(), setAquariumContext() {}, state: { aquarioId: "" }, toast() {} },
    "./shared.js": {
      aquariumOptions: async () => [], attachImagePreview() {}, brl: value => `R$ ${value}`,
      dateBR: value => value, esc: value => String(value ?? ""), formModal: async options => { form = options; }, localDate() {}
    },
    "./patrimonio.js": { openPatrimonio() {} }
  }, { document: { querySelector: () => root } });
  await module.renderItens();
  elements.get(".inventory-results").click({
    target: { closest: () => ({ dataset: { edit: "i" } }) }
  });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(form.record.controle_patrimonio, true);
  assert.equal(form.record.controle_peso, false);
  await form.onSave({
    nome: "Cilindro", grupo_item: "equipamentos", natureza_estoque: "fixo",
    quantidade_atual: 1, unidade_medida: "un", tem_dimensao: false,
    controle_patrimonio: true, controle_peso: true
  }, form.record, { querySelector: () => ({ files: [] }), remove() {} });
  assert.deepEqual(Array.from(saved.controles_item), ["patrimonio", "peso"]);
  assert.equal("quantidade_atual" in saved, false);
  assert.equal("controle_patrimonio" in saved, false);
  items[0].controles_item = saved.controles_item;
  elements.get("#item-control").value = "controle-peso";
  await elements.get("#item-control").onchange();
  assert.match(elements.get("#item-rows").innerHTML, /Cilindro/);
  elements.get("#item-control").value = "controle-volume";
  await elements.get("#item-control").onchange();
  assert.doesNotMatch(elements.get("#item-rows").innerHTML, /Cilindro/);
});

test("sininho mostra prazos vencidos de unidades sem alertar unidades descartadas", async () => {
  const fixtures = {
    aquarios: [], faixas_ideais_parametros: [], parametros_agua: [], itens: [],
    cronogramas_manutencao: [], notificacoes: [],
    itens_unidades: [
      { item_id: "i", nome_item: "Medidor", identificacao: "M1", status: "ativo", instrumento: true,
        garantia_ate: "2026-11-25", proxima_manutencao: "2026-11-26", proxima_calibracao: "2026-11-20" },
      { item_id: "i", nome_item: "Outro", identificacao: "M2", status: "ativo", instrumento: false,
        proxima_calibracao: "2026-11-20", proxima_manutencao: "2026-12-01" },
      { item_id: "i", nome_item: "Descartado", identificacao: "M3", status: "descartado",
        proxima_manutencao: "2026-11-20" },
      { item_id: null, nome_item: "Excluído", identificacao: "M4", status: "ativo",
        proxima_manutencao: "2026-11-20" }
    ]
  };
  const supabase = {
    from(table) {
      const filters = [];
      return {
        select() { return this; },
        order() { return this; },
        limit() { return this; },
        eq(key, value) { filters.push(row => row[key] === value); return this; },
        neq(key, value) { filters.push(row => row[key] !== value); return this; },
        lte(key, value) { filters.push(row => row[key] <= value); return this; },
        not(key, operator, value) {
          if (operator === "is") filters.push(row => row[key] !== value);
          if (operator === "in") filters.push(row => !value.slice(1, -1).split(",").includes(row[key]));
          return this;
        },
        then(resolve, reject) {
          return Promise.resolve({ data: fixtures[table].filter(row => filters.every(filter => filter(row))), error: null }).then(resolve, reject);
        }
      };
    }
  };
  const bell = { ...fakeElement(), setAttribute() {} };
  const badge = fakeElement();
  let modalBody = "";
  const module = await loadModule("../js/modules/notificacoes.js", {
    "../supabaseClient.js": { supabase },
    "../app.js": {
      modal(_title, body) { modalBody = body; return { querySelectorAll: () => [] }; },
      state: { user: { id: "user" } }, toast() {}
    },
    "./shared.js": { dateBR: value => value, esc: value => String(value), localDate: () => "2026-11-26" }
  }, {
    document: { querySelector: selector => selector === "#notification-bell" ? bell : badge },
    window: { setInterval: () => 1 },
    clearInterval() {}
  });
  module.initializeNotificationBell();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(badge.textContent, "3");
  await bell.onclick();
  assert.match(modalBody, /Manutenção vence hoje — Medidor \(M1\)/);
  assert.match(modalBody, /Calibração vencida — Medidor \(M1\)/);
  assert.match(modalBody, /Garantia vencida — Medidor \(M1\)/);
  assert.doesNotMatch(modalBody, /M2|M3|M4/);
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
  let aquariumQueries = 0;
  const supabase = {
    auth: {
      async getSession() { return { data: { session: user ? { user } : null }, error: null }; },
      onAuthStateChange(callback) { authListener = callback; }
    },
    from(table) {
      if (table === "aquarios") aquariumQueries++;
      return {
        select() { return this; },
        eq() { return this; },
        async single() { return { data: { cadastro_completo: true, status_conta: "ativo" }, error: null }; },
        async order() { return { data: [], error: null }; }
      };
    }
  };
  const renderer = () => {};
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
  authListener("PASSWORD_RECOVERY", { user });
  timers.shift()();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(screens.at(-1), "recovery");
  const queriesBeforeNavigation = aquariumQueries;
  listeners.hashchange();
  await app.refresh();
  assert.equal(screens.at(-1), "recovery");
  assert.equal(aquariumQueries, queriesBeforeNavigation);

  user = null;
  await app.refresh();
  assert.equal(screens.at(-1), "login");
  assert.equal(storage.has("recovery"), false);
});
