import { confirmAction } from "./confirm.js";
import { loadingCards, createPager } from "./cards.js";
import { supabase, deleteMedia, signedMediaUrl, uploadMedia } from "../supabaseClient.js";
import { modal, run, toast } from "../app.js";
import { aquariumOptions, attachFilterToggle, attachImagePreview, brl, dateBR, esc, formModal, localDate } from "./shared.js";

const categories = [
  { value: "anfibio", label: "Anfíbios" },
  { value: "coral", label: "Corais" },
  { value: "invertebrado", label: "Invertebrados" },
  { value: "peixe", label: "Peixes" },
  { value: "planta", label: "Planta" },
  { value: "reptil", label: "Réptil" }
];
const entries = [
  { value: "coleta_natureza", label: "Coleta na Natureza" },
  { value: "compra", label: "Compra" },
  { value: "doacao", label: "Doação" },
  { value: "nascimento", label: "Nascimento" },
  { value: "resgate_reabilitacao", label: "Resgate / Reabilitação" },
  { value: "troca", label: "Troca" }
];
const statusLabels = { ativo: "Ativo", morto: "Morto", doado: "Doado", vendido: "Vendido", excluido: "Excluído" };
const categoryIcons = {
  anfibio: "fa-frog", coral: "fa-water", invertebrado: "fa-shrimp",
  peixe: "fa-fish", planta: "fa-leaf", reptil: "fa-dragon"
};
const movementLabels = { saldo_inicial: "Saldo inicial", entrada: "Entrada", transferencia: "Transferência", baixa: "Baixa" };
const legacyLabels = {
  criacao: "Criação de registro", transferencia_tanque: "Transferência",
  baixa_morte: "Baixa por morte", baixa_saida: "Baixa por saída", ajuste_lote: "Alteração de registro"
};

const normalizeName = value => (value || "").trim().replace(/\s+/g, " ").toLocaleLowerCase("pt-BR");
export const faunaGroupKey = row => JSON.stringify([
  row.categoria_fauna, normalizeName(row.nome_popular), normalizeName(row.especie_cientifica)
]);
export function groupFauna(rows) {
  const groups = new Map();
  for (const row of rows) {
    const key = faunaGroupKey(row);
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(row);
  }
  return [...groups].map(([key, records]) => ({ key, records }));
}

