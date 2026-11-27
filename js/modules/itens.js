import { supabase, deleteMedia, signedMediaUrl, uploadMedia } from "../supabaseClient.js";
import { modal, run, setAquariumContext, state, toast } from "../app.js";
import { aquariumOptions, attachImagePreview, brl, createSuggestionList, dateBR, esc, formModal, localDate, normalizeSuggestion } from "./shared.js";
import { openPatrimonio } from "./patrimonio.js";

const categories = [
  { value: "equipamento", label: "Equipamento" },
  { value: "planta_natural", label: "Planta natural" },
  { value: "planta_artificial", label: "Planta artificial" },
  { value: "hardscape_decoracao", label: "Hardscape & decoração" },
  { value: "substrato_midia", label: "Substrato & mídias" },
  { value: "consumivel", label: "Consumível" }
];
const equipmentItems = {
  "Filtragem e tratamento": [
    "Filtro sump", "Filtro canister", "Filtro hang-on", "Skimmer", "Filtro UV",
    "Reator de cálcio", "Reator de fosfato", "Reator de biopellets", "Gerador de ozônio"
  ],
  "Circulação e oxigenação": [
    "Bomba de recalque", "Wave maker", "Compressor de ar", "Oxigenador"
  ],
  "Controle térmico": [
    "Termostato", "Aquecedor", "Chiller", "Cooler", "Ventoinha", "Controlador de temperatura"
  ],
  "Iluminação": [
    "Luminária LED", "Lâmpada tubular", "Timer", "Controlador de fotoperíodo"
  ],
  "Automação": [
    "Controlador", "Sensor de nível", "Repositor automático de água doce", "Bomba dosadora"
  ],
  "Sistemas de CO₂": [
    "Cilindro de CO₂", "Válvula reguladora", "Solenoide", "Difusor", "Acessório de injeção"
  ]
};
const hardscapeItems = {
  "Substratos inertes": [
    "Areia de quartzo", "Areia de duna", "Areia fina", "Areia para filtro de piscina",
    "Cascalho de rio", "Basalto", "Seixos rolados"
  ],
  "Substratos tamponadores": [
    "Aragonita", "Dolomita", "Cascalho de coral moído", "Samoa Pink"
  ],
  "Substratos férteis": [
    "Solos férteis industrializados", "Amazônia", "Aquasolo", "Húmus tratado", "Laterita"
  ],
  "Complementos de substrato": ["Cápsulas fertilizantes", "Root Tabs"],
  "Troncos e raízes": ["Aroeira", "Red Moor", "Driftwood", "Outras raízes"],
  "Rochas naturais": ["Dragon Stone", "Seiryu", "Sansibar", "Rocha viva", "Rocha base marinha"],
  "Elementos naturais complementares": ["Folhas de amendoeira", "Catappa", "Outras folhas secas"],
  "Decoração artificial": ["Enfeites de resina", "Plantas artificiais", "Fundos e pôsteres", "Tocas de cerâmica"]
};
const filterItems = {
  "Mecânicas": ["Perlon", "Lã acrílica", "Esponjas filtrantes", "Meias filtrantes (filter bags)"],
  "Biológicas": ["Cerâmicas porosas", "Vidro sinterizado", "Siporax", "Matrix", "K1", "Bioballs"],
  "Químicas": ["Carvão ativado", "Purigen", "Resinas removedoras de fosfato e silicato", "Zeólita"]
};
const testingItems = {
  "Testes básicos": ["pH", "Amônia", "Nitrito", "Nitrato", "Cloro"],
  "Testes para plantados": ["Ferro", "Fosfato", "Potássio", "GH", "KH", "Indicadores de CO₂ (Drop Checker)"],
  "Testes para marinhos": ["Salinidade", "Densidade", "Reserva alcalina", "Cálcio", "Magnésio", "Silicato"],
  "Instrumentos": ["Termômetros de vidro", "Termômetros digitais", "Densímetros", "Refratômetros", "Medidores de TDS", "Medidores de condutividade", "Medidores de pH"]
};
const chemicalItems = {
  "Tratamento de água": ["Anticloro", "Condicionadores", "Clarificantes", "Algicidas"],
  "Biologia": ["Aceleradores biológicos", "Bactérias nitrificantes", "Fontes de carbono"],
  "Sais e tamponadores": ["Sal sintético marinho", "Sais para ciclídeos", "Sais para kinguios", "Buffers", "Reguladores de pH/KH"],
  "Fertilizantes para plantados": ["Carbono líquido", "Fertilizantes NPK", "Ferro", "Micronutrientes"],
  "Suplementos marinhos": ["Cálcio", "Magnésio", "Reserva alcalina", "Iodo", "Estrôncio", "Aminoácidos"],
  "Farmácia e quarentena": ["Bactericidas", "Fungicidas", "Antiparasitários", "Azul de metileno", "Labcon Ictio", "Melafix", "Sal grosso sem iodo"]
};
const foodItems = {
  "Rações secas": ["Flocos", "Grânulos", "Pellets flutuantes", "Pellets de fundo", "Pastilhas para cascudos", "Pastilhas para coridoras", "Nori"],
  "Alimentação de corais": ["Reef Roids", "Rações em pó", "Fitoplâncton", "Zooplâncton"],
  "Alimentos vivos": ["Artêmia salina", "Enquitréias", "Náuplios"],
  "Alimentos congelados": ["Bloodworms", "Patês congelados", "Outros alimentos congelados"]
};
const maintenanceItems = {
  "Limpeza": ["Limpador magnético", "Raspador de lâmina", "Escovas para mangueiras", "Escovas para bombas"],
  "Troca parcial de água": ["Sifões", "Baldes", "Galões", "Mangueiras de nível", "Bombas de transferência"],
  "Manuseio e poda": ["Redes", "Puçás", "Pinças retas", "Pinças curvas", "Tesouras", "Espátulas para substrato"],
  "Fixação e montagem": ["Cola de cianoacrilato em gel", "Durepoxi aquático", "Materiais de fixação", "Silicone"]
};
const itemSuggestionsByGroup = {
  equipamentos: equipmentItems,
  hardscape_substratos: hardscapeItems,
  midias_filtrantes: filterItems,
  testes_medicao: testingItems,
  quimicos_suplementos: chemicalItems,
  alimentacao: foodItems,
  ferramentas_manutencao: maintenanceItems
};
const groups = [
  { value: "equipamentos", label: "Equipamentos", icon: "fa-plug", categories: Object.keys(equipmentItems) },
  { value: "hardscape_substratos", label: "Hardscape e substratos", icon: "fa-mountain", categories: Object.keys(hardscapeItems) },
  { value: "midias_filtrantes", label: "Filtrantes", icon: "fa-filter", categories: Object.keys(filterItems) },
  { value: "testes_medicao", label: "Testes e medição", icon: "fa-vial", categories: Object.keys(testingItems) },
  { value: "quimicos_suplementos", label: "Químicos e condicionadores", icon: "fa-flask", categories: Object.keys(chemicalItems) },
  { value: "alimentacao", label: "Alimentação", icon: "fa-fish", categories: Object.keys(foodItems) },
  { value: "ferramentas_manutencao", label: "Ferramentas e manutenção", icon: "fa-screwdriver-wrench", categories: Object.keys(maintenanceItems) }
];
const statuses = [
  { value: "em_uso", label: "Em uso" },
  { value: "estoque_reserva", label: "Estoque / reserva" },
  { value: "manutencao", label: "Em manutenção" },
  { value: "descartado", label: "Descartado" }
];
const controlTypes = [
  { value: "patrimonio", label: "Patrimônio / equipamento" },
  { value: "unidade", label: "Estoque por unidade" },
  { value: "volume", label: "Estoque por volume" },
  { value: "peso", label: "Estoque por peso" },
  { value: "validade", label: "Consumível com validade" },
  { value: "ferramenta", label: "Ferramenta / utensílio" },
  { value: "instrumento", label: "Instrumento de medição" }
];
const validityGroups = new Set(["testes_medicao", "quimicos_suplementos", "alimentacao"]);
const groupPart = value => (value || "").trim().replace(/\s+/g, " ").toLocaleLowerCase("pt-BR");
export const itemGroupKey = item => JSON.stringify([
  item.grupo_item, groupPart(item.categoria_item), groupPart(item.subcategoria_item)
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
    balances.set(unit, (balances.get(unit) || 0) + Number(item.quantidade_atual || 0));
  }
  return [...balances].map(([unit, quantity]) => `${quantity} ${unit}`).join(" · ");
}

