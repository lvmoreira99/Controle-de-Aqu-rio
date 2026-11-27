import { supabase } from "../supabaseClient.js";
import { run, state, toast } from "../app.js";
import { aquariumOptions, brl, dateBR, esc, formModal, localDate } from "./shared.js";

const routineCategories = [
  ["tpa", "Troca parcial de água"],
  ["filtragem", "Filtragem"],
  ["dosagem", "Dosagem"],
  ["limpeza", "Limpeza"],
  ["testes", "Testes"],
  ["outro", "Outro"]
].map(([value, label]) => ({ value, label }));
const costCategories = [
  ["manutencao", "Manutenção"],
  ["medicamento", "Medicamento"],
  ["midia_refil", "Mídia / refil"],
  ["energia_ajuste", "Ajuste de energia"],
  ["outro", "Outro"]
].map(([value, label]) => ({ value, label }));

export async function renderFinanceiro() {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">CUSTOS E MANUTENÇÃO</div><h1>Financeiro & Rotinas</h1>
      <p class="muted">Acompanhe investimentos, consumo estimado de energia, despesas e tarefas recorrentes.</p></div>
    </div>
    <section class="kpi-grid" id="finance-kpis"></section>
    <section class="card section-card"><div class="section-head"><div><h2>Estimativa de energia</h2>
      <p class="muted">Cálculo mensal por equipamento: potência × horas diárias × 30 × tarifa.</p><p class="muted" id="tariff-label"></p></div>
      <button class="btn" id="tariff-edit">Tarifa de energia</button></div>
      <div class="tablewrap"><table><thead><tr><th>Equipamento</th><th>Aquário</th><th>Potência</th><th>Uso diário</th><th>Consumo mensal</th><th>Custo mensal</th></tr></thead>
      <tbody id="energy-rows"></tbody></table></div></section>
    <section class="card section-card"><div class="section-head"><div><h2>Rotinas de manutenção</h2>
      <p class="muted">Agende tarefas recorrentes e registre a execução com seu custo real.</p></div>
      <button class="btn primary" id="routine-add"><i class="fa-solid fa-plus"></i> Nova rotina</button></div>
      <div class="tablewrap"><table><thead><tr><th>Rotina</th><th>Aquário</th><th>Próxima execução</th><th>Frequência</th><th>Custo estimado</th><th>Status</th><th>Ações</th></tr></thead>
      <tbody id="routine-rows"></tbody></table></div></section>
    <section class="card section-card"><div class="section-head"><div><h2>Despesas</h2>
      <p class="muted">Lance custos de manutenção e consulte compras de consumíveis em Itens & Estoque.</p></div>
      <button class="btn primary" id="cost-add"><i class="fa-solid fa-plus"></i> Nova despesa</button></div>
      <div class="tablewrap"><table><thead><tr><th>Data</th><th>Descrição</th><th>Aquário</th><th>Categoria</th><th>Valor</th><th>Ações</th></tr></thead>
      <tbody id="cost-rows"></tbody></table></div></section>`;

  const [aquariums, aquariumsResult, itemsResult, unitsResult, unitMovementsResult, faunaResult, faunaEntriesResult, routinesResult, costsResult, purchasesResult, settingsResult] = await Promise.all([
    aquariumOptions(),
    supabase.from("aquarios").select("*"),
    supabase.from("itens").select("*"),
    supabase.from("itens_unidades").select("id,item_id,identificacao,aquario_id,status,valor_compra"),
    supabase.from("itens_estoque_movimentos").select("unidade_id,tipo,operacao_id,registrado_em").in("tipo", ["patrimonio_entrada", "patrimonio_saida"]).order("registrado_em", { ascending: true }),
    supabase.from("fauna").select("custo_total,aquario_id"),
    supabase.from("fauna_entradas").select("custo_total,aquario_id"),
    supabase.from("cronogramas_manutencao").select("*").order("proxima_execucao", { ascending: true }),
    supabase.from("custos_manutencao").select("*").order("data_custo", { ascending: false }),
    supabase.from("itens_historico_compras").select("*").order("data_compra", { ascending: false }),
    supabase.from("user_settings").select("*").maybeSingle()
  ]);
  for (const result of [aquariumsResult, itemsResult, unitsResult, unitMovementsResult, faunaResult, faunaEntriesResult, routinesResult, costsResult, purchasesResult, settingsResult]) {
    if (result.error) throw result.error;
  }
  const aquariumRows = aquariumsResult.data || [];
  const items = itemsResult.data || [];
  let units = unitsResult.data || [];
  let unitMovements = unitMovementsResult.data || [];
  const fauna = [...(faunaResult.data || []), ...(faunaEntriesResult.data || [])];
  let routines = routinesResult.data || [];
  let costs = costsResult.data || [];
  const purchases = purchasesResult.data || [];
  const settings = settingsResult.data || { tarifa_kwh: 0.9, moeda: "BRL" };
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  const activeAquariumId = state.aquarioId;
  const inContext = row => !activeAquariumId || row.aquario_id === activeAquariumId;
  const equipmentForEnergy = () => {
    const itemById = new Map(items.map(item => [item.id, item]));
    const trackedItemIds = new Set(units.filter(unit => unit.item_id).map(unit => unit.item_id));
    const equipment = items
      .filter(item => item.natureza_estoque === "fixo" && item.status === "em_uso" && !trackedItemIds.has(item.id))
      .map(item => ({ ...item, equipmentName: item.subcategoria_item }));
    units.filter(unit => unit.status === "ativo").forEach(unit => {
      const item = itemById.get(unit.item_id);
      if (item?.natureza_estoque === "fixo") {
        equipment.push({ ...item, aquario_id: unit.aquario_id, equipmentName: `${item.subcategoria_item} · ${unit.identificacao}` });
      }
    });
    return equipment.filter(inContext);
  };

  const drawEnergy = () => {
    const equipment = equipmentForEnergy();
    const body = root.querySelector("#energy-rows");
    if (!equipment.length) {
      body.innerHTML = `<tr><td class="empty" colspan="6">Cadastre equipamentos e informe potência e horas de uso para estimar o consumo.</td></tr>`;
      return;
    }
    body.innerHTML = equipment.map(item => {
      const monthlyKwh = Number(item.potencia_watts || 0) * Number(item.horas_uso_dia || 0) * 30 / 1000;
      const aquariumName = aquariumById.get(item.aquario_id)?.nome || "Sem aquário vinculado";
      return `<tr><td>${esc(item.equipmentName)}</td><td>${esc(aquariumName)}</td><td>${Number(item.potencia_watts || 0)} W</td>
        <td>${Number(item.horas_uso_dia || 0)} h/dia</td><td>${monthlyKwh.toFixed(2)} kWh</td><td>${brl(monthlyKwh * Number(settings.tarifa_kwh || 0))}</td></tr>`;
    }).join("");
    const monthlyKwhTotal = equipment.reduce((sum, item) =>
      sum + Number(item.potencia_watts || 0) * Number(item.horas_uso_dia || 0) * 30 / 1000, 0);
    const monthlyTotal = monthlyKwhTotal * Number(settings.tarifa_kwh || 0);
    body.insertAdjacentHTML("beforeend", `<tr class="table-total"><th colspan="4">Estimativa mensal total</th><th>${monthlyKwhTotal.toFixed(2)} kWh</th><th>${brl(monthlyTotal)}</th></tr>`);
  };

  const drawRoutines = () => {
    const body = root.querySelector("#routine-rows");
    const visibleRoutines = routines.filter(inContext);
    if (!visibleRoutines.length) {
      body.innerHTML = `<tr><td class="empty" colspan="7">Nenhuma rotina cadastrada.</td></tr>`;
      return;
    }
    body.innerHTML = visibleRoutines.map(row => {
      const today = localDate();
      const overdue = row.ativo && row.proxima_execucao < today;
      const dueToday = row.ativo && row.proxima_execucao === today;
      const status = !row.ativo ? "Inativa" : overdue ? "Atrasada" : dueToday ? "Vence hoje" : "Em dia";
      return `<tr><td><strong>${esc(row.titulo)}</strong><small>${esc(routineCategories.find(item => item.value === row.categoria_rotina)?.label || row.categoria_rotina)}</small></td>
        <td>${esc(aquariumById.get(row.aquario_id)?.nome || "Todos / sem vínculo")}</td><td>${dateBR(row.proxima_execucao)}</td>
        <td>A cada ${Number(row.frequencia_dias)} dias</td><td>${brl(row.custo_estimado)}</td>
        <td><span class="badge ${overdue ? "badge-danger" : row.ativo ? "badge-success" : ""}">${status}</span></td>
        <td><div class="row-actions">${row.ativo ? `<button class="btn primary" data-complete="${esc(row.id)}">Concluir</button>` : ""}
          <button class="btn" data-edit-routine="${esc(row.id)}">Editar</button>
          <button class="btn danger" data-delete-routine="${esc(row.id)}">Excluir</button></div></td></tr>`;
    }).join("");
  };

  const drawCosts = () => {
    const body = root.querySelector("#cost-rows");
    const visibleCosts = costs.filter(inContext);
    if (!visibleCosts.length) {
      body.innerHTML = `<tr><td class="empty" colspan="6">Nenhuma despesa registrada.</td></tr>`;
      return;
    }
    body.innerHTML = visibleCosts.map(row => `<tr><td>${dateBR(row.data_custo)}</td><td>${esc(row.descricao)}</td>
      <td>${esc(aquariumById.get(row.aquario_id)?.nome || "—")}</td>
      <td>${esc(costCategories.find(item => item.value === row.categoria_custo)?.label || row.categoria_custo)}</td>
      <td>${brl(row.valor)}</td><td><div class="row-actions"><button class="btn" data-edit-cost="${esc(row.id)}">Editar</button>
      <button class="btn danger" data-delete-cost="${esc(row.id)}">Excluir</button></div></td></tr>`).join("");
  };

  const drawKpis = () => {
    const month = localDate().slice(0, 7);
    const monthStart = `${month}-01`;
    const itemById = new Map(items.map(item => [item.id, item]));
    const monthEnd = `${month}-31`;
    const monthlyExpenses = costs.filter(row => inContext(row) && row.data_custo >= monthStart && row.data_custo <= monthEnd)
      .reduce((sum, row) => sum + Number(row.valor || 0), 0);
    const monthlyPurchases = purchases.filter(row => row.data_compra >= monthStart && row.data_compra <= monthEnd &&
      (!activeAquariumId || itemById.get(row.item_id)?.aquario_id === activeAquariumId))
      .reduce((sum, row) => sum + Number(row.valor_pago || 0), 0) +
      items.filter(row => inContext(row) && row.data_compra >= monthStart && row.data_compra <= monthEnd)
        .reduce((sum, row) => sum + Number(row.custo_aquisicao || 0), 0);
    const itemInvestments = items.filter(inContext).reduce((sum, item) => sum + Number(item.custo_aquisicao || 0), 0) +
      purchases.filter(row => !activeAquariumId || itemById.get(row.item_id)?.aquario_id === activeAquariumId)
        .reduce((sum, row) => sum + Number(row.valor_pago || 0), 0);
    const firstUnitEntries = new Map();
    const conversions = new Set(unitMovements.filter(row => row.tipo === "patrimonio_saida" && row.operacao_id)
      .map(row => `${row.unidade_id}:${row.operacao_id}`));
    for (const movement of unitMovements) {
      if (movement.tipo === "patrimonio_entrada" && movement.unidade_id && !firstUnitEntries.has(movement.unidade_id)) {
        firstUnitEntries.set(movement.unidade_id, movement);
      }
    }
    const independentUnitInvestments = units.filter(unit => {
      const entry = firstUnitEntries.get(unit.id);
      return inContext(unit) && entry && !conversions.has(`${unit.id}:${entry.operacao_id}`);
    }).reduce((sum, unit) => sum + Number(unit.valor_compra || 0), 0);
    const aquariumInvestments = aquariumRows.filter(aquarium => !activeAquariumId || aquarium.id === activeAquariumId)
      .reduce((sum, aquarium) => sum + Number(aquarium.custo_aquisicao || 0), 0);
    const faunaInvestment = fauna.filter(inContext).reduce((sum, row) => sum + Number(row.custo_total || 0), 0);
    const energyItems = equipmentForEnergy();
    const energyKwh = energyItems.reduce((sum, item) =>
      sum + Number(item.potencia_watts || 0) * Number(item.horas_uso_dia || 0) * 30 / 1000, 0);
    const energyCost = energyKwh * Number(settings.tarifa_kwh || 0);
    root.querySelector("#finance-kpis").innerHTML = [
      ["Investido em aquários e itens", brl(aquariumInvestments + itemInvestments + independentUnitInvestments)],
      ["Investido em fauna", brl(faunaInvestment)],
      ["Despesas neste mês", brl(monthlyExpenses + monthlyPurchases)],
      ["Energia prevista / mês", `${energyKwh.toFixed(2)} kWh · ${brl(energyCost)}`]
    ].map(([label, value]) => `<article class="card kpi"><span>${label}</span><strong>${value}</strong></article>`).join("");
    root.querySelector("#tariff-label").textContent = `Tarifa atual: ${brl(settings.tarifa_kwh)} / kWh`;
  };

  const reload = async () => {
    const [routineResult, costResult, itemResult, unitResult, unitMovementResult, purchaseResult, settingsResult, aquariumResult, faunaData, faunaEntriesData] = await Promise.all([
      supabase.from("cronogramas_manutencao").select("*").order("proxima_execucao", { ascending: true }),
      supabase.from("custos_manutencao").select("*").order("data_custo", { ascending: false }),
      supabase.from("itens").select("*"),
      supabase.from("itens_unidades").select("id,item_id,identificacao,aquario_id,status,valor_compra"),
      supabase.from("itens_estoque_movimentos").select("unidade_id,tipo,operacao_id,registrado_em").in("tipo", ["patrimonio_entrada", "patrimonio_saida"]).order("registrado_em", { ascending: true }),
      supabase.from("itens_historico_compras").select("*"),
      supabase.from("user_settings").select("*").maybeSingle(),
      supabase.from("aquarios").select("*"),
      supabase.from("fauna").select("custo_total,aquario_id"),
      supabase.from("fauna_entradas").select("custo_total,aquario_id")
    ]);
    for (const result of [routineResult, costResult, itemResult, unitResult, unitMovementResult, purchaseResult, settingsResult, aquariumResult, faunaData, faunaEntriesData]) {
      if (result.error) throw result.error;
    }
    routines = routineResult.data || [];
    costs = costResult.data || [];
    items.splice(0, items.length, ...(itemResult.data || []));
    units = unitResult.data || [];
    unitMovements = unitMovementResult.data || [];
    purchases.splice(0, purchases.length, ...(purchaseResult.data || []));
    aquariumRows.splice(0, aquariumRows.length, ...(aquariumResult.data || []));
    fauna.splice(0, fauna.length, ...(faunaData.data || []), ...(faunaEntriesData.data || []));
    Object.assign(settings, settingsResult.data || {});
    drawKpis();
    drawEnergy();
    drawRoutines();
    drawCosts();
  };

  const routineFields = [
    { name: "titulo", label: "Nome da rotina", required: true },
    { name: "aquario_id", label: "Aquário (opcional)", type: "search-select", options: aquariums.map(item => ({ value: item.id, label: item.nome })) },
    { name: "categoria_rotina", label: "Categoria", type: "select", required: true, options: routineCategories },
    { name: "frequencia_dias", label: "Repetir a cada (dias)", type: "number", min: 1, step: 1, required: true },
    { name: "ultima_execucao", label: "Última execução", type: "date", required: true },
    { name: "proxima_execucao", label: "Próxima execução", type: "date", required: true },
    { name: "custo_estimado", label: "Custo estimado (R$)", type: "number", min: 0, step: "0.01", required: true },
    { name: "gerar_custo_ao_concluir", label: "Gerar despesa ao concluir", type: "checkbox", value: true },
    { name: "ativo", label: "Rotina ativa", type: "checkbox", value: true },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];

  const openRoutine = async existing => {
    await formModal({
      title: existing ? "Editar rotina" : "Nova rotina",
      fields: routineFields,
      record: existing || { ultima_execucao: localDate(), proxima_execucao: localDate(), frequencia_dias: 7, custo_estimado: 0, gerar_custo_ao_concluir: true, ativo: true },
      onSave: async (values, _record, modalRoot) => {
        const payload = {
          ...values,
          aquario_id: values.aquario_id || null,
          frequencia_dias: Number(values.frequencia_dias),
          custo_estimado: Number(values.custo_estimado),
          gerar_custo_ao_concluir: values.gerar_custo_ao_concluir === true,
          ativo: values.ativo === true
        };
        const result = existing
          ? await supabase.from("cronogramas_manutencao").update(payload).eq("id", existing.id)
          : await supabase.from("cronogramas_manutencao").insert(payload);
        if (result.error) throw result.error;
        modalRoot.remove();
        toast("Rotina salva.");
        await reload();
      }
    });
  };

  const costFields = [
    { name: "descricao", label: "Descrição", required: true },
    { name: "aquario_id", label: "Aquário (opcional)", type: "search-select", options: aquariums.map(item => ({ value: item.id, label: item.nome })) },
    { name: "categoria_custo", label: "Categoria", type: "select", required: true, options: costCategories },
    { name: "valor", label: "Valor (R$)", type: "number", min: 0, step: "0.01", required: true },
    { name: "data_custo", label: "Data da despesa", type: "date", required: true },
    { name: "local_compra_vendedor", label: "Local / vendedor" },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];

  const openCost = async existing => {
    await formModal({
      title: existing ? "Editar despesa" : "Nova despesa",
      fields: costFields,
      record: existing || { data_custo: localDate(), valor: 0 },
      onSave: async (values, _record, modalRoot) => {
        const payload = { ...values, aquario_id: values.aquario_id || null, valor: Number(values.valor) };
        const result = existing
          ? await supabase.from("custos_manutencao").update(payload).eq("id", existing.id)
          : await supabase.from("custos_manutencao").insert(payload);
        if (result.error) throw result.error;
        modalRoot.remove();
        toast("Despesa salva.");
        await reload();
      }
    });
  };

  const editTariff = async () => {
    await formModal({
      title: "Tarifa de energia",
      fields: [{ name: "tarifa_kwh", label: "Valor por kWh (R$)", type: "number", min: 0, step: "0.0001", required: true }],
      record: settings,
      onSave: async (values, _record, modalRoot) => {
        const { data: userResult, error: userError } = await supabase.auth.getUser();
        if (userError) throw userError;
        const { error } = await supabase.from("user_settings").upsert({
          user_id: userResult.user.id,
          tarifa_kwh: Number(values.tarifa_kwh),
          moeda: settings.moeda || "BRL"
        }, { onConflict: "user_id" });
        if (error) throw error;
        modalRoot.remove();
        toast("Tarifa atualizada.");
        await reload();
      }
    });
  };

  const concludeRoutine = async routine => {
    const fields = [
      { name: "data_execucao", label: "Data da execução", type: "date", required: true, value: localDate() },
      ...(routine.gerar_custo_ao_concluir
        ? [{ name: "valor_real", label: "Custo real (R$)", type: "number", min: 0, step: "0.01", value: routine.custo_estimado }]
        : [])
    ];
    await formModal({
      title: `Concluir — ${routine.titulo}`,
      fields,
      onSave: async (values, _record, modalRoot) => {
        const { error } = await supabase.rpc("concluir_cronograma_manutencao", {
          p_cronograma_id: routine.id,
          p_data_execucao: values.data_execucao,
          p_valor_real: values.valor_real === null || values.valor_real === undefined
            ? null
            : Number(values.valor_real)
        });
        if (error) throw error;
        modalRoot.remove();
        toast("Execução registrada e próxima data atualizada.");
        await reload();
      }
    });
  };

  const deleteRecord = async (table, record, label, reloadAfter) => {
    if (!confirm(`Excluir ${label}?`)) return;
    const { error } = await supabase.from(table).delete().eq("id", record.id);
    if (error) throw error;
    toast(`${label} excluída.`);
    await reloadAfter();
  };

  root.querySelector("#routine-add").onclick = () => run(() => openRoutine());
  root.querySelector("#cost-add").onclick = () => run(() => openCost());
  root.querySelector("#tariff-edit").onclick = () => run(editTariff);
  root.querySelector("#routine-rows").addEventListener("click", event => {
    const button = event.target.closest("[data-complete],[data-edit-routine],[data-delete-routine]");
    if (!button) return;
    const routine = routines.find(row => row.id === (button.dataset.complete || button.dataset.editRoutine || button.dataset.deleteRoutine));
    if (button.dataset.complete) run(() => concludeRoutine(routine));
    if (button.dataset.editRoutine) run(() => openRoutine(routine));
    if (button.dataset.deleteRoutine) run(() => deleteRecord("cronogramas_manutencao", routine, "esta rotina", reload));
  });
  root.querySelector("#cost-rows").addEventListener("click", event => {
    const button = event.target.closest("[data-edit-cost],[data-delete-cost]");
    if (!button) return;
    const cost = costs.find(row => row.id === (button.dataset.editCost || button.dataset.deleteCost));
    if (button.dataset.editCost) run(() => openCost(cost));
    if (button.dataset.deleteCost) run(() => deleteRecord("custos_manutencao", cost, "esta despesa", reload));
  });

  await reload();
}
