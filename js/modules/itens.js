import { confirmAction } from "./confirm.js";
import { supabase, deleteMedia, signedMediaUrl, uploadMedia } from "../supabaseClient.js";
import { modal, run, toast } from "../app.js";
import { aquariumOptions, attachCatalogManager, attachFilterToggle, attachImagePreview, brl, dateBR, enhanceCatalogSelect, esc, formModal, localDate, normalizeSuggestion, openCatalogList } from "./shared.js";
let groups = [];
let catalogItems = [];
let measures = [];
let brands = [];
let suppliers = [];
const catalogItemById = id => catalogItems.find(item => item.id === id);
const groupById = id => groups.find(group => group.id === id);
const groupByKey = key => groups.find(group => group.chave === key);
const groupLabel = key => groupByKey(key)?.nome || key || "Sem grupo";
const groupPart = value => (value || "").trim().replace(/\s+/g, " ").toLocaleLowerCase("pt-BR");
export const itemGroupKey = item => JSON.stringify([
  item.grupo_item, groupPart(item.subcategoria_item)
]);
export function groupItems(items) {
  const grouped = new Map();
  for (const item of items) {
    const key = itemGroupKey(item);
    if (!grouped.has(key)) grouped.set(key, []);
    grouped.get(key).push(item);
  }
  return [...grouped].map(([key, records]) => ({ key, records }));
}
export function itemBalances(records) {
  const balances = new Map();
  for (const item of records) {
    const unit = item.unidade_medida || "un";
    balances.set(unit, (balances.get(unit) || 0) + Number(item.quantidade_compra || 0));
  }
  return [...balances].map(([unit, quantity]) => `${quantity} ${unit}`).join(" · ");
}

async function loadItemCatalogs() {
  const [groupResult, itemResult, measureResult, brandResult, supplierResult] = await Promise.all([
    supabase.from("grupos_itens").select("id,chave,nome,icone").order("nome"),
    supabase.from("catalogo_itens").select("id,grupo_id,nome,id_grandeza,tem_validade,usa_energia").order("nome"),
    supabase.from("grandezas").select("id,sigla,rotulo,ativo").order("rotulo"),
    supabase.from("marcas").select("id,nome").order("nome"),
    supabase.from("fornecedores").select("id,nome").order("nome")
  ]);
  for (const result of [groupResult, itemResult, measureResult, brandResult, supplierResult]) {
    if (result.error) throw result.error;
  }
  groups = groupResult.data || [];
  catalogItems = itemResult.data || [];
  measures = measureResult.data || [];
  if (!measures.length) throw new Error("Não foi possível carregar as unidades de medida.");
  if (measures.some(measure => !measure.rotulo || !measure.sigla)) {
    throw new Error("Há unidades de medida sem rótulo ou sigla no cadastro.");
  }
  brands = brandResult.data || [];
  suppliers = supplierResult.data || [];
}

function taxonomyOptions(type, parentId = "") {
  if (type === "grupo") return groups;
  return catalogItems.filter(row => !parentId || row.grupo_id === parentId);
}

function updateTaxonomySelect(select, type, parentId = "", selectedId = select.value) {
  const options = taxonomyOptions(type, parentId);
  const placeholder = type === "grupo" ? "Selecione um grupo" : "Selecione um item";
  select.innerHTML = `<option value="">${placeholder}</option>${options.map(row =>
    `<option value="${esc(row.id)}">${esc(row.nome)}</option>`).join("")}`;
  select.value = options.some(row => row.id === selectedId) ? selectedId : "";
}

async function refreshTaxonomy(selectedType, selectedId) {
  await loadItemCatalogs();
  document.querySelectorAll(".item-form-step").forEach(panel => {
    const group = panel.querySelector('[name="grupo_catalogo_id"]');
    const item = panel.querySelector('[name="item_catalogo_id"]');
    if (group) updateTaxonomySelect(group, "grupo", "", selectedType === "grupo" ? selectedId : group.value);
    if (item) updateTaxonomySelect(item, "item", group?.value || "", selectedType === "item" ? selectedId : item.value);
  });
}