export function configureItemSuggestions(groupInput, categoryInput, itemInput, items) {
  const categoryList = createSuggestionList(categoryInput);
  const itemList = createSuggestionList(itemInput);
  const itemLabel = itemInput.closest(".field").querySelector("label");

  const updateItems = () => {
    const groupItems = itemSuggestionsByGroup[groupInput.value];
    const category = normalizeSuggestion(categoryInput.value);
    itemLabel.textContent = "Item";
    itemInput.placeholder = groupItems
      ? category ? "Escolha ou digite um item" : "Selecione uma categoria primeiro"
      : "";
    itemInput.readOnly = Boolean(groupItems) && !category;
    itemList.setEnabled(Boolean(groupItems) && Boolean(category));
    if (!groupItems) {
      itemList.setOptions([]);
      return;
    }
    const catalogCategory = groupInput.value === "testes_medicao" && category === "testes marinhos"
      ? "testes para marinhos" : category;
    const matchingCategory = Object.keys(groupItems).find(name => normalizeSuggestion(name) === catalogCategory);
    const savedItems = items.filter(item => item.grupo_item === groupInput.value &&
      normalizeSuggestion(item.categoria_item) === category).map(item => item.subcategoria_item).filter(Boolean);
    const suggestions = [...new Set([...(groupItems[matchingCategory] || []), ...savedItems])];
    itemList.setOptions(suggestions);
  };
  const updateCategories = () => {
    const group = groups.find(option => option.value === groupInput.value);
    const suggestions = [...new Set([...(group?.categories || []), ...items
      .filter(item => item.grupo_item === groupInput.value)
      .map(item => item.categoria_item).filter(Boolean)])];
    categoryList.setOptions(suggestions);
    updateItems();
  };
  groupInput.addEventListener("change", updateCategories);
  categoryInput.addEventListener("input", updateItems);
  categoryInput.addEventListener("change", updateItems);
  updateCategories();
}