export async function renderFauna(initialAquariumId = "") {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">VIDA NOS TANQUES</div><h1>Fauna e Flora</h1>
      <p class="muted">Acompanhe saldos, entradas, transferências e baixas.</p></div>
      <div class="pagehead-actions">
        <button class="btn primary" id="fauna-add"><i class="fa-solid fa-plus"></i> Novo registro</button>
        <button class="btn filter-toggle" type="button" id="fauna-filter-toggle" aria-label="Mostrar filtros" aria-expanded="false" aria-controls="fauna-filters" title="Mostrar filtros"><img src="./icons/filter.svg" alt=""></button>
      </div>
    </div>
    <div class="toolbar" id="fauna-filters" hidden>
      <input class="search" id="fauna-search" type="search" placeholder="Buscar espécies...">
      <select class="search" id="fauna-aquarium" aria-label="Filtrar por aquário"><option value="">Todos os aquários</option></select>
      <select class="search" id="fauna-status" aria-label="Filtrar por status"><option value="">Todos os status</option>
        <option value="ativo">Ativos</option><option value="morto">Mortos</option>
        <option value="doado">Doados</option><option value="vendido">Vendidos</option></select>
    </div>
    <section id="fauna-cards" class="fauna-grid" aria-label="Registros de fauna e flora">
      ${loadingCards("fauna")}</section>
    <nav class="pager" aria-label="Paginação" hidden></nav><div class="currents" aria-hidden="true"></div>`;

  attachFilterToggle(root.querySelector("#fauna-filter-toggle"), root.querySelector("#fauna-filters"));
  const aquariumFilter = root.querySelector("#fauna-aquarium");
  const aquariums = await aquariumOptions();
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  const aquariumName = id => aquariumById.get(id)?.nome || "Aquário não encontrado";
  aquariumFilter.innerHTML = `<option value="">Todos os aquários</option>${aquariums.map(aquarium =>
    `<option value="${esc(aquarium.id)}">${esc(aquarium.nome)}</option>`).join("")}`;
  aquariumFilter.value = aquariums.some(aquarium => aquarium.id === initialAquariumId) ? initialAquariumId : "";

  let groups = [], balances = [], purchases = [], movements = [], legacy = [];
  let visibleGroups = [], detailModal = null, detailId = null, detailTab = "aquarios", detailVersion = 0;
  const groupBalances = id => balances.filter(row => row.grupo_id === id && Number(row.quantidade) > 0);
  const groupTotal = (id, aquariumId = "") => groupBalances(id)
    .filter(row => !aquariumId || row.aquario_id === aquariumId)
    .reduce((sum, row) => sum + Number(row.quantidade), 0);
  const findGroup = () => groups.find(group => group.id === detailId);

  const load = async () => {
    const results = await Promise.all([
      supabase.from("fauna_grupos").select("*").order("created_at", { ascending: false }),
      supabase.from("fauna_saldos").select("*"),
      supabase.from("fauna_entradas").select("*").order("data_entrada", { ascending: false }),
      supabase.from("fauna_movimentos").select("*").order("data_movimento", { ascending: false }),
      supabase.from("fauna").select("*").order("created_at", { ascending: false })
    ]);
    for (const result of results) if (result.error) throw result.error;
    [groups, balances, purchases, movements, legacy] = results.map(result => result.data || []);
  };

  const paginate = createPager(root.querySelector(".pager"), () => draw().catch(error => toast(error.message)));
  const draw = async () => {
    const aquariumId = aquariumFilter.value;
    const status = root.querySelector("#fauna-status").value;
    const query = root.querySelector("#fauna-search").value.trim().toLocaleLowerCase("pt-BR");
    visibleGroups = groups.filter(group => {
      if (query && !`${group.nome_popular} ${group.especie_cientifica || ""} ${group.observacoes || ""}`.toLocaleLowerCase("pt-BR").includes(query)) return false;
      if (!status || status === "ativo") {
        if (status === "ativo") return groupTotal(group.id, aquariumId) > 0;
        if (!aquariumId) return true;
        return groupTotal(group.id, aquariumId) > 0 ||
          movements.some(move => move.grupo_id === group.id && (move.aquario_origem_id === aquariumId || move.aquario_destino_id === aquariumId)) ||
          legacy.some(row => row.grupo_id === group.id && row.aquario_id === aquariumId);
      }
      return movements.some(move => move.grupo_id === group.id && move.status === status && (!aquariumId || move.aquario_origem_id === aquariumId)) ||
        legacy.some(row => row.grupo_id === group.id && row.status === status && (!aquariumId || row.aquario_id === aquariumId));
    }).sort((a, b) => Number(groupTotal(a.id, aquariumId) === 0) - Number(groupTotal(b.id, aquariumId) === 0));
    visibleGroups = paginate(visibleGroups, JSON.stringify([query, status, aquariumId]));
    const grid = root.querySelector("#fauna-cards");
    grid.innerHTML = visibleGroups.map((group, index) => {
      const total = groupTotal(group.id, aquariumId);
      return `<button type="button" class="card fauna-card${total === 0 ? " fauna-card--historical" : ""}" data-fauna-group="${index}">
      <span class="fauna-card-cover">
        <i class="fa-solid ${categoryIcons[group.categoria_fauna] || "fa-fish"}" aria-hidden="true"></i>
        <img data-fauna-photo="${index}" alt="" loading="lazy" hidden>
        ${total === 0 ? `<span class="fauna-card-status">Histórico</span>` : ""}
      </span>
      <span class="fauna-card-body">
        <span class="muted">${esc(categories.find(category => category.value === group.categoria_fauna)?.label || group.categoria_fauna)}</span>
        <strong>${esc(group.nome_popular)}</strong>
        ${group.especie_cientifica ? `<em>${esc(group.especie_cientifica)}</em>` : ""}
        <span class="fauna-card-count">${total === 0 ? "Nenhum ativo" : `<strong>${total}</strong> ${aquariumId ? "ativos neste aquário" : "ativos no total"}`}</span>
        <span class="fauna-card-link">Ver detalhes <i class="fa-solid fa-arrow-right" aria-hidden="true"></i></span>
      </span>
    </button>`;
    }).join("") || `<p class="empty">Nenhum registro de fauna ou flora encontrado.</p>`;
    await Promise.all(visibleGroups.map(async (group, index) => {
      if (!group.storage_path) return;
      const image = grid.querySelector(`[data-fauna-photo="${index}"]`);
      const url = await signedMediaUrl(group.storage_path);
      if (!image?.isConnected) return;
      image.src = url;
      image.hidden = false;
      image.previousElementSibling.hidden = true;
    }));
  };

  const removeUnreferencedPhoto = async path => {
    if (!path) return;
    const results = await Promise.all([
      supabase.from("fauna_grupos").select("id").eq("storage_path", path).limit(1),
      supabase.from("fauna").select("id").eq("storage_path", path).limit(1)
    ]);
    for (const result of results) if (result.error) throw result.error;
    if (results.every(result => !result.data.length)) await deleteMedia(path);
  };

  const renderDetails = async () => {
    const container = detailModal;
    const version = ++detailVersion;
    const group = findGroup();
    if (!container?.isConnected) return;
    const content = container.querySelector("[data-fauna-detail]");
    if (!group) {
      content.innerHTML = `<p class="empty">Este item foi excluído.</p>`;
      return;
    }
    const oldRows = legacy.filter(row => row.grupo_id === group.id);
    let oldEvents = [];
    if (oldRows.length) {
      const result = await supabase.from("fauna_movimentacoes_log").select("*")
        .in("fauna_id", oldRows.map(row => row.id)).order("registrado_em", { ascending: false });
      if (result.error) throw result.error;
      oldEvents = result.data || [];
    }
    if (!container.isConnected || version !== detailVersion) return;
    const groupPurchases = purchases.filter(row => row.grupo_id === group.id)
      .sort((a, b) => b.data_entrada.localeCompare(a.data_entrada) || b.created_at.localeCompare(a.created_at));
    const oldById = new Map(oldRows.map(row => [row.id, row]));
    const groupMovements = [
      ...movements.filter(row => row.grupo_id === group.id),
      ...oldEvents.map(event => {
        const record = oldById.get(event.fauna_id);
        const isDischarge = event.tipo_evento === "baixa_morte" || event.tipo_evento === "baixa_saida";
        return {
          ...event, legado: true, tipo: event.tipo_evento,
          data_movimento: event.registrado_em.slice(0, 10),
          quantidade: event.quantidade_movimentada,
          origem_nome: event.aquario_origem_id ? aquariumName(event.aquario_origem_id) : null,
          destino_nome: event.aquario_destino_id ? aquariumName(event.aquario_destino_id) : null,
          status: isDischarge && record?.status !== "ativo" ? record?.status : null,
          motivo: event.detalhes || (isDischarge ? record?.motivo_saida : null)
        };
      })
    ].sort((a, b) => b.data_movimento.localeCompare(a.data_movimento) || b.registrado_em.localeCompare(a.registrado_em));
    const activeBalances = groupBalances(group.id);
    const tabs = [
      ["aquarios", "Aquários"], ["entradas", "Entradas"], ["movimentacoes", "Movimentações"]
    ];
    const aquariumPanel = `<div class="fauna-history">${activeBalances.map(row => `<article class="fauna-history-event">
      <strong>${esc(aquariumName(row.aquario_id))}</strong><span>${Number(row.quantidade)} ativos</span>
    </article>`).join("") || `<p class="muted">Nenhum indivíduo ativo em aquários.</p>`}</div>`;
    const entriesPanel = `<div class="fauna-history">${groupPurchases.map(row => `<article class="fauna-line">
      <div><strong>${dateBR(row.data_entrada)} · ${Number(row.quantidade)} unidade(s)</strong>
        <span>${esc(row.aquario_nome)} · ${esc(entries.find(entry => entry.value === row.tipo_entrada)?.label || row.tipo_entrada)}</span>
        <span>Unitário: ${brl(row.custo_unitario)} · Total: ${brl(row.custo_total)}</span>
        ${row.movimentada ? `<span>Quantidade e exclusão bloqueadas após movimentação do item.</span>` : ""}
        ${row.observacoes ? `<span>${esc(row.observacoes)}</span>` : ""}</div>
      <div class="row-actions">
        <button type="button" class="btn" data-edit-entry="${esc(row.id)}" aria-label="Editar entrada"><i class="fa-solid fa-pen"></i></button>
        <button type="button" class="btn danger" data-delete-entry="${esc(row.id)}" aria-label="Excluir entrada" ${row.movimentada ? "disabled" : ""}><i class="fa-solid fa-trash"></i></button>
      </div></article>`).join("") || `<p class="muted">Nenhuma entrada registrada no novo controle.</p>`}</div>
      ${oldRows.length ? `<h4>Registros anteriores</h4>
        <p class="muted">Registros preservados do controle antigo; podem incluir divisões de transferências ou baixas e não representam necessariamente entradas.</p>
        <div class="fauna-history">${oldRows.map(row => `<article class="fauna-history-event">
          <strong>${dateBR(row.data_entrada)} · ${Number(row.quantidade)} unidade(s)</strong>
          <span>${esc(aquariumName(row.aquario_id))} · ${esc(statusLabels[row.status] || row.status)}</span>
          <span>Unitário: ${brl(row.custo_unitario)} · Total: ${brl(row.custo_total)}</span>
        </article>`).join("")}</div>` : ""}`;
    const movementPanel = `${oldEvents.length ? `<p class="muted">Histórico anterior: quantidades de eventos legados podem não representar a movimentação real.</p>` : ""}
    <div class="fauna-history">${groupMovements.map(row => `<article class="fauna-history-event">
      <strong>${row.legado ? "Legado · " : ""}${esc((row.legado ? legacyLabels : movementLabels)[row.tipo] || row.tipo)}${row.status ? ` · ${esc(statusLabels[row.status] || row.status)}` : ""}</strong>
      <span>${dateBR(row.data_movimento)} · ${row.legado ? "Quantidade registrada" : "Quantidade"}: ${Number(row.quantidade)}</span>
      ${row.origem_nome ? `<span>Origem: ${esc(row.origem_nome)}</span>` : ""}
      ${row.destino_nome ? `<span>Destino: ${esc(row.destino_nome)}</span>` : ""}
      ${row.motivo ? `<span>${esc(row.motivo)}</span>` : ""}
    </article>`).join("") || `<p class="muted">Nenhuma movimentação registrada.</p>`}</div>`;
    content.innerHTML = `${group.storage_path ? `<img class="fauna-record-photo" data-detail-photo alt="Foto de ${esc(group.nome_popular)}" hidden>` : ""}
      <p class="muted">Total: <strong>${groupTotal(group.id)}</strong></p>
      <dl class="fauna-record-info">
        <div><dt>Categoria</dt><dd>${esc(categories.find(category => category.value === group.categoria_fauna)?.label || group.categoria_fauna)}</dd></div>
        <div><dt>Espécie científica</dt><dd>${esc(group.especie_cientifica || "Não informada")}</dd></div>
        ${group.observacoes ? `<div class="fauna-info-wide"><dt>Observações</dt><dd>${esc(group.observacoes)}</dd></div>` : ""}
      </dl>
      <div class="row-actions fauna-main-actions">
        <button type="button" class="btn primary" data-action="add">Adicionar mais</button>
        <button type="button" class="btn" data-action="transfer" ${activeBalances.length ? "" : "disabled"}>Transferir</button>
        <button type="button" class="btn" data-action="discharge" ${activeBalances.length ? "" : "disabled"}>Dar baixa</button>
        <button type="button" class="btn" data-action="edit">Editar item</button>
        <button type="button" class="btn danger" data-action="delete">Excluir</button>
      </div>
      <nav class="fauna-tabs" aria-label="Detalhes do item">${tabs.map(([id, label]) =>
        `<button type="button" class="btn ${detailTab === id ? "primary" : ""}" data-tab="${id}" aria-pressed="${detailTab === id}">${label}</button>`).join("")}</nav>
      ${detailTab === "aquarios" ? aquariumPanel : detailTab === "entradas" ? entriesPanel : movementPanel}`;
    if (group.storage_path) {
      const image = content.querySelector("[data-detail-photo]");
      const url = await signedMediaUrl(group.storage_path);
      if (container.isConnected && version === detailVersion) {
        image.src = url;
        image.hidden = false;
      }
    }
  };

  const reload = async () => {
    await load();
    await draw();
    if (detailModal?.isConnected) await renderDetails();
  };

  const identityFields = [
    { name: "nome_popular", label: "Nome popular", required: true },
    { name: "especie_cientifica", label: "Espécie científica" },
    { name: "categoria_fauna", label: "Categoria", type: "select", required: true, value: "peixe", options: categories }
  ];
  const entryFields = [
    { name: "quantidade", label: "Quantidade", type: "number", min: 1, step: 1, required: true, value: 1 },
    { name: "custo_unitario", label: "Custo unitário", type: "number", min: 0, step: "0.01", placeholder: "R$ 12,00" },
    { name: "custo_total", label: "Custo total", type: "number", min: 0, step: "0.01" },
    { name: "tipo_entrada", label: "Entrada", type: "select", required: true, value: "compra", options: entries },
    { name: "data_entrada", label: "Data da entrada", type: "date", required: true, value: localDate() },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];
  const aquariumField = { name: "aquario_id", label: "Aquário", type: "search-select", required: true,
    placeholder: "Pesquise e selecione um aquário", options: aquariums.map(row => ({ value: row.id, label: row.nome })) };

  const setupCosts = (container, existing) => {
    const quantity = container.querySelector('[name="quantidade"]');
    const unit = container.querySelector('[name="custo_unitario"]');
    const total = container.querySelector('[name="custo_total"]');
    let manuallyEdited = existing
      ? Math.abs(Number(existing.custo_total || 0) - Number(existing.quantidade || 0) * Number(existing.custo_unitario || 0)) > 0.009
      : false;
    const calculate = () => {
      if (!manuallyEdited && unit.value !== "") total.value = (Number(quantity.value || 0) * Number(unit.value || 0)).toFixed(2);
    };
    quantity.addEventListener("input", calculate);
    unit.addEventListener("input", () => { manuallyEdited = false; calculate(); });
    total.addEventListener("input", () => { manuallyEdited = true; });
  };
  const addPhotoField = (container, currentPath) => {
    const field = document.createElement("div");
    field.className = "field field-wide";
    field.innerHTML = `<label for="fauna-photo-file">Foto (opcional)</label>
      <input id="fauna-photo-file" type="file" accept="image/jpeg,image/png,image/webp">
      <small class="muted">${currentPath ? "Selecione outra foto para substituir a atual." : "JPG, PNG ou WEBP; até 5 MB."}</small>`;
    container.querySelector(".formgrid").append(field);
    attachImagePreview(field.querySelector('input[type="file"]'));
  };
  const costs = values => {
    const quantity = Number(values.quantidade);
    const total = Number(values.custo_total ?? 0);
    const unit = values.custo_unitario !== null ? Number(values.custo_unitario)
      : values.custo_total !== null ? Number((total / quantity).toFixed(2)) : 0;
    return { quantity, unit, total: values.custo_total !== null ? total : Number((quantity * unit).toFixed(2)) };
  };
  const cleanFailedUpload = async path => {
    if (!path) return;
    try { await deleteMedia(path); } catch (error) { console.error("Não foi possível remover a foto enviada:", error); }
  };

  const openEntry = async (group, existing) => {
    const isNewItem = !group && !existing;
    const isEdit = Boolean(existing);
    const fields = [
      ...(!isEdit ? [aquariumField] : []),
      ...(isNewItem ? identityFields : []),
      ...entryFields.map(field => field.name === "quantidade" && existing?.movimentada ? { ...field, readonly: true } : field)
    ];
    await formModal({
      title: isEdit ? "Editar entrada" : group ? `Adicionar ${group.nome_popular}` : "Novo registro de fauna",
      fields, record: existing || {},
      onOpen: container => {
        setupCosts(container, existing);
        if (isNewItem) addPhotoField(container, null);
      },
      onSave: async (values, _record, container) => {
        const { quantity, unit, total } = costs(values);
        let uploadedPath = null;
        if (isNewItem) {
          const file = container.querySelector("#fauna-photo-file").files[0];
          if (file) uploadedPath = (await uploadMedia(file, "fauna")).path;
        }
        const args = isEdit ? {
          p_entrada_id: existing.id, p_quantidade: quantity, p_custo_unitario: unit, p_custo_total: total,
          p_data: values.data_entrada, p_tipo: values.tipo_entrada, p_observacoes: values.observacoes
        } : {
          p_grupo_id: group?.id || null, p_aquario_id: values.aquario_id,
          p_nome: values.nome_popular || null, p_especie: values.especie_cientifica || null,
          p_categoria: values.categoria_fauna || null, p_quantidade: quantity,
          p_custo_unitario: unit, p_custo_total: total, p_tipo: values.tipo_entrada,
          p_data: values.data_entrada, p_observacoes: values.observacoes, p_storage_path: uploadedPath
        };
        const { error } = await supabase.rpc(isEdit ? "fauna_editar_entrada" : "fauna_adicionar_entrada", args);
        if (error) {
          await cleanFailedUpload(uploadedPath);
          throw error;
        }
        container.remove();
        toast(isEdit ? "Entrada atualizada." : "Entrada registrada.");
        if (!isEdit) window.mobilePush?.created("fauna");
        await reload();
      }
    });
  };

  const openEditGroup = async group => {
    await formModal({
      title: `Editar ${group.nome_popular}`,
      fields: [...identityFields, { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }],
      record: group,
      onOpen: container => addPhotoField(container, group.storage_path),
      onSave: async (values, _record, container) => {
        const file = container.querySelector("#fauna-photo-file").files[0];
        const uploadedPath = file ? (await uploadMedia(file, "fauna")).path : null;
        const { error } = await supabase.rpc("fauna_editar_grupo", {
          p_grupo_id: group.id, p_nome: values.nome_popular, p_especie: values.especie_cientifica,
          p_categoria: values.categoria_fauna, p_observacoes: values.observacoes,
          p_storage_path: uploadedPath || group.storage_path
        });
        if (error) {
          await cleanFailedUpload(uploadedPath);
          throw error;
        }
        container.remove();
        await reload();
        if (uploadedPath) await removeUnreferencedPhoto(group.storage_path);
        toast("Item atualizado.");
      }
    });
  };

  const openMovement = async (group, transfer) => {
    const available = groupBalances(group.id);
    if (!available.length) return toast("Não há saldo disponível para movimentar.");
    if (transfer && aquariums.length < 2) return toast("Cadastre outro aquário antes de transferir.");
    const origins = available.map(row => ({ value: row.aquario_id, label: `${aquariumName(row.aquario_id)} (${row.quantidade} disponíveis)` }));
    await formModal({
      title: `${transfer ? "Transferir" : "Registrar baixa"} — ${group.nome_popular}`,
      fields: [
        { name: "origem", label: "Aquário de origem", type: "select", required: true, options: origins },
        ...(transfer ? [{ name: "destino", label: "Aquário de destino", type: "search-select", required: true,
          options: aquariums.map(row => ({ value: row.id, label: row.nome })) }] : []),
        { name: "quantidade", label: "Quantidade", type: "number", min: 1, step: 1, required: true, value: 1 },
        ...(!transfer ? [{ name: "status", label: "Motivo", type: "select", required: true, options: [
          { value: "morto", label: "Morte" }, { value: "doado", label: "Doado" }, { value: "vendido", label: "Vendido" }
        ] }] : []),
        { name: "data", label: "Data", type: "date", required: true, value: localDate() },
        { name: "motivo", label: "Observação", type: "textarea", rows: 3, fullWidth: true }
      ],
      onOpen: container => {
        const origin = container.querySelector('[name="origem"]');
        const quantity = container.querySelector('[name="quantidade"]');
        const updateMaximum = () => { quantity.max = String(available.find(row => row.aquario_id === origin.value)?.quantidade || 0); };
        origin.addEventListener("change", updateMaximum);
        updateMaximum();
      },
      onSave: async (values, _record, container) => {
        if (transfer && values.origem === values.destino) throw new Error("Escolha um aquário de destino diferente da origem.");
        const { error } = await supabase.rpc("fauna_movimentar", {
          p_grupo_id: group.id, p_origem_id: values.origem, p_destino_id: transfer ? values.destino : null,
          p_quantidade: Number(values.quantidade), p_status: transfer ? null : values.status,
          p_data: values.data, p_motivo: values.motivo
        });
        if (error) throw error;
        container.remove();
        toast(transfer ? "Transferência registrada." : "Baixa registrada.");
        await reload();
      }
    });
  };

  const deleteEntry = async entry => {
    if (!await confirmAction("Excluir esta entrada e retirar sua quantidade do saldo?")) return;
    const { error } = await supabase.rpc("fauna_excluir_entrada", { p_entrada_id: entry.id });
    if (error) throw error;
    toast("Entrada excluída.");
    await reload();
  };
  const deleteGroup = group => {
    const dialog = modal(`Excluir ${group.nome_popular}`, `<p>Esta ação exclui permanentemente o item, seu saldo, entradas e histórico. Não pode ser desfeita.</p>
      <p>Você também pode transferir os indivíduos ativos para outro aquário e manter o item.</p>
      <div class="form-actions"><button type="button" class="btn" data-close>Cancelar</button>
        <button type="button" class="btn" data-transfer-items ${groupTotal(group.id) && aquariums.length > 1 ? "" : "disabled"}>Transferir itens</button>
        <button type="button" class="btn danger" data-confirm-delete>Excluir</button></div>`);
    dialog.querySelector("[data-transfer-items]").onclick = () => {
      dialog.remove();
      void run(() => openMovement(group, true)).catch(() => {});
    };
    dialog.querySelector("[data-confirm-delete]").onclick = () => {
      void run(async () => {
        const paths = [...new Set([group.storage_path, ...legacy.filter(row => row.grupo_id === group.id).map(row => row.storage_path)].filter(Boolean))];
        const { error } = await supabase.rpc("fauna_excluir_grupo", { p_grupo_id: group.id });
        if (error) throw error;
        dialog.remove();
        detailModal?.remove();
        detailModal = null;
        await reload();
        for (const path of paths) await removeUnreferencedPhoto(path);
        toast("Item excluído.");
      }).catch(() => {});
    };
  };

  const openDetails = async group => {
    detailId = group.id;
    detailTab = "aquarios";
    detailModal = modal(`Detalhes — ${group.nome_popular}`, `<div data-fauna-detail></div>`);
    detailModal.addEventListener("click", event => {
      const tab = event.target.closest("[data-tab]");
      if (tab) {
        detailTab = tab.dataset.tab;
        void run(renderDetails).catch(() => {});
        return;
      }
      const action = event.target.closest("[data-action], [data-edit-entry], [data-delete-entry]");
      if (!action) return;
      const current = findGroup();
      if (!current) return toast("Item não encontrado. Atualize a tela.");
      const entryId = action.dataset.editEntry || action.dataset.deleteEntry;
      const entry = entryId && purchases.find(row => row.id === entryId && row.grupo_id === current.id);
      if (entryId && !entry) return toast("Entrada não encontrada. Atualize a tela.");
      const operation = action.dataset.editEntry ? () => openEntry(current, entry)
        : action.dataset.deleteEntry ? () => deleteEntry(entry)
        : action.dataset.action === "add" ? () => openEntry(current)
        : action.dataset.action === "transfer" ? () => openMovement(current, true)
        : action.dataset.action === "discharge" ? () => openMovement(current, false)
        : action.dataset.action === "edit" ? () => openEditGroup(current)
        : () => deleteGroup(current);
      void run(operation).catch(() => {});
    });
    await renderDetails();
  };

  root.querySelector("#fauna-add").onclick = () => { void run(() => openEntry()).catch(() => {}); };
  root.querySelector("#fauna-search").oninput = () => { void run(draw).catch(() => {}); };
  root.querySelector("#fauna-status").onchange = () => { void run(draw).catch(() => {}); };
  aquariumFilter.onchange = () => {
    void run(draw).catch(() => {});
  };
  root.querySelector("#fauna-cards").addEventListener("click", event => {
    const card = event.target.closest("[data-fauna-group]");
    if (!card) return;
    const group = visibleGroups[Number(card.dataset.faunaGroup)];
    if (group) void run(() => openDetails(group)).catch(() => {});
  });
  await load();
  await draw();
}