function openTaxonomyManager(type, parentId = "", select) {
  const rows = taxonomyOptions(type, parentId).map(row => ({
    ...row,
    label: type === "item"
      ? `${row.nome} - ${measures.find(measure => measure.id === row.id_grandeza)?.sigla || "Sem unidade"}`
      : row.nome,
    hint: ""
  }));
  const labels = { grupo: "grupos", item: "itens" };
  const singular = { grupo: "grupo", item: "item" };
  const edit = (existing, dialog) => {
    dialog.remove();
    const fields = [{ name: "nome", label: `Nome do ${singular[type]}`, required: true }];
    const record = existing ? { nome: existing.nome, id_grandeza: existing.id_grandeza,
      tem_validade: existing.tem_validade, usa_energia: existing.usa_energia } : {};
    if (!existing && type === "grupo") fields.push(
      { name: "item", label: "Primeiro item", required: true }
    );
    if (!existing && type === "item") {
      fields.unshift({ name: "grupo_id", label: "Grupo", type: "select", required: true,
        options: groups.map(group => ({ value: group.id, label: group.nome })) });
      record.grupo_id = parentId || "";
    }
    if (type === "item" || !existing) {
      fields.push({ name: "id_grandeza", label: "Unidade de medida", type: "search-select", required: true,
        placeholder: "Selecione uma unidade", options: measures
          .filter(measure => measure.ativo || measure.id === existing?.id_grandeza)
          .map(measure => ({ value: measure.id, label: measure.rotulo })) });
    }
    if (type === "item") fields.push(
      { name: "tem_validade", label: "Controlar a validade desse item?", type: "switch", value: false, fullWidth: true },
      { name: "usa_energia", label: "Esse item usa energia?", type: "switch", value: false, fullWidth: true }
    );
    void formModal({
      title: existing ? `Editar ${singular[type]}` : `Novo ${singular[type]}`,
      fields, record,
      onSave: async (values, _record, formRoot) => {
        const name = values.nome.trim();
        if (!name) throw new Error(`Informe o nome do ${singular[type]}.`);
        if ((type === "item" || !existing) && !values.id_grandeza) {
          throw new Error("Selecione uma unidade de medida.");
        }
        let result;
        if (type === "item") {
          result = await supabase.rpc("salvar_item_catalogo_com_grandeza", {
            p_id: existing?.id || null, p_grupo_id: values.grupo_id || parentId || null,
            p_nome: name, p_id_grandeza: values.id_grandeza,
            p_tem_validade: values.tem_validade, p_usa_energia: values.usa_energia
          });
        } else if (existing) {
          result = await supabase.rpc("renomear_catalogo_item", { p_tipo: type, p_id: existing.id, p_nome: name });
        } else {
          result = await supabase.rpc("criar_grupo_catalogo_com_grandeza", {
            p_nome: name, p_item: values.item, p_permite_validade: false,
            p_id_grandeza: values.id_grandeza
          });
        }
        if (result.error) throw result.error;
        const newId = existing?.id || result.data;
        formRoot.remove();
        await refreshTaxonomy(type, newId);
        if (!select) return;
        if (type === "grupo") {
          select.value = newId;
          const itemSelect = select.closest(".formgrid")?.querySelector('[name="item_catalogo_id"]');
          const firstItem = catalogItems.find(item => item.grupo_id === newId);
          if (itemSelect && firstItem) updateTaxonomySelect(itemSelect, "item", newId, firstItem.id);
          select.dispatchEvent(new Event("change", { bubbles: true }));
        }
        if (type === "item") {
          const groupSelect = select.closest(".formgrid")?.querySelector('[name="grupo_catalogo_id"]');
          if (groupSelect) groupSelect.value = existing?.grupo_id || values.grupo_id || parentId;
          updateTaxonomySelect(select, "item", groupSelect?.value || parentId, newId);
          select.dispatchEvent(new Event("change", { bubbles: true }));
        }
      }
    });
  };
  openCatalogList({
    title: `Gerenciar ${labels[type]}`,
    subtitle: `Pesquise, edite o nome ou adicione ${labels[type]}.`,
    rows,
    onEdit: (row, dialog) => edit(row, dialog),
    onAdd: dialog => edit(null, dialog),
    onDelete: async row => {
      const { error } = await supabase.rpc("excluir_catalogo_item", { p_tipo: type, p_id: row.id });
      if (error) throw error;
      await refreshTaxonomy(type, "");
    }
  });
}

function attachTaxonomyManager(select, type, parent = () => "") {
  const button = enhanceCatalogSelect(select, type);
  button.setAttribute("aria-label", `Gerenciar ${type}`);
  button.addEventListener("click", () => openTaxonomyManager(type, parent(), select));
  return button;
}