export async function renderItens() {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">EQUIPAMENTOS E INSUMOS</div><h1>Itens & Estoque</h1>
      <p class="muted">Organize equipamentos, materiais e consumíveis por grupo.</p></div>
      <button class="btn primary" id="item-add"><i class="fa-solid fa-plus"></i> Novo item</button>
    </div>
    <section class="kpi-grid" id="item-kpis"></section>
    <div class="toolbar"><input class="search" id="item-search" type="search" placeholder="Buscar item, marca ou modelo...">
      <select class="search" id="item-aquarium"><option value="">Todos os aquários</option></select>
      <select class="search" id="item-group" aria-label="Filtrar por grupo"><option value="">Todos os grupos</option>
        ${groups.map(group => `<option value="${group.value}">${group.label}</option>`).join("")}
        <option value="__unclassified">Sem grupo</option></select>
      <select class="search" id="item-category" aria-label="Filtrar por categoria"><option value="">Todas as categorias</option></select>
      <select class="search" id="item-subcategory" aria-label="Filtrar por item"><option value="">Todos os itens</option></select>
      <select class="search" id="item-control" aria-label="Filtrar por controle"><option value="">Todos os controles</option><option value="fixo">Reutilizável</option><option value="consumivel">Consumível</option>
        ${controlTypes.map(type => `<option value="controle-${type.value}">${type.label}</option>`).join("")}</select>
      <select class="search" id="item-status" aria-label="Filtrar por status"><option value="">Todos os status</option>${statuses.map(status => `<option value="${status.value}">${status.label}</option>`).join("")}</select>
      <select class="search" id="item-sort" aria-label="Ordenar itens"><option value="recent">Mais recentes</option><option value="name">Item</option><option value="cost">Custo</option></select>
      <button class="btn" type="button" id="item-view-toggle">Ver em grade</button></div>
    <div class="inventory-results"><section class="card tablewrap" id="item-list"><table><thead><tr><th>Item</th><th>Categoria</th><th>Aquário</th><th>Qtd.</th><th>Custo</th><th>Compras</th><th>Ações</th></tr></thead>
      <tbody id="item-rows"><tr><td colspan="7" class="empty">Carregando...</td></tr></tbody></table></section>
      <section id="item-grid" class="inventory-grid" hidden></section></div>`;
  const [aquariums, itemsResult] = await Promise.all([
    aquariumOptions(),
    supabase.from("itens").select("*").order("created_at", { ascending: false })
  ]);
  if (itemsResult.error) throw itemsResult.error;
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  const aquariumFilter = root.querySelector("#item-aquarium");
  aquariumFilter.innerHTML = `<option value="">Todos os aquários</option>${aquariums.map(aquarium =>
    `<option value="${esc(aquarium.id)}">${esc(aquarium.nome)}</option>`).join("")}`;
  aquariumFilter.value = aquariums.some(aquarium => aquarium.id === state.aquarioId) ? state.aquarioId : "";
  let items = itemsResult.data || [];
  let gridView = false;
  let visibleGroups = [];
  const categoryLabel = item => item.categoria_item || categories.find(option => option.value === item.categoria)?.label || item.categoria;

  const draw = async () => {
    const query = root.querySelector("#item-search").value.trim().toLocaleLowerCase("pt-BR");
    const categoryFilter = root.querySelector("#item-category");
    const selectedCategory = categoryFilter.value;
    const group = root.querySelector("#item-group").value;
    const aquariumId = aquariumFilter.value;
    const categoryNames = [...new Set(items.filter(item => !group || (group === "__unclassified" ? !item.grupo_item : item.grupo_item === group))
      .map(categoryLabel).filter(Boolean))].sort((a, b) => a.localeCompare(b, "pt-BR"));
    categoryFilter.innerHTML = `<option value="">Todas as categorias</option>${categoryNames.map(name => `<option value="${esc(name)}">${esc(name)}</option>`).join("")}`;
    categoryFilter.value = categoryNames.includes(selectedCategory) ? selectedCategory : "";
    const category = categoryFilter.value;
    const subcategoryFilter = root.querySelector("#item-subcategory");
    const selectedSubcategory = subcategoryFilter.value;
    subcategoryFilter.setAttribute("aria-label", "Filtrar por item");
    const subcategories = [...new Set(items.filter(item =>
      (!group || (group === "__unclassified" ? !item.grupo_item : item.grupo_item === group)) &&
      (!category || categoryLabel(item) === category)).map(item => item.subcategoria_item).filter(Boolean))]
      .sort((a, b) => a.localeCompare(b, "pt-BR"));
    subcategoryFilter.innerHTML = `<option value="">Todos os itens</option>${subcategories.map(name => `<option value="${esc(name)}">${esc(name)}</option>`).join("")}`;
    subcategoryFilter.value = subcategories.includes(selectedSubcategory) ? selectedSubcategory : "";
    const subcategory = subcategoryFilter.value;
    const control = root.querySelector("#item-control").value;
    const status = root.querySelector("#item-status").value;
    const visible = items.filter(item => (!aquariumId || item.aquario_id === aquariumId) &&
      (!group || (group === "__unclassified" ? !item.grupo_item : item.grupo_item === group)) &&
      (!category || categoryLabel(item) === category) && (!subcategory || item.subcategoria_item === subcategory) &&
      (!control || (control.startsWith("controle-")
        ? (item.controles_item || []).includes(control.slice("controle-".length))
        : item.natureza_estoque === control)) && (!status || item.status === status) && (!query ||
      `${item.categoria} ${item.categoria_item || ""} ${item.subcategoria_item || ""} ${item.marca || ""} ${item.modelo || ""} ${item.local_compra_vendedor || ""} ${item.observacoes || ""}`.toLocaleLowerCase("pt-BR").includes(query)));
    const sort = root.querySelector("#item-sort").value;
    if (sort === "name") visible.sort((a, b) => a.subcategoria_item.localeCompare(b.subcategoria_item, "pt-BR"));
    if (sort === "cost") visible.sort((a, b) => Number(a.custo_aquisicao) - Number(b.custo_aquisicao));
    visibleGroups = groupItems(visible);
    const contextItems = items.filter(item => !aquariumId || item.aquario_id === aquariumId);
    root.querySelector("#item-kpis").innerHTML = [
      ["Itens cadastrados", groupItems(contextItems).length],
      ["Equipamentos", groupItems(contextItems.filter(item => item.grupo_item === "equipamentos")).length],
      ["Estoque baixo", contextItems.filter(item => item.natureza_estoque === "consumivel" && item.status !== "descartado" && Number(item.quantidade_atual) <= Number(item.quantidade_minima_alerta)).length]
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
        <td>${esc(groups.find(option => option.value === item.grupo_item)?.label || item.grupo_item || "Sem grupo")}<small class="item-category-detail">${esc(categoryLabel(item))}</small></td>
        <td>${esc([...new Set(group.records.map(row => aquariumById.get(row.aquario_id)?.nome).filter(Boolean))].join(" · ") || "—")}</td>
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
        <p class="muted">${esc(groups.find(option => option.value === item.grupo_item)?.label || "Sem grupo")} · ${esc(categoryLabel(item))}</p>
        <p>${esc(itemBalances(group.records))} · ${group.records.length} compra(s)</p>
        <button class="btn" data-item-group-details="${index}">Ver detalhes</button></article>`;
    }).join("");
    await Promise.all(visible.filter(item => item.storage_path).map(async item => {
      const url = await signedMediaUrl(item.storage_path);
      root.querySelectorAll(`[data-item-photo="${CSS.escape(item.id)}"]`).forEach(image => { image.src = url; });
    }));
  };

  const fields = [
    { name: "grupo_item", label: "Grupo", type: "select", required: true, placeholder: "Selecione um grupo", options: groups },
    { name: "categoria_item", label: "Categoria", required: true, placeholder: "Escolha ou digite uma categoria" },
    { name: "subcategoria_item", label: "Item", required: true },
    { name: "marca", label: "Marca" },
    { name: "modelo", label: "Modelo" },
    { name: "custo_unitario", label: "Valor unitário (R$)", type: "number", min: 0, step: "0.01" },
    { name: "custo_aquisicao", label: "Valor total (R$)", type: "number", min: 0, step: "0.01" },
    { name: "data_compra", label: "Data da compra", type: "date", required: true, value: localDate() },
    { name: "quantidade_atual", label: "Quantidade da compra", type: "number", min: 0.001, step: "0.001", value: 1, required: true },
    { name: "data_validade", label: "Data de validade (opcional)", type: "date" },
    { name: "natureza_estoque", label: "Controle atual", type: "select", required: true, placeholder: "Selecione o controle", options: [
      { value: "fixo", label: "Item reutilizável / equipamento" }, { value: "consumivel", label: "Consumível / estoque" }
    ] },
    ...controlTypes.map(type => ({ name: `controle_${type.value}`, label: type.label, type: "checkbox" })),
    { name: "aquario_id", label: "Aquário (opcional)", type: "search-select", placeholder: "Pesquise um aquário", options:
      aquariums.map(aquarium => ({ value: aquarium.id, label: aquarium.nome })) },
    { name: "tem_dimensao", label: "Item possui dimensões físicas", type: "checkbox", value: false },
    { name: "comprimento_cm", label: "Comprimento (cm)", type: "number", min: 0.01, step: "0.01" },
    { name: "largura_cm", label: "Largura (cm)", type: "number", min: 0.01, step: "0.01" },
    { name: "altura_cm", label: "Altura (cm)", type: "number", min: 0.01, step: "0.01" },
    { name: "especificacao_tecnica", label: "Especificação técnica", type: "textarea", rows: 2, fullWidth: true },
    { name: "potencia_watts", label: "Potência (W)", type: "number", min: 0, step: "0.01", value: 0 },
    { name: "horas_uso_dia", label: "Uso diário", type: "select", value: 0, options: [0, 1, 2, 3, 6, 8, 12, 24].map(value => ({ value, label: `${value} h` })) },
    { name: "unidade_medida", label: "Unidade", value: "un" },
    { name: "quantidade_minima_alerta", label: "Estoque mínimo para alerta", type: "number", min: 0, step: "0.01", value: 0 },
    { name: "local_compra_vendedor", label: "Vendedor / local de compra" },
    { name: "status", label: "Status", type: "select", value: "em_uso", options: statuses },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];

  const openForm = async (existing, selectedGroup = "", groupDefaults = null) => {
    await formModal({
      title: existing ? "Editar item" : "Novo item",
      fields,
      record: {
        ...(existing || { grupo_item: selectedGroup, ...groupDefaults }),
        ...(existing ? { quantidade_atual: existing.quantidade_compra } : {}),
        ...Object.fromEntries(controlTypes.map(type => [
          `controle_${type.value}`, (existing?.controles_item || []).includes(type.value)
        ]))
      },
      onOpen: modalRoot => {
        const quantity = modalRoot.querySelector('[name="quantidade_atual"]');
        if (existing) {
          quantity.readOnly = true;
          quantity.closest(".field").insertAdjacentHTML("beforeend", `<small class="muted">Quantidade original; saldo atual: ${esc(existing.quantidade_atual)} ${esc(existing.unidade_medida)}.</small>`);
        }
        const groupInput = modalRoot.querySelector('[name="grupo_item"]');
        const categoryInput = modalRoot.querySelector('[name="categoria_item"]');
        const validity = modalRoot.querySelector('[name="data_validade"]');
        const nature = modalRoot.querySelector('[name="natureza_estoque"]');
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
        configureItemSuggestions(groupInput, categoryInput, modalRoot.querySelector('[name="subcategoria_item"]'), items);
        const dimensionNames = ["comprimento_cm", "largura_cm", "altura_cm"];
        const dimensionFields = dimensionNames.map(name => modalRoot.querySelector(`[name="${name}"]`).closest(".field"));
        const dimensionGroup = document.createElement("div");
        dimensionGroup.className = "dimension-grid field-wide";
        modalRoot.querySelector(".formgrid").insertBefore(dimensionGroup, dimensionFields[0]);
        dimensionFields.forEach(field => dimensionGroup.append(field));

        const fileField = document.createElement("div");
        fileField.className = "field field-wide";
        fileField.innerHTML = `<label for="item-photo-file">Foto (opcional)</label>
          <input id="item-photo-file" type="file" accept="image/jpeg,image/png,image/webp">
          <small class="muted">${existing?.storage_path ? "Selecione outra foto para substituir a atual." : "JPG, PNG ou WEBP; até 5 MB."}</small>`;
        modalRoot.querySelector(".formgrid").append(fileField);
        attachImagePreview(fileField.querySelector('input[type="file"]'));

        const toggle = () => {
          const hasValidity = validityGroups.has(groupInput.value) && Boolean(validity.value);
          validity.closest(".field").hidden = !validityGroups.has(groupInput.value);
          if (hasValidity) {
            nature.value = "consumivel";
            modalRoot.querySelector('[name="controle_validade"]').checked = true;
          }
          nature.disabled = hasValidity;
          const consumable = nature.value === "consumivel";
          ["quantidade_minima_alerta"].forEach(name => {
            modalRoot.querySelector(`[name="${name}"]`).closest(".field").hidden = !consumable;
          });
          const hasDimensions = modalRoot.querySelector('[name="tem_dimensao"]').checked;
          dimensionGroup.hidden = !hasDimensions;
          dimensionNames.forEach(name => {
            modalRoot.querySelector(`[name="${name}"]`).required = hasDimensions;
          });
        };
        nature.onchange = toggle;
        groupInput.addEventListener("change", toggle);
        validity.addEventListener("change", toggle);
        modalRoot.querySelector('[name="tem_dimensao"]').onchange = toggle;
        toggle();

        const form = modalRoot.querySelector("form");
        const grid = form.querySelector(".formgrid");
        const steps = [
          { title: "Identificação e compra", names: ["grupo_item", "categoria_item", "subcategoria_item", "marca", "modelo", "custo_unitario", "custo_aquisicao", "data_compra", "quantidade_atual", "data_validade", "observacoes"] },
          { title: "Características técnicas", names: ["tem_dimensao", "dimensoes", "especificacao_tecnica", "potencia_watts", "horas_uso_dia"] },
          { title: "Controle e gestão", names: [
            "natureza_estoque", ...controlTypes.map(type => `controle_${type.value}`),
            "aquario_id", "unidade_medida", "quantidade_minima_alerta", "status"
          ] },
          { title: "Aquisição", names: ["local_compra_vendedor"] }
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
            const field = name === "dimensoes"
              ? dimensionGroup
              : grid.querySelector(`[name="${name}"]`).closest(".field");
            stepGrid.append(field);
          });
          if (index === 2) {
            const notice = document.createElement("p");
            notice.className = "muted field-wide";
            notice.textContent = "Use a tela de estoque para registrar entradas, lotes, locais, consumo e ajustes. O saldo total é calculado automaticamente.";
            stepGrid.prepend(notice);
          }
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
        const showStep = index => {
          currentStep = index;
          panels.forEach((panel, i) => { panel.hidden = i !== index; });
          back.hidden = index === 0;
          next.hidden = index === panels.length - 1;
          save.hidden = index !== panels.length - 1;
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
          if (validateStep(currentStep)) showStep(currentStep + 1);
        };
        form.noValidate = true;
        back.onclick = () => showStep(currentStep - 1);
        next.onclick = advance;
        form.addEventListener("submit", event => {
          if (currentStep !== panels.length - 1) {
            event.preventDefault();
            event.stopImmediatePropagation();
            advance();
            return;
          }
          for (let index = 0; index < panels.length; index++) {
            showStep(index);
            if (!validateStep(index)) {
              event.preventDefault();
              event.stopImmediatePropagation();
              return;
            }
          }
          showStep(panels.length - 1);
        }, true);
        showStep(0);
      },
      onSave: async (values, record, modalRoot) => {
        const hasDimensions = values.tem_dimensao === true;
        const selectedControls = controlTypes.filter(type => values[`controle_${type.value}`]).map(type => type.value);
        controlTypes.forEach(type => { delete values[`controle_${type.value}`]; });
        ["grupo_item", "categoria_item", "subcategoria_item", "marca", "modelo"].forEach(name => {
          values[name] = values[name]?.trim() || null;
        });
        if (!validityGroups.has(values.grupo_item)) values.data_validade = null;
        if (values.data_validade) values.natureza_estoque = "consumivel";
        const purchaseQuantity = Number(record.id ? record.quantidade_compra : values.quantidade_atual);
        const total = values.custo_aquisicao === null ? null : Number(values.custo_aquisicao);
        const unit = values.custo_unitario === null ? null : Number(values.custo_unitario);
        values.custo_unitario = unit ?? (purchaseQuantity ? Number(((total ?? 0) / purchaseQuantity).toFixed(2)) : 0);
        values.custo_aquisicao = total ?? Number((purchaseQuantity * values.custo_unitario).toFixed(2));
        if (!record.id) values.quantidade_compra = purchaseQuantity;
        const legacyCategory = record.categoria || (
          values.grupo_item === "equipamentos" ? "equipamento" :
          values.grupo_item === "hardscape_substratos" ? "hardscape_decoracao" :
          values.grupo_item === "midias_filtrantes" ? "substrato_midia" :
          values.natureza_estoque === "consumivel" ? "consumivel" : "equipamento"
        );
        const data = {
          ...values,
          controles_item: selectedControls,
          categoria: legacyCategory,
          comprimento_cm: hasDimensions ? values.comprimento_cm : null,
          largura_cm: hasDimensions ? values.largura_cm : null,
          altura_cm: hasDimensions ? values.altura_cm : null,
          foto_url: record.foto_url || null,
          storage_path: record.storage_path || null
        };
        const file = modalRoot.querySelector("#item-photo-file").files[0];
        let uploadedPath;
        if (file) {
          const uploaded = await uploadMedia(file, "itens");
          uploadedPath = uploaded.path;
          data.foto_url = "";
          data.storage_path = uploaded.path;
        }
        const unitChanged = record.id && data.unidade_medida !== record.unidade_medida;
        if (record.id) delete data.quantidade_atual;
        if (record.id && !unitChanged) delete data.unidade_medida;
        const result = record.id
          ? unitChanged
            ? await supabase.from("itens").update(data).eq("id", record.id)
              .eq("unidade_medida", record.unidade_medida).select("id").maybeSingle()
            : await supabase.from("itens").update(data).eq("id", record.id)
          : await supabase.from("itens").insert(data);
        if (result.error) {
          if (uploadedPath) await deleteMedia(uploadedPath);
          throw result.error;
        }
        if (unitChanged && !result.data) {
          if (uploadedPath) await deleteMedia(uploadedPath);
          throw new Error("O saldo ou a unidade foi alterado, ou o item não está mais disponível. Atualize a tela e tente novamente.");
        }
        if (uploadedPath && record.storage_path) await deleteMedia(record.storage_path);
        modalRoot.remove();
        toast("Item salvo.");
        await reload();
      }
    });
  };

  const chooseGroup = () => {
    const container = modal("Escolha o grupo do item", `<p class="muted">Selecione o grupo que melhor descreve o item.</p>
      <div class="item-group-choices">${groups.map(group => `<button class="btn" type="button" data-item-group="${group.value}"><i class="fa-solid fa-fw ${group.icon}" aria-hidden="true"></i> <span>${group.label}</span></button>`).join("")}</div>`);
    container.querySelectorAll("[data-item-group]").forEach(button => {
      button.onclick = () => {
        const group = button.dataset.itemGroup;
        container.remove();
        void run(() => openForm(null, group)).catch(() => {});
      };
    });
  };

  const movementLabels = {
    entrada: "Entrada / compra",
    consumo: "Consumo",
    transferencia: "Transferência",
    ajuste_positivo: "Ajuste positivo",
    ajuste_negativo: "Ajuste negativo",
    perda: "Perda",
    descarte: "Descarte",
    devolucao: "Devolução"
  };

  const askExpired = () => new Promise(resolve => {
    const warning = modal("Lote vencido", `<p>O lote necessário está vencido. Você pode descartar a quantidade escolhida do estoque vencido ou prosseguir com o consumo.</p>
      <div class="form-actions"><button class="btn danger" type="button" data-expired="discard">Descartar quantidade</button>
      <button class="btn primary" type="button" data-expired="consume">Prosseguir com consumo</button></div>`);
    const finish = choice => {
      warning.remove();
      resolve(choice);
    };
    warning.querySelector('[data-expired="discard"]').onclick = () => finish("discard");
    warning.querySelector('[data-expired="consume"]').onclick = () => finish("consume");
    warning.querySelector("[data-close]").onclick = () => finish(null);
    warning.addEventListener("click", event => {
      if (event.target === warning) finish(null);
    });
  });

  const openMovement = async (item, locals, lots, stockModal, type, defaultOrigin, defaultDestination) => {
    const outgoing = ["consumo", "perda", "descarte", "ajuste_negativo", "transferencia"].includes(type);
    const incoming = ["ajuste_positivo", "devolucao", "transferencia"].includes(type);
    const fields = [
      { name: "quantidade", label: `Quantidade (${item.unidade_medida || "un"})`, type: "number", min: 0.001, step: "0.001", required: true }
    ];
    if (outgoing) fields.push({ name: "origem", label: "Local de origem", type: "select", required: true, options: locals.map(local => ({ value: local.id, label: local.nome })) });
    if (incoming) fields.push({ name: "destino", label: "Local de destino", type: "select", required: true, options: locals.map(local => ({ value: local.id, label: local.nome })) });
    if (["consumo", "perda", "descarte", "ajuste_negativo", "transferencia"].includes(type)) {
      fields.push({ name: "lote_id", label: "Lote (opcional; vazio usa FEFO)", type: "select", options: [
        { value: "", label: "Automático / saldo sem lote" },
        ...lots.map(lot => ({ value: lot.id, label: `${lot.codigo || "Lote"} · validade ${dateBR(lot.validade)} · saldo ${lot.quantidade}` }))
      ] });
    }
    if (type === "entrada") fields.push(
      { name: "local", label: "Local de destino", type: "select", required: true,
        options: locals.map(local => ({ value: local.id, label: local.nome })) },
      { name: "valor", label: "Valor pago (R$)", type: "number", min: 0, step: "0.01", required: true },
      { name: "data", label: "Data da compra", type: "date", required: true, value: localDate() },
      { name: "fornecedor", label: "Fornecedor / local de compra" },
      { name: "controlar_lote", label: "Registrar lote e validade", type: "checkbox", value: (item.controles_item || []).includes("validade") },
      { name: "codigo_lote", label: "Código do lote" },
      { name: "data_fabricacao", label: "Data de fabricação", type: "date" },
      { name: "data_abertura", label: "Data de abertura", type: "date" },
      { name: "validade", label: "Validade", type: "date" }
    );
    fields.push({ name: "observacoes", label: "Observações", type: "textarea", rows: 2, fullWidth: true });

    await formModal({
      title: `${movementLabels[type]} — ${item.subcategoria_item}`,
      fields,
      record: type === "entrada" ? { local: locals[0]?.id || "" } : { origem: defaultOrigin, destino: defaultDestination },
      onOpen: root => {
        if (type !== "entrada") return;
        const toggleLot = () => {
          ["codigo_lote", "data_fabricacao", "data_abertura", "validade"].forEach(name => {
            root.querySelector(`[name="${name}"]`).closest(".field").hidden = !root.querySelector('[name="controlar_lote"]').checked;
          });
        };
        root.querySelector('[name="controlar_lote"]').addEventListener("change", toggleLot);
        toggleLot();
      },
      onSave: async (values, _record, formRoot) => {
        const quantity = Number(values.quantidade);
        if (type === "entrada") {
          const { error } = await supabase.rpc("registrar_entrada_estoque", {
            p_item_id: item.id, p_quantidade: quantity, p_valor_pago: Number(values.valor),
            p_data_compra: values.data, p_fornecedor: values.fornecedor, p_observacoes: values.observacoes,
            p_local_id: values.local || null, p_controlar_lote: values.controlar_lote,
            p_codigo_lote: values.controlar_lote ? values.codigo_lote : null,
            p_data_fabricacao: values.controlar_lote ? values.data_fabricacao : null,
            p_data_abertura: values.controlar_lote ? values.data_abertura : null,
            p_validade: values.controlar_lote ? values.validade : null
          });
          if (error) throw error;
        } else {
          const params = {
            p_item_id: item.id, p_tipo: type, p_quantidade: quantity,
            p_local_origem_id: outgoing ? values.origem : null,
            p_local_destino_id: incoming ? values.destino : null,
            p_lote_id: values.lote_id || null, p_custo: null, p_data: null,
            p_fornecedor: null, p_observacoes: values.observacoes, p_permitir_vencido: false
          };
          let { error } = await supabase.rpc("mover_estoque_item", params);
          if (error?.message?.includes("ITEM_VENCIDO") && type === "consumo") {
            const choice = await askExpired();
            if (!choice) return;
            if (choice === "discard") params.p_tipo = "descarte_vencido";
            else params.p_permitir_vencido = true;
            ({ error } = await supabase.rpc("mover_estoque_item", params));
          }
          if (error) throw error;
        }
        formRoot.remove();
        stockModal.remove();
        toast(`${movementLabels[type]} registrada.`);
        await reload();
      }
    });
  };

  const openStock = async item => {
    const [localsResult, balancesResult, lotsResult] = await Promise.all([
      supabase.from("itens_estoque_locais").select("*").order("nome", { ascending: true }),
      supabase.from("itens_estoque_saldos").select("*").eq("item_id", item.id),
      supabase.from("itens_estoque_lotes").select("*").eq("item_id", item.id).order("validade", { ascending: true })
    ]);
    for (const result of [localsResult, balancesResult, lotsResult]) {
      if (result.error) throw result.error;
    }
    const locals = localsResult.data || [];
    const lots = lotsResult.data || [];
    const localById = new Map(locals.map(local => [local.id, local]));
    const lotById = new Map(lots.map(lot => [lot.id, lot]));
    const rows = balancesResult.data || [];
    const defaultOrigin = locals.find(local => rows.some(row => row.local_id === local.id && Number(row.quantidade) > 0))?.id || locals[0]?.id || "";
    const defaultDestination = locals.find(local => local.id !== defaultOrigin)?.id || defaultOrigin;
    const lotsWithBalances = lots.map(lot => ({
      ...lot,
      quantidade: rows.filter(row => row.lote_id === lot.id).reduce((sum, row) => sum + Number(row.quantidade || 0), 0)
    }));
    const stockModal = modal(`Estoque — ${item.subcategoria_item}`, `<p class="muted">Saldo total: <strong>${esc(item.quantidade_atual)} ${esc(item.unidade_medida || "un")}</strong>. Consumos usam FEFO (lote com validade mais próxima primeiro).</p>
      <div class="row-actions stock-actions">
        <button class="btn primary" data-movement="entrada">+ Entrada</button>
        <button class="btn" data-movement="consumo">− Consumo</button>
        <button class="btn" data-movement="transferencia">Transferir</button>
        <button class="btn" data-movement="ajuste_positivo">Ajuste +</button>
        <button class="btn" data-movement="ajuste_negativo">Ajuste −</button>
        <button class="btn" data-movement="perda">Registrar perda</button>
        <button class="btn danger" data-movement="descarte">Descartar</button>
        <button class="btn" data-movement="devolucao">Devolução</button>
        <button class="btn" id="stock-add-location">+ Novo local</button>
      </div>
      <div class="tablewrap"><table><thead><tr><th>Local</th><th>Lote / unidade</th><th>Validade</th><th>Saldo</th><th>Status</th></tr></thead><tbody>
      ${rows.map(row => {
        const lot = lotById.get(row.lote_id);
        const validity = lot ? lot.validade : item.data_validade;
        const expired = validity && validity < localDate();
        return `<tr><td>${esc(localById.get(row.local_id)?.nome || "Local removido")}</td>
          <td>${row.unidade_id ? "Unidade patrimonial" : lot ? esc(lot.codigo || "Lote") : "Sem lote"}</td>
          <td>${dateBR(validity)}</td><td>${esc(row.quantidade)} ${esc(item.unidade_medida || "un")}</td>
          <td>${expired ? `<span class="badge badge-danger">Vencido</span>` : row.quantidade > 0 ? `<span class="badge badge-success">Disponível</span>` : "—"}</td></tr>`;
      }).join("")}
      ${rows.length ? "" : `<tr><td colspan="5" class="empty">Nenhum saldo neste item.</td></tr>`}
      </tbody></table></div>
      <p class="muted">Locais cadastrados: ${locals.map(local => esc(local.nome)).join(" · ") || "nenhum"}.</p>`);

    stockModal.querySelectorAll("[data-movement]").forEach(button => {
      button.onclick = () => {
        const type = button.dataset.movement;
        if (type === "entrada") {
          stockModal.remove();
          void run(() => openForm(null, item.grupo_item, { categoria_item: item.categoria_item, subcategoria_item: item.subcategoria_item })).catch(() => {});
          return;
        }
        void run(() => openMovement(item, locals, lotsWithBalances, stockModal, type, defaultOrigin, defaultDestination)).catch(() => {});
      };
    });
    stockModal.querySelector("#stock-add-location").onclick = () => {
      void run(async () => {
        await formModal({
          title: "Novo local de estoque",
          fields: [
            { name: "nome", label: "Nome do local", required: true },
            { name: "aquario_id", label: "Aquário vinculado (opcional)", type: "select",
              options: [{ value: "", label: "Sem vínculo" }, ...aquariums.map(aquarium => ({ value: aquarium.id, label: aquarium.nome }))] }
          ],
          onSave: async (values, _record, formRoot) => {
            const { error } = await supabase.rpc("criar_local_estoque", {
              p_nome: values.nome, p_aquario_id: values.aquario_id || null
            });
            if (error) throw error;
            formRoot.remove();
            stockModal.remove();
            await openStock(item);
          }
        });
      }).catch(() => {});
    };
  };

  const openHistory = async item => {
    const [movements, purchases] = await Promise.all([
      supabase.from("itens_estoque_movimentos").select("*").eq("item_id", item.id).order("registrado_em", { ascending: false }),
      supabase.from("itens_historico_compras").select("*").eq("item_id", item.id).order("data_compra", { ascending: false })
    ]);
    if (movements.error) throw movements.error;
    if (purchases.error) throw purchases.error;
    const labels = {
      saldo_inicial: "Saldo inicial", entrada: "Entrada", consumo: "Consumo",
      ajuste_positivo: "Ajuste positivo", ajuste_negativo: "Ajuste negativo",
      perda: "Perda", descarte: "Descarte", transferencia: "Transferência",
      devolucao: "Devolução", patrimonio_entrada: "Unidade patrimonial adicionada",
      patrimonio_saida: "Unidade patrimonial removida"
    };
    const timestamp = value => new Intl.DateTimeFormat("pt-BR", { dateStyle: "short", timeStyle: "short" }).format(new Date(value));
    const [localResult, lotResult] = await Promise.all([
      supabase.from("itens_estoque_locais").select("id,nome"),
      supabase.from("itens_estoque_lotes").select("id,codigo,validade").eq("item_id", item.id)
    ]);
    if (localResult.error) throw localResult.error;
    if (lotResult.error) throw lotResult.error;
    const localById = new Map((localResult.data || []).map(row => [row.id, row.nome]));
    const lotById = new Map((lotResult.data || []).map(row => [row.id, row]));
    modal(`Histórico — ${item.subcategoria_item}`, `<h3>Movimentações de saldo</h3>
      <p class="muted">O histórico começa na instalação deste recurso; movimentações anteriores não podem ser reconstruídas.</p>
      <div class="tablewrap"><table><thead><tr><th>Data e hora</th><th>Tipo</th><th>Quantidade</th><th>Saldo anterior</th><th>Saldo posterior</th><th>Detalhes</th></tr></thead><tbody>
      ${(movements.data || []).map(row => `<tr><td>${esc(timestamp(row.registrado_em))}</td><td>${esc(labels[row.tipo] || row.tipo)}</td>
        <td>${esc(row.quantidade)} ${esc(row.unidade)}</td><td>${esc(row.saldo_anterior)}</td><td>${esc(row.saldo_posterior)}</td>
        <td>${esc([
          row.local_origem_id ? `De: ${localById.get(row.local_origem_id) || "local"}` : "",
          row.local_destino_id ? `Para: ${localById.get(row.local_destino_id) || "local"}` : "",
          lotById.get(row.lote_id)?.codigo ? `Lote: ${lotById.get(row.lote_id).codigo}` : "",
          row.custo != null ? brl(row.custo) : "", row.fornecedor || "", row.observacoes || ""
        ].filter(Boolean).join(" · ") || "—")}</td></tr>`).join("")}
      ${movements.data?.length ? "" : `<tr><td colspan="6" class="empty">Ainda não há movimentações registradas.</td></tr>`}
      </tbody></table></div>
      <h3>Compras registradas</h3><div class="tablewrap"><table><thead><tr><th>Data</th><th>Quantidade</th><th>Valor pago</th><th>Vendedor</th><th>Observações</th></tr></thead><tbody>
      ${(purchases.data || []).map(row => `<tr><td>${dateBR(row.data_compra)}</td><td>${esc(row.quantidade_comprada)}</td><td>${brl(row.valor_pago)}</td><td>${esc(row.local_compra_vendedor || "—")}</td><td>${esc(row.observacoes || "—")}</td></tr>`).join("")}
      ${purchases.data?.length ? "" : `<tr><td colspan="5" class="empty">Ainda não há compras registradas.</td></tr>`}
      </tbody></table></div>`);
  };

  const deleteItem = async item => {
    if (!confirm(`Excluir a compra de ${item.subcategoria_item} e seu histórico? Movimentações e unidades patrimoniais permanecerão apenas no backup.`)) return;
    await run(async () => {
      const { error } = await supabase.from("itens").delete().eq("id", item.id);
      if (error) throw error;
      if (item.storage_path) await deleteMedia(item.storage_path);
      toast("Item excluído.");
      await reload();
    });
  };

  const reload = async () => {
    const { data, error } = await supabase.from("itens").select("*").order("created_at", { ascending: false });
    if (error) throw error;
    items = data || [];
    await draw();
  };

  const openDetails = async key => {
    const records = items.filter(item => itemGroupKey(item) === key);
    if (!records.length) throw new Error("Item não encontrado. Atualize a tela.");
    const first = records[0];
    const ids = records.map(item => item.id);
    const [movements, purchases] = await Promise.all([
      supabase.from("itens_estoque_movimentos").select("*").in("item_id", ids).order("registrado_em", { ascending: false }),
      supabase.from("itens_historico_compras").select("*").in("item_id", ids).order("data_compra", { ascending: false })
    ]);
    if (movements.error) throw movements.error;
    if (purchases.error) throw purchases.error;
    const itemById = new Map(records.map(item => [item.id, item]));
    const purchaseRows = [
      ...records.map(item => ({ date: item.data_compra, quantity: item.quantidade_compra, total: item.custo_aquisicao, unitCost: item.custo_unitario, item, initial: true })),
      ...(purchases.data || []).map(purchase => ({
        date: purchase.data_compra, quantity: purchase.quantidade_comprada, total: purchase.valor_pago,
        unitCost: Number(purchase.quantidade_comprada) ? Number(purchase.valor_pago) / Number(purchase.quantidade_comprada) : 0,
        item: itemById.get(purchase.item_id), initial: false
      }))
    ].sort((a, b) => (b.date || "").localeCompare(a.date || ""));
    const dialog = modal(first.subcategoria_item, `<p class="muted">${esc(groups.find(group => group.value === first.grupo_item)?.label || first.grupo_item)} · ${esc(first.categoria_item)}</p>
      <p><strong>Total: ${esc(itemBalances(records))}</strong></p>
      <div class="row-actions"><button class="btn primary" data-add-purchase>+ Adicionar compra</button></div>
      <h3>Compras</h3><div class="tablewrap"><table><thead><tr><th>Data</th><th>Marca / modelo</th><th>Quantidade</th><th>Valor unitário</th><th>Total</th><th>Validade</th><th>Saldo</th><th>Ações</th></tr></thead><tbody>
      ${purchaseRows.map(row => `<tr><td>${dateBR(row.date)}</td><td>${esc([row.item?.marca, row.item?.modelo].filter(Boolean).join(" · ") || "—")}</td>
        <td>${esc(row.quantity)} ${esc(row.item?.unidade_medida || "un")}</td><td>${brl(row.unitCost)}</td><td>${brl(row.total)}</td>
        <td>${row.initial ? dateBR(row.item.data_validade) : "—"}</td><td>${row.initial ? `${esc(row.item.quantidade_atual)} ${esc(row.item.unidade_medida || "un")}` : "—"}</td>
        <td>${row.initial ? `<div class="row-actions"><button class="btn" data-edit="${esc(row.item.id)}">Editar</button>
        ${row.item.natureza_estoque === "consumivel" ? `<button class="btn" data-stock="${esc(row.item.id)}">Estoque</button>` : ""}
        <button class="btn" data-assets="${esc(row.item.id)}">Unidades</button><button class="btn" data-history="${esc(row.item.id)}">Histórico</button>
        <button class="btn danger" data-delete="${esc(row.item.id)}">Excluir</button></div>` : "—"}</td></tr>`).join("")}
      </tbody></table></div>
      <h3>Movimentações</h3><div class="tablewrap"><table><thead><tr><th>Data</th><th>Tipo</th><th>Quantidade</th><th>Observações</th></tr></thead><tbody>
      ${(movements.data || []).map(row => `<tr><td>${esc(new Intl.DateTimeFormat("pt-BR", { dateStyle: "short", timeStyle: "short" }).format(new Date(row.registrado_em)))}</td>
        <td>${esc(movementLabels[row.tipo] || row.tipo.replaceAll("_", " "))}</td><td>${esc(row.quantidade)} ${esc(row.unidade)}</td><td>${esc(row.observacoes || "—")}</td></tr>`).join("")}
      ${movements.data?.length ? "" : '<tr><td colspan="4" class="empty">Nenhuma movimentação.</td></tr>'}</tbody></table></div>`);
    dialog.querySelector("[data-add-purchase]").onclick = () => {
      dialog.remove();
      void run(() => openForm(null, first.grupo_item, { categoria_item: first.categoria_item, subcategoria_item: first.subcategoria_item })).catch(() => {});
    };
    dialog.addEventListener("click", event => {
      const button = event.target.closest("[data-edit],[data-stock],[data-history],[data-delete],[data-assets]");
      if (!button) return;
      const item = itemById.get(button.dataset.edit || button.dataset.stock || button.dataset.history || button.dataset.delete || button.dataset.assets);
      dialog.remove();
      if (button.dataset.assets) void run(() => openPatrimonio(item, aquariums)).catch(() => {});
      if (button.dataset.stock) void run(() => openStock(item)).catch(() => {});
      if (button.dataset.edit) void run(() => openForm(item)).catch(() => {});
      if (button.dataset.history) void run(() => openHistory(item)).catch(() => {});
      if (button.dataset.delete) void run(() => deleteItem(item)).catch(() => {});
    });
  };

  root.querySelector("#item-add").onclick = chooseGroup;
  root.querySelector("#item-search").oninput = () => draw();
  root.querySelector("#item-category").onchange = () => draw();
  root.querySelector("#item-group").onchange = () => draw();
  ["item-subcategory", "item-control", "item-status", "item-sort"].forEach(id => {
    root.querySelector(`#${id}`).onchange = () => draw();
  });
  root.querySelector("#item-view-toggle").onclick = event => {
    gridView = !gridView;
    event.currentTarget.textContent = gridView ? "Ver em lista" : "Ver em grade";
    draw();
  };
  aquariumFilter.onchange = () => {
    setAquariumContext(aquariumFilter.value);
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
