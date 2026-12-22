import { confirmAction } from "./confirm.js";
import { supabase } from "../supabaseClient.js";
import { run, toast } from "../app.js";
import { aquariumOptions, attachCatalogManager, brl, dateBR, esc, fetchCatalogOptions, formModal, localDate } from "./shared.js";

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
      <div><div class="eyebrow">CUSTOS E MANUTENÇÃO</div><h1>Financeiro</h1>
      <p class="muted">Acompanhe investimentos, consumo estimado de energia e despesas.</p></div>
      <label class="field inline-field" for="finance-aquarium">Aquário
        <select class="search" id="finance-aquarium"><option value="">Todos os aquários</option></select>
      </label>
    </div>
    <section class="kpi-grid" id="finance-kpis"></section>
    <section class="card section-card"><div class="section-head"><div><h2>Estimativa de energia</h2>
      <p class="muted">Cálculo mensal por equipamento: potência × horas diárias × 30 × tarifa.</p><p class="muted" id="tariff-label"></p></div>
      <button class="btn" id="tariff-edit">Tarifa de energia</button></div>
      <div class="tablewrap"><table><thead><tr><th>Equipamento</th><th>Aquário</th><th>Potência</th><th>Uso diário</th><th>Consumo mensal</th><th>Custo mensal</th></tr></thead>
      <tbody id="energy-rows"></tbody></table></div></section>
    <section class="card section-card"><div class="section-head"><div><h2>Despesas</h2>
      <p class="muted">Lance custos de manutenção e consulte compras em Itens.</p></div>
      <button class="btn primary" id="cost-add"><i class="fa-solid fa-plus"></i> Nova despesa</button></div>
      <div class="tablewrap"><table><thead><tr><th>Data</th><th>Descrição</th><th>Aquário</th><th>Categoria</th><th>Valor</th><th>Ações</th></tr></thead>
      <tbody id="cost-rows"></tbody></table></div></section>`;

  const [aquariums, aquariumsResult, itemsResult, allocationsResult, faunaResult, faunaEntriesResult, costsResult, settingsResult] = await Promise.all([
    aquariumOptions(),
    supabase.from("aquarios").select("*"),
    supabase.from("itens").select("*,catalogo_itens(usa_energia)"),
    supabase.from("itens_energia_aquarios").select("item_id,posicao,aquario_id"),
    supabase.from("fauna").select("custo_total,aquario_id"),
    supabase.from("fauna_entradas").select("custo_total,aquario_id"),
    supabase.from("custos_manutencao").select("*").order("data_custo", { ascending: false }),
    supabase.from("user_settings").select("*").maybeSingle()
  ]);
  for (const result of [aquariumsResult, itemsResult, allocationsResult, faunaResult, faunaEntriesResult, costsResult, settingsResult]) {
    if (result.error) throw result.error;
  }
  const aquariumRows = aquariumsResult.data || [];
  const items = itemsResult.data || [];
  let allocations = allocationsResult.data || [];
  const fauna = [...(faunaResult.data || []), ...(faunaEntriesResult.data || [])];
  let costs = costsResult.data || [];
  const settings = settingsResult.data || { tarifa_kwh: 0.9, moeda: "BRL" };
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  const aquariumFilter = root.querySelector("#finance-aquarium");
  aquariumFilter.innerHTML = `<option value="">Todos os aquários</option>${aquariums.map(aquarium =>
    `<option value="${esc(aquarium.id)}">${esc(aquarium.nome)}</option>`).join("")}`;
  let activeAquariumId = "";
  const inContext = row => !activeAquariumId || row.aquario_id === activeAquariumId;
  const equipmentForEnergy = () => {
    const itemById = new Map(items.map(item => [item.id, item]));
    return allocations.filter(allocation => allocation.aquario_id && inContext(allocation)).flatMap(allocation => {
      const item = itemById.get(allocation.item_id);
      return item?.catalogo_itens?.usa_energia
        ? [{ ...item, aquario_id: allocation.aquario_id, equipmentName: `${item.subcategoria_item} · ${allocation.posicao}` }]
        : [];
    });
  };
  const itemValueInContext = item => {
    const value = Number(item.custo_aquisicao || 0);
    if (!activeAquariumId) return value;
    if (!item.catalogo_itens?.usa_energia) return inContext(item) ? value : 0;
    const quantity = Number(item.quantidade_compra || 0);
    if (quantity <= 0) return 0;
    const allocated = allocations.filter(row => row.item_id === item.id && row.aquario_id === activeAquariumId).length;
    return value * allocated / quantity;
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
    const monthEnd = `${month}-31`;
    const monthlyExpenses = costs.filter(row => inContext(row) && row.data_custo >= monthStart && row.data_custo <= monthEnd)
      .reduce((sum, row) => sum + Number(row.valor || 0), 0);
    const monthlyPurchases = items.filter(row => row.data_compra >= monthStart && row.data_compra <= monthEnd)
      .reduce((sum, row) => sum + itemValueInContext(row), 0);
    const itemInvestments = items.reduce((sum, item) => sum + itemValueInContext(item), 0);
    const aquariumInvestments = aquariumRows.filter(aquarium => !activeAquariumId || aquarium.id === activeAquariumId)
      .reduce((sum, aquarium) => sum + Number(aquarium.custo_aquisicao || 0), 0);
    const faunaInvestment = fauna.filter(inContext).reduce((sum, row) => sum + Number(row.custo_total || 0), 0);
    const energyItems = equipmentForEnergy();
    const energyKwh = energyItems.reduce((sum, item) =>
      sum + Number(item.potencia_watts || 0) * Number(item.horas_uso_dia || 0) * 30 / 1000, 0);
    const energyCost = energyKwh * Number(settings.tarifa_kwh || 0);
    root.querySelector("#finance-kpis").innerHTML = [
      ["Investido em aquários e itens", brl(aquariumInvestments + itemInvestments)],
      ["Investido em fauna", brl(faunaInvestment)],
      ["Despesas neste mês", brl(monthlyExpenses + monthlyPurchases)],
      ["Energia prevista / mês", `${energyKwh.toFixed(2)} kWh · ${brl(energyCost)}`]
    ].map(([label, value]) => `<article class="card kpi"><span>${label}</span><strong>${value}</strong></article>`).join("");
    root.querySelector("#tariff-label").textContent = `Tarifa atual: ${brl(settings.tarifa_kwh)} / kWh`;
  };

  const reload = async () => {
    const [costResult, itemResult, allocationResult, settingsResult, aquariumResult, faunaData, faunaEntriesData] = await Promise.all([
      supabase.from("custos_manutencao").select("*").order("data_custo", { ascending: false }),
      supabase.from("itens").select("*,catalogo_itens(usa_energia)"),
      supabase.from("itens_energia_aquarios").select("item_id,posicao,aquario_id"),
      supabase.from("user_settings").select("*").maybeSingle(),
      supabase.from("aquarios").select("*"),
      supabase.from("fauna").select("custo_total,aquario_id"),
      supabase.from("fauna_entradas").select("custo_total,aquario_id")
    ]);
    for (const result of [costResult, itemResult, allocationResult, settingsResult, aquariumResult, faunaData, faunaEntriesData]) {
      if (result.error) throw result.error;
    }
    costs = costResult.data || [];
    items.splice(0, items.length, ...(itemResult.data || []));
    allocations = allocationResult.data || [];
    aquariumRows.splice(0, aquariumRows.length, ...(aquariumResult.data || []));
    fauna.splice(0, fauna.length, ...(faunaData.data || []), ...(faunaEntriesData.data || []));
    Object.assign(settings, settingsResult.data || {});
    drawKpis();
    drawEnergy();
    drawCosts();
  };

  const costFields = [
    { name: "descricao", label: "Descrição", required: true },
    { name: "aquario_id", label: "Aquário (opcional)", type: "search-select", options: aquariums.map(item => ({ value: item.id, label: item.nome })) },
    { name: "categoria_custo", label: "Categoria", type: "select", required: true, options: costCategories },
    { name: "valor", label: "Valor (R$)", type: "number", min: 0, step: "0.01", required: true },
    { name: "data_custo", label: "Data da despesa", type: "date", required: true },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];

  const openCost = async existing => {
    let suppliers = await fetchCatalogOptions("fornecedores");
    const fields = [
      ...costFields.slice(0, 5),
      { name: "fornecedor_id", label: "Local / vendedor", type: "select", placeholder: "Selecione...", options: suppliers.map(row => ({ value: row.id, label: row.nome })) },
      ...costFields.slice(5)
    ];
    await formModal({
      title: existing ? "Editar despesa" : "Nova despesa",
      fields,
      record: {
        ...(existing || { data_custo: localDate(), valor: 0 }),
        fornecedor_id: existing?.fornecedor_id || suppliers.find(row =>
          row.nome.toLocaleLowerCase("pt-BR") === (existing?.local_compra_vendedor || "").toLocaleLowerCase("pt-BR"))?.id
      },
      onOpen: modalRoot => attachCatalogManager(modalRoot.querySelector('[name="fornecedor_id"]'), {
        table: "fornecedores", title: "Fornecedor", onChange: rows => { suppliers = rows; }
      }),
      onSave: async (values, _record, modalRoot) => {
        const payload = {
          ...values, aquario_id: values.aquario_id || null, valor: Number(values.valor),
          fornecedor_id: values.fornecedor_id || null,
          local_compra_vendedor: suppliers.find(row => row.id === values.fornecedor_id)?.nome || null
        };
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

  const deleteRecord = async (table, record, label, reloadAfter) => {
    if (!await confirmAction(`Excluir ${label}?`)) return;
    const { error } = await supabase.from(table).delete().eq("id", record.id);
    if (error) throw error;
    toast(`${label} excluída.`);
    await reloadAfter();
  };

  root.querySelector("#cost-add").onclick = () => run(() => openCost());
  root.querySelector("#tariff-edit").onclick = () => run(editTariff);
  aquariumFilter.onchange = () => {
    activeAquariumId = aquariumFilter.value;
    drawKpis();
    drawEnergy();
    drawCosts();
  };
  root.querySelector("#cost-rows").addEventListener("click", event => {
    const button = event.target.closest("[data-edit-cost],[data-delete-cost]");
    if (!button) return;
    const cost = costs.find(row => row.id === (button.dataset.editCost || button.dataset.deleteCost));
    if (button.dataset.editCost) run(() => openCost(cost));
    if (button.dataset.deleteCost) run(() => deleteRecord("custos_manutencao", cost, "esta despesa", reload));
  });

  await reload();
}