export async function renderItens(initialAquariumId = "") {
  const root = document.querySelector("#view");
  const [aquariums, itemsResult, allocationsResult] = await Promise.all([
    aquariumOptions(),
    supabase.from("itens").select("*").order("created_at", { ascending: false }),
    supabase.from("itens_energia_aquarios").select("item_id,posicao,aquario_id").order("posicao")
  ]);
  if (itemsResult.error) throw itemsResult.error;
  if (allocationsResult.error) throw allocationsResult.error;
  await loadItemCatalogs();
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">EQUIPAMENTOS E INSUMOS</div><h1>Itens & Estoque</h1>
      <p class="muted">Organize equipamentos, materiais e consumíveis por grupo.</p></div>
      <div class="pagehead-actions">
        <button class="btn primary" id="item-add"><i class="fa-solid fa-plus"></i> Novo item</button>
        <button class="btn filter-toggle" type="button" id="item-filter-toggle" aria-label="Mostrar filtros" aria-expanded="false" aria-controls="item-filters" title="Mostrar filtros"><img src="./icons/filter.svg" alt=""></button>
      </div>
    </div>
    <section class="kpi-grid" id="item-kpis"></section>
    <div class="toolbar" id="item-filters" hidden><input class="search" id="item-search" type="search" placeholder="Buscar item, marca ou modelo...">
      <select class="search" id="item-aquarium"><option value="">Todos os aquários</option></select>
      <select class="search" id="item-group" aria-label="Filtrar por grupo"><option value="">Todos os grupos</option>
        ${groups.map(group => `<option value="${esc(group.chave)}">${esc(group.nome)}</option>`).join("")}
        <option value="__unclassified">Sem grupo</option></select>
      <select class="search" id="item-subcategory" aria-label="Filtrar por item"><option value="">Todos os itens</option></select>
      <select class="search" id="item-sort" aria-label="Ordenar itens"><option value="recent">Mais recentes</option><option value="name">Item</option><option value="cost">Custo</option></select>
      <button class="btn" type="button" id="item-view-toggle">Ver em grade</button></div>
    <div class="inventory-results"><section class="card tablewrap" id="item-list"><table><thead><tr><th>Item</th><th>Grupo</th><th>Aquário</th><th>Qtd.</th><th>Custo</th><th>Compras</th><th>Ações</th></tr></thead>
      <tbody id="item-rows"><tr><td colspan="7" class="empty">Carregando...</td></tr></tbody></table></section>
      <section id="item-grid" class="inventory-grid" hidden></section></div>`;
  attachFilterToggle(root.querySelector("#item-filter-toggle"), root.querySelector("#item-filters"));
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  const aquariumFilter = root.querySelector("#item-aquarium");
  aquariumFilter.innerHTML = `<option value="">Todos os aquários</option>${aquariums.map(aquarium =>
    `<option value="${esc(aquarium.id)}">${esc(aquarium.nome)}</option>`).join("")}`;
  aquariumFilter.value = aquariums.some(aquarium => aquarium.id === initialAquariumId) ? initialAquariumId : "";
  let items = itemsResult.data || [];
  let allocations = allocationsResult.data || [];
  let gridView = false;
  let visibleGroups = [];

  const usesEnergy = item => Boolean(catalogItemById(item.item_catalogo_id)?.usa_energia);
  const allocationsFor = item => allocations.filter(row => row.item_id === item.id);
  const aquariumIdsFor = item => usesEnergy(item)
    ? allocationsFor(item).map(row => row.aquario_id).filter(Boolean)
    : item.aquario_id ? [item.aquario_id] : [];
  const inAquarium = (item, aquariumId) => !aquariumId || aquariumIdsFor(item).includes(aquariumId);

  const draw = async () => {
    const query = root.querySelector("#item-search").value.trim().toLocaleLowerCase("pt-BR");
    const group = root.querySelector("#item-group").value;
    const aquariumId = aquariumFilter.value;
    const subcategoryFilter = root.querySelector("#item-subcategory");
    const selectedSubcategory = subcategoryFilter.value;
    subcategoryFilter.setAttribute("aria-label", "Filtrar por item");
    const subcategories = [...new Set(items.filter(item =>
      !group || (group === "__unclassified" ? !item.grupo_item : item.grupo_item === group)).map(item => item.subcategoria_item).filter(Boolean))]
      .sort((a, b) => a.localeCompare(b, "pt-BR"));
    subcategoryFilter.innerHTML = `<option value="">Todos os itens</option>${subcategories.map(name => `<option value="${esc(name)}">${esc(name)}</option>`).join("")}`;
    subcategoryFilter.value = subcategories.includes(selectedSubcategory) ? selectedSubcategory : "";
    const subcategory = subcategoryFilter.value;
    const visible = items.filter(item => inAquarium(item, aquariumId) &&
      (!group || (group === "__unclassified" ? !item.grupo_item : item.grupo_item === group)) &&
      (!subcategory || item.subcategoria_item === subcategory) && (!query ||
      `${groupLabel(item.grupo_item)} ${item.subcategoria_item || ""} ${item.marca || ""} ${item.modelo || ""} ${item.local_compra_vendedor || ""} ${item.observacoes || ""}`.toLocaleLowerCase("pt-BR").includes(query)));
    const sort = root.querySelector("#item-sort").value;
    if (sort === "name") visible.sort((a, b) => a.subcategoria_item.localeCompare(b.subcategoria_item, "pt-BR"));
    if (sort === "cost") visible.sort((a, b) => Number(a.custo_aquisicao) - Number(b.custo_aquisicao));
    visibleGroups = groupItems(visible);
    const contextItems = items.filter(item => inAquarium(item, aquariumId));
    root.querySelector("#item-kpis").innerHTML = [
      ["Itens cadastrados", groupItems(contextItems).length],
      ["Equipamentos", groupItems(contextItems.filter(item => item.grupo_item === "equipamentos")).length]
    ].map(([label, count]) => `<div class="card kpi"><span>${label}</span><strong>${count}</strong></div>`).join("");
    const tbody = root.querySelector("#item-rows");
    const cards = root.querySelector("#item-grid");
    root.querySelector("#item-list").hidden = gridView;
    cards.hidden = !gridView;
    if (!visible.length) {
      tbody.innerHTML = `<tr><td colspan="7" class="empty">Nenhum item encontrado.</td></tr>`;
      cards.innerHTML = `<p class="empty">Nenhum item encontrado.</p>`;
      return;
    }
    tbody.innerHTML = visibleGroups.map((group, index) => {
      const item = group.records[0];
      const photo = group.records.find(row => row.storage_path);
      return `<tr><td><div class="fauna-name">${photo ? `<img data-item-photo="${esc(photo.id)}" alt="" loading="lazy">` : ""}
        <span>${esc(item.subcategoria_item)}</span></div></td>
        <td>${esc(groupLabel(item.grupo_item))}</td>
        <td>${esc([...new Set(group.records.flatMap(row => aquariumIdsFor(row).map(id => aquariumById.get(id)?.nome)).filter(Boolean))].join(" · ") || "—")}</td>
        <td>${esc(itemBalances(group.records))}</td>
        <td>${brl(group.records.reduce((sum, row) => sum + Number(row.custo_aquisicao || 0), 0))}</td>
        <td>${group.records.length} compra(s)</td><td><button class="btn" data-item-group-details="${index}">Ver detalhes</button></td></tr>`;
    }).join("");
    cards.innerHTML = visibleGroups.map((group, index) => {
      const item = group.records[0];
      const photo = group.records.find(row => row.storage_path);
      return `<article class="card section-card">
        <div class="fauna-name">${photo ? `<img data-item-photo="${esc(photo.id)}" alt="" loading="lazy">` : ""}
          <strong>${esc(item.subcategoria_item)}</strong></div>
        <p class="muted">${esc(groupLabel(item.grupo_item))}</p>
        <p>${esc(itemBalances(group.records))} · ${group.records.length} compra(s)</p>
        <button class="btn" data-item-group-details="${index}">Ver detalhes</button></article>`;
    }).join("");
    await Promise.all(visible.filter(item => item.storage_path).map(async item => {
      const url = await signedMediaUrl(item.storage_path);
      root.querySelectorAll(`[data-item-photo="${CSS.escape(item.id)}"]`).forEach(image => { image.src = url; });
    }));
  };

  const fields = [
    { name: "grupo_catalogo_id", label: "Grupo", type: "select", required: true, options: groups.map(group => ({ value: group.id, label: group.nome })) },
    { name: "item_catalogo_id", label: "Item", type: "select", required: true, options: catalogItems.map(item => ({ value: item.id, label: item.nome })) },
    { name: "marca_id", label: "Marca", type: "select", placeholder: "Selecione...", options: brands.map(brand => ({ value: brand.id, label: brand.nome })) },
    { name: "modelo", label: "Modelo" },
    { name: "custo_unitario", label: "Valor unitário (R$)", type: "number", min: 0, step: "0.01" },
    { name: "custo_aquisicao", label: "Valor total (R$)", type: "number", min: 0, step: "0.01" },
    { name: "data_compra", label: "Data da compra", type: "date", required: true, value: localDate() },
    { name: "quantidade_atual", label: "Quantidade da compra", type: "number", min: 0.001, step: "0.001", value: 1, required: true },
    { name: "data_validade", label: "Data de validade (opcional)", type: "date" },
    { name: "fornecedor_id", label: "Vendedor", type: "select", placeholder: "Selecione...", options: suppliers.map(supplier => ({ value: supplier.id, label: supplier.nome })) },
    { name: "aquario_id", label: "Aquário (opcional)", type: "search-select", placeholder: "Pesquise um aquário", options:
      aquariums.map(aquarium => ({ value: aquarium.id, label: aquarium.nome })) },
    { name: "potencia_watts", label: "Potência (W)", type: "number", min: 0, step: "0.01", value: 0 },
    { name: "horas_uso_dia", label: "Uso diário", type: "select", value: 0, options: [0, 1, 2, 3, 6, 8, 12, 24].map(value => ({ value, label: `${value} h` })) },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];

  const openForm = async (existing, selectedGroup = "", groupDefaults = null) => {
    await formModal({
      title: existing ? "Editar item" : "Novo item",
      fields,
      record: {
        ...(existing ? {
          ...existing,
          grupo_catalogo_id: existing.grupo_catalogo_id || groupByKey(existing.grupo_item)?.id,
          item_catalogo_id: existing.item_catalogo_id || catalogItems.find(item =>
            item.grupo_id === groupByKey(existing.grupo_item)?.id &&
            normalizeSuggestion(item.nome) === normalizeSuggestion(existing.subcategoria_item))?.id,
          marca_id: existing.marca_id || brands.find(brand => normalizeSuggestion(brand.nome) === normalizeSuggestion(existing.marca))?.id,
          fornecedor_id: existing.fornecedor_id || suppliers.find(supplier => normalizeSuggestion(supplier.nome) === normalizeSuggestion(existing.local_compra_vendedor))?.id
        } : {
          grupo_catalogo_id: groups.find(group => group.chave === selectedGroup || group.id === selectedGroup)?.id,
          item_catalogo_id: groupDefaults?.item_catalogo_id || catalogItems.find(item =>
            item.grupo_id === groups.find(group => group.chave === selectedGroup || group.id === selectedGroup)?.id &&
            normalizeSuggestion(item.nome) === normalizeSuggestion(groupDefaults?.subcategoria_item))?.id
        }),
        ...(existing ? { quantidade_atual: existing.quantidade_compra } : {})
      },
      onOpen: modalRoot => {
        const quantity = modalRoot.querySelector('[name="quantidade_atual"]');
        if (existing) {
          quantity.readOnly = true;
          quantity.closest(".field").insertAdjacentHTML("beforeend", `<small class="muted">Quantidade originalmente comprada.</small>`);
        }
        const groupInput = modalRoot.querySelector('[name="grupo_catalogo_id"]');
        const itemInput = modalRoot.querySelector('[name="item_catalogo_id"]');
        const brandInput = modalRoot.querySelector('[name="marca_id"]');
        const supplierInput = modalRoot.querySelector('[name="fornecedor_id"]');
        const validity = modalRoot.querySelector('[name="data_validade"]');
        const aquariumInput = modalRoot.querySelector('[name="aquario_id"]');
        const aquariumSearch = modalRoot.querySelector('[data-search-select="aquario_id"]');
        const energyInputs = ["potencia_watts", "horas_uso_dia"]
          .map(name => modalRoot.querySelector(`[name="${name}"]`));
        const unitCost = modalRoot.querySelector('[name="custo_unitario"]');
        const totalCost = modalRoot.querySelector('[name="custo_aquisicao"]');
        let totalManuallyEdited = existing
          ? Math.abs(Number(existing.custo_aquisicao || 0) - Number(existing.quantidade_compra || 0) * Number(existing.custo_unitario || 0)) > 0.009
          : false;
        const calculateTotal = () => {
          if (!totalManuallyEdited && unitCost.value !== "") totalCost.value = (Number(quantity.value || 0) * Number(unitCost.value || 0)).toFixed(2);
        };
        quantity.addEventListener("input", calculateTotal);
        unitCost.addEventListener("input", () => { totalManuallyEdited = false; calculateTotal(); });
        totalCost.addEventListener("input", () => {
          totalManuallyEdited = true;
          if (totalCost.value !== "" && Number(quantity.value) > 0) unitCost.value = (Number(totalCost.value) / Number(quantity.value)).toFixed(2);
        });
        const updateItems = () => updateTaxonomySelect(itemInput, "item", groupInput.value);
        groupInput.addEventListener("change", updateItems);
        updateItems();
        if (groupDefaults) {
          groupInput.disabled = true;
          itemInput.disabled = true;
        } else {
          attachTaxonomyManager(groupInput, "grupo");
          attachTaxonomyManager(itemInput, "item", () => groupInput.value);
        }
        attachCatalogManager(brandInput, { table: "marcas", title: "Marca", onChange: rows => { brands = rows; } });
        attachCatalogManager(supplierInput, { table: "fornecedores", title: "Fornecedor", onChange: rows => { suppliers = rows; } });
        const fileField = document.createElement("div");
        fileField.className = "field field-wide";
        fileField.innerHTML = `<label for="item-photo-file">Foto (opcional)</label>
          <input id="item-photo-file" type="file" accept="image/jpeg,image/png,image/webp">
          <small class="muted">${existing?.storage_path ? "Selecione outra foto para substituir a atual." : "JPG, PNG ou WEBP; até 5 MB."}</small>`;
        modalRoot.querySelector(".formgrid").append(fileField);
        attachImagePreview(fileField.querySelector('input[type="file"]'));

        let energySelections = existing ? allocationsFor(existing).map(row => row.aquario_id || "") : [];
        const energyAssignments = document.createElement("div");
        energyAssignments.className = "field-wide";
        const rememberAssignments = () => {
          energyAssignments.querySelectorAll("[data-energy-aquarium]").forEach(select => {
            energySelections[Number(select.dataset.energyAquarium)] = select.value;
          });
        };
        const renderAssignments = () => {
          rememberAssignments();
          const count = Number(quantity.value);
          if (!Number.isSafeInteger(count) || count < 1) {
            energyAssignments.innerHTML = "";
            return;
          }
          const label = catalogItemById(itemInput.value)?.nome || "Item";
          energyAssignments.innerHTML = Array.from({ length: count }, (_, index) =>
            `<div class="field"><label for="item-energy-aquarium-${index}">${esc(label)} ${index + 1} — Defina o aquário</label>
              <select id="item-energy-aquarium-${index}" data-energy-aquarium="${index}">
                <option value="">Não está em uso</option>${aquariums.map(aquarium =>
                  `<option value="${esc(aquarium.id)}"${energySelections[index] === aquarium.id ? " selected" : ""}>${esc(aquarium.nome)}</option>`).join("")}
              </select></div>`).join("") +
            `<p class="muted">Selecione o aquário de cada ${esc(label)}. Deixar em branco não contará para o consumo de energia.</p>`;
        };
        const toggle = () => {
          const usesEnergy = Boolean(catalogItemById(itemInput.value)?.usa_energia);
          energyInputs.forEach(input => { input.disabled = !usesEnergy; });
          const permitsValidity = Boolean(catalogItemById(itemInput.value)?.tem_validade);
          validity.closest(".field").hidden = !permitsValidity;
          aquariumInput.closest(".field").hidden = usesEnergy;
          aquariumSearch.disabled = usesEnergy;
          quantity.step = usesEnergy ? "1" : "0.001";
          quantity.min = usesEnergy ? "1" : "0.001";
          if (usesEnergy) renderAssignments();
        };
        groupInput.addEventListener("change", toggle);
        itemInput.addEventListener("change", toggle);
        quantity.addEventListener("change", toggle);

        const form = modalRoot.querySelector("form");
        const grid = form.querySelector(".formgrid");
        const steps = [
          { title: "Identificação e compra", names: ["grupo_catalogo_id", "item_catalogo_id", "marca_id", "modelo", "custo_unitario", "custo_aquisicao", "data_compra", "quantidade_atual", "data_validade", "fornecedor_id", "aquario_id", "observacoes"] },
          { title: "Consumo energético", names: ["potencia_watts", "horas_uso_dia"] }
        ];
        const panels = steps.map((step, index) => {
          const panel = document.createElement("section");
          panel.className = "item-form-step";
          panel.hidden = index !== 0;
          const heading = document.createElement("h3");
          heading.textContent = `${index + 1}. ${step.title}`;
          const stepGrid = document.createElement("div");
          stepGrid.className = "formgrid";
          step.names.forEach(name => {
            stepGrid.append(grid.querySelector(`[name="${name}"]`).closest(".field"));
          });
          if (index === 1) stepGrid.append(energyAssignments);
          if (index === 0) stepGrid.append(fileField);
          panel.append(heading, stepGrid);
          grid.before(panel);
          return panel;
        });
        grid.remove();
        const actions = form.querySelector(".form-actions");
        const save = actions.querySelector('[type="submit"]');
        const back = document.createElement("button");
        back.type = "button";
        back.className = "btn";
        back.textContent = "Voltar";
        const next = document.createElement("button");
        next.type = "button";
        next.className = "btn primary";
        next.textContent = "Próximo";
        actions.insertBefore(back, save);
        actions.insertBefore(next, save);
        let currentStep = 0;
        const activeSteps = () => catalogItemById(itemInput.value)?.usa_energia ? [0, 1] : [0];
        const showStep = index => {
          const visibleSteps = activeSteps();
          currentStep = index;
          panels.forEach((panel, i) => { panel.hidden = i !== index; });
          panels[index].querySelector("h3").textContent = `${visibleSteps.indexOf(index) + 1}. ${steps[index].title}`;
          back.hidden = index === visibleSteps[0];
          next.hidden = index === visibleSteps[visibleSteps.length - 1];
          save.hidden = !next.hidden;
        };
        const moveToStep = index => {
          showStep(index);
          const heading = panels[index].querySelector("h3");
          heading.tabIndex = -1;
          heading.focus({ preventScroll: true });
          form.closest(".modal").scrollTop = 0;
        };
        const validateStep = index => {
          const invalid = [...panels[index].querySelectorAll("input, select, textarea")]
            .find(control => !control.closest("[hidden]") && !control.checkValidity());
          if (!invalid) return true;
          showStep(index);
          invalid.reportValidity();
          return false;
        };
        const advance = () => {
          const visibleSteps = activeSteps();
          if (validateStep(currentStep)) {
            if (catalogItemById(itemInput.value)?.usa_energia) renderAssignments();
            moveToStep(visibleSteps[visibleSteps.indexOf(currentStep) + 1]);
          }
        };
        form.noValidate = true;
        back.onclick = () => {
          const visibleSteps = activeSteps();
          moveToStep(visibleSteps[visibleSteps.indexOf(currentStep) - 1]);
        };
        next.onclick = advance;
        form.addEventListener("submit", event => {
          const visibleSteps = activeSteps();
          if (currentStep !== visibleSteps[visibleSteps.length - 1]) {
            event.preventDefault();
            event.stopImmediatePropagation();
            advance();
            return;
          }
          for (const index of activeSteps()) {
            showStep(index);
            if (!validateStep(index)) {
              event.preventDefault();
              event.stopImmediatePropagation();
              return;
            }
          }
          showStep(visibleSteps[visibleSteps.length - 1]);
        }, true);
        groupInput.addEventListener("change", () => showStep(0));
        itemInput.addEventListener("change", () => showStep(0));
        toggle();
        showStep(0);
      },
      onSave: async (values, record, modalRoot) => {
        const selectedGroup = groupById(values.grupo_catalogo_id);
        const selectedItem = catalogItemById(values.item_catalogo_id);
        if (!selectedGroup || !selectedItem || selectedItem.grupo_id !== selectedGroup.id) {
          throw new Error("Selecione um grupo e um item compatíveis.");
        }
        if (!selectedItem.usa_energia) {
          delete values.potencia_watts;
          delete values.horas_uso_dia;
        }
        values.grupo_item = selectedGroup.chave;
        values.subcategoria_item = selectedItem.nome;
        values.marca = brands.find(brand => brand.id === values.marca_id)?.nome || null;
        values.local_compra_vendedor = suppliers.find(supplier => supplier.id === values.fornecedor_id)?.nome || null;
        ["grupo_item", "subcategoria_item", "marca", "modelo", "local_compra_vendedor"].forEach(name => {
          values[name] = values[name]?.trim() || null;
        });
        if (!selectedItem.tem_validade) {
          values.data_validade = record.id && record.item_catalogo_id === selectedItem.id ? record.data_validade : null;
        }
        const purchaseQuantity = Number(record.id ? record.quantidade_compra : values.quantidade_atual);
        if (selectedItem.usa_energia && (!Number.isSafeInteger(purchaseQuantity) || purchaseQuantity < 1)) {
          throw new Error("A quantidade de itens que usam energia deve ser um número inteiro positivo.");
        }
        const total = values.custo_aquisicao === null ? null : Number(values.custo_aquisicao);
        const unit = values.custo_unitario === null ? null : Number(values.custo_unitario);
        values.custo_unitario = unit ?? (purchaseQuantity ? Number(((total ?? 0) / purchaseQuantity).toFixed(2)) : 0);
        values.custo_aquisicao = total ?? Number((purchaseQuantity * values.custo_unitario).toFixed(2));
        values.quantidade_compra = purchaseQuantity;
        delete values.quantidade_atual;
        values.unidade_medida = record.id && record.item_catalogo_id === selectedItem.id
          ? record.unidade_medida
          : measures.find(measure => measure.id === selectedItem.id_grandeza)?.sigla;
        if (!values.unidade_medida) throw new Error("A unidade de medida do item não foi encontrada.");
        const data = {
          ...values,
          id: record.id || null,
          foto_url: record.foto_url || null,
          storage_path: record.storage_path || null
        };
        const selectedAquariums = selectedItem.usa_energia
          ? [...modalRoot.querySelectorAll("[data-energy-aquarium]")].map(select => select.value || null)
          : null;
        if (selectedItem.usa_energia && selectedAquariums.length !== purchaseQuantity) {
          throw new Error("Não foi possível carregar os aquários de todas as unidades. Reabra o formulário.");
        }
        if (selectedItem.usa_energia) data.aquario_id = null;
        const file = modalRoot.querySelector("#item-photo-file").files[0];
        let uploadedPath;
        if (file) {
          const uploaded = await uploadMedia(file, "itens");
          uploadedPath = uploaded.path;
          data.foto_url = "";
          data.storage_path = uploaded.path;
        }
        const result = await supabase.rpc("salvar_item_compra", {
          p_dados: data,
          p_aquarios: selectedAquariums
        });
        if (result.error) {
          if (uploadedPath) await deleteMedia(uploadedPath);
          throw result.error;
        }
        if (uploadedPath && record.storage_path) await deleteMedia(record.storage_path);
        modalRoot.remove();
        toast("Item salvo.");
        if (!record.id) window.mobilePush?.created("itens");
        await reload();
      }
    });
  };

  const chooseGroup = () => {
    const container = modal("Escolha o grupo do item", `<p class="muted">Selecione o grupo que melhor descreve o item.</p>
      <div class="item-group-choices">${groups.map(group => `<button class="btn" type="button" data-item-group="${esc(group.id)}"><i class="fa-solid fa-fw ${esc(group.icone)}" aria-hidden="true"></i> <span>${esc(group.nome)}</span></button>`).join("")}
      <button class="btn" type="button" data-manage-groups><i class="fa-solid fa-pen" aria-hidden="true"></i> Editar grupos</button></div>`);
    container.querySelectorAll("[data-item-group]").forEach(button => {
      button.onclick = () => {
        const group = button.dataset.itemGroup;
        container.remove();
        void run(() => openForm(null, group)).catch(() => {});
      };
    });
    container.querySelector("[data-manage-groups]").onclick = () => {
      container.remove();
      openTaxonomyManager("grupo");
    };
  };

  const deleteItem = async item => {
    if (!await confirmAction(`Excluir a compra de ${item.subcategoria_item}?`)) return;
    await run(async () => {
      const { error } = await supabase.from("itens").delete().eq("id", item.id);
      if (error) throw error;
      if (item.storage_path) await deleteMedia(item.storage_path);
      toast("Item excluído.");
      await reload();
    });
  };

  const reload = async () => {
    const [itemResult, allocationResult] = await Promise.all([
      supabase.from("itens").select("*").order("created_at", { ascending: false }),
      supabase.from("itens_energia_aquarios").select("item_id,posicao,aquario_id").order("posicao")
    ]);
    if (itemResult.error) throw itemResult.error;
    if (allocationResult.error) throw allocationResult.error;
    items = itemResult.data || [];
    allocations = allocationResult.data || [];
    await draw();
  };

  const openDetails = async key => {
    const records = items.filter(item => itemGroupKey(item) === key);
    if (!records.length) throw new Error("Item não encontrado. Atualize a tela.");
    const first = records[0];
    const itemById = new Map(records.map(item => [item.id, item]));
    const purchaseRows = [...records].sort((a, b) => (b.data_compra || "").localeCompare(a.data_compra || ""));
    const dialog = modal(first.subcategoria_item, `<p class="muted">${esc(groupLabel(first.grupo_item))}</p>
      <p><strong>Total: ${esc(itemBalances(records))}</strong></p>
      <div class="row-actions"><button class="btn primary inventory-icon-button" type="button" data-add-purchase aria-label="Adicionar compra" title="Adicionar compra"><img src="./icons/add-purchase.svg" alt=""></button></div>
      <h3>Compras</h3><div class="tablewrap purchase-history"><table><thead><tr><th>Data</th><th>Marca / modelo</th><th>Quantidade</th><th>Valor unitário</th><th>Total</th><th>Validade</th><th>Ações</th></tr></thead><tbody>
      ${purchaseRows.map(row => `<tr><td data-label="Data">${dateBR(row.data_compra)}</td><td data-label="Marca / modelo">${esc([row.marca, row.modelo].filter(Boolean).join(" · ") || "—")}</td>
        <td data-label="Quantidade">${esc(row.quantidade_compra)} ${esc(row.unidade_medida || "un")}</td><td data-label="Valor unitário">${brl(row.custo_unitario)}</td><td data-label="Total">${brl(row.custo_aquisicao)}</td>
        <td data-label="Validade">${dateBR(row.data_validade)}</td>
        <td data-label="Ações"><div class="row-actions"><button class="btn inventory-icon-button" type="button" data-edit="${esc(row.id)}" aria-label="Editar compra" title="Editar compra"><span class="aquarium-icon aquarium-icon-edit" aria-hidden="true"></span></button>
        <button class="btn danger inventory-icon-button" type="button" data-delete="${esc(row.id)}" aria-label="Excluir compra" title="Excluir compra"><span class="aquarium-icon aquarium-icon-delete" aria-hidden="true"></span></button></div></td></tr>`).join("")}
      </tbody></table></div>`);
    dialog.querySelector("[data-add-purchase]").onclick = () => {
      dialog.remove();
      void run(() => openForm(null, first.grupo_item, first)).catch(() => {});
    };
    dialog.addEventListener("click", event => {
      const button = event.target.closest("[data-edit],[data-delete]");
      if (!button) return;
      const item = itemById.get(button.dataset.edit || button.dataset.delete);
      dialog.remove();
      if (button.dataset.edit) void run(() => openForm(item)).catch(() => {});
      if (button.dataset.delete) void run(() => deleteItem(item)).catch(() => {});
    });
  };

  root.querySelector("#item-add").onclick = chooseGroup;
  root.querySelector("#item-search").oninput = () => draw();
  root.querySelector("#item-group").onchange = () => draw();
  ["item-subcategory", "item-sort"].forEach(id => {
    root.querySelector(`#${id}`).onchange = () => draw();
  });
  root.querySelector("#item-view-toggle").onclick = event => {
    gridView = !gridView;
    event.currentTarget.textContent = gridView ? "Ver em lista" : "Ver em grade";
    draw();
  };
  aquariumFilter.onchange = () => {
    draw();
  };
  root.querySelector(".inventory-results").addEventListener("click", event => {
    const button = event.target.closest("[data-item-group-details]");
    if (!button) return;
    const group = visibleGroups[Number(button.dataset.itemGroupDetails)];
    if (group) void run(() => openDetails(group.key)).catch(() => {});
  });

  await draw();
}
