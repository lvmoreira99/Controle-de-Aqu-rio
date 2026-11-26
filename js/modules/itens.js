import { supabase, deleteMedia, signedMediaUrl, uploadMedia } from "../supabaseClient.js";
import { modal, run, setAquariumContext, state, toast } from "../app.js";
import { aquariumOptions, brl, dateBR, esc, formModal, localDate } from "./shared.js";

const categories = [
  { value: "equipamento", label: "Equipamento" },
  { value: "planta_natural", label: "Planta natural" },
  { value: "planta_artificial", label: "Planta artificial" },
  { value: "hardscape_decoracao", label: "Hardscape & decoração" },
  { value: "substrato_midia", label: "Substrato & mídias" },
  { value: "consumivel", label: "Consumível" }
];
const statuses = [
  { value: "em_uso", label: "Em uso" },
  { value: "estoque_reserva", label: "Estoque / reserva" },
  { value: "manutencao", label: "Em manutenção" },
  { value: "descartado", label: "Descartado" }
];

export async function renderItens() {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">EQUIPAMENTOS E INSUMOS</div><h1>Itens & Estoque</h1>
      <p class="muted">Controle itens fixos, consumíveis, compras e reposições.</p></div>
      <button class="btn primary" id="item-add"><i class="fa-solid fa-plus"></i> Novo item</button>
    </div>
    <div class="toolbar"><input class="search" id="item-search" type="search" placeholder="Buscar itens...">
      <select class="search" id="item-aquarium"><option value="">Todos os aquários</option></select>
      <select class="search" id="item-category"><option value="">Todas as categorias</option>
        ${categories.map(item => `<option value="${item.value}">${item.label}</option>`).join("")}</select></div>
    <section class="card tablewrap"><table><thead><tr><th>Item</th><th>Categoria</th><th>Aquário</th><th>Qtd.</th><th>Potência</th><th>Custo</th><th>Status</th><th>Ações</th></tr></thead>
      <tbody id="item-rows"><tr><td colspan="8" class="empty">Carregando...</td></tr></tbody></table></section>`;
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

  const draw = async () => {
    const query = root.querySelector("#item-search").value.trim().toLocaleLowerCase("pt-BR");
    const category = root.querySelector("#item-category").value;
    const aquariumId = aquariumFilter.value;
    const visible = items.filter(item => (!aquariumId || item.aquario_id === aquariumId) &&
      (!category || item.categoria === category) && (!query ||
      `${item.nome} ${item.categoria} ${item.local_compra_vendedor || ""} ${item.observacoes || ""}`.toLocaleLowerCase("pt-BR").includes(query)));
    const tbody = root.querySelector("#item-rows");
    if (!visible.length) {
      tbody.innerHTML = `<tr><td colspan="8" class="empty">Nenhum item encontrado.</td></tr>`;
      return;
    }
    tbody.innerHTML = visible.map(item => `<tr>
      <td><div class="fauna-name">${item.storage_path ? `<img data-item-photo="${esc(item.id)}" alt="" loading="lazy">` : ""}
        <span>${esc(item.nome)}${item.natureza_estoque === "consumivel" && Number(item.quantidade_atual) <= Number(item.quantidade_minima_alerta) ? `<small class="low-stock">Estoque baixo</small>` : ""}</span></div></td>
      <td>${esc(categories.find(option => option.value === item.categoria)?.label || item.categoria)}</td>
      <td>${esc(aquariumById.get(item.aquario_id)?.nome || "—")}</td>
      <td>${Number(item.quantidade_atual)} ${esc(item.unidade_medida || "un")}</td>
      <td>${Number(item.potencia_watts || 0)} W · ${Number(item.horas_uso_dia || 0)} h/dia</td>
      <td>${brl(item.custo_aquisicao)}</td><td><span class="badge">${esc(statuses.find(option => option.value === item.status)?.label || item.status)}</span></td>
      <td><div class="row-actions">
        <button class="btn" data-edit="${esc(item.id)}">Editar</button>
        ${item.natureza_estoque === "consumivel" ? `<button class="btn" data-use="${esc(item.id)}">− Dar baixa</button><button class="btn" data-replenish="${esc(item.id)}">+ Repor</button><button class="btn" data-history="${esc(item.id)}">Histórico</button>` : ""}
        <button class="btn danger" data-delete="${esc(item.id)}">Excluir</button>
      </div></td></tr>`).join("");
    await Promise.all(visible.filter(item => item.storage_path).map(async item => {
      const image = tbody.querySelector(`[data-item-photo="${CSS.escape(item.id)}"]`);
      image.src = await signedMediaUrl(item.storage_path);
    }));
  };

  const fields = [
    { name: "nome", label: "Nome", required: true },
    { name: "categoria", label: "Categoria", type: "select", required: true, options: categories },
    { name: "natureza_estoque", label: "Natureza", type: "select", required: true, value: "fixo", options: [
      { value: "fixo", label: "Item fixo" }, { value: "consumivel", label: "Consumível" }
    ] },
    { name: "aquario_id", label: "Aquário (opcional)", type: "search-select", placeholder: "Pesquise um aquário", options:
      aquariums.map(aquarium => ({ value: aquarium.id, label: aquarium.nome })) },
    { name: "tem_dimensao", label: "Item possui dimensões físicas", type: "checkbox", value: false },
    { name: "comprimento_cm", label: "Comprimento (cm)", type: "number", min: 0.01, step: "0.01" },
    { name: "largura_cm", label: "Largura (cm)", type: "number", min: 0.01, step: "0.01" },
    { name: "altura_cm", label: "Altura (cm)", type: "number", min: 0.01, step: "0.01" },
    { name: "especificacao_tecnica", label: "Especificação técnica", type: "textarea", rows: 2, fullWidth: true },
    { name: "potencia_watts", label: "Potência (W)", type: "number", min: 0, step: "0.01", value: 0 },
    { name: "horas_uso_dia", label: "Uso diário", type: "select", value: 0, options: [0, 1, 2, 3, 6, 8, 12, 24].map(value => ({ value, label: `${value} h` })) },
    { name: "quantidade_atual", label: "Quantidade atual", type: "number", min: 0, step: "0.01", value: 1 },
    { name: "unidade_medida", label: "Unidade", value: "un" },
    { name: "quantidade_minima_alerta", label: "Estoque mínimo para alerta", type: "number", min: 0, step: "0.01", value: 0 },
    { name: "custo_aquisicao", label: "Custo de aquisição (R$)", type: "number", min: 0, step: "0.01", value: 0 },
    { name: "local_compra_vendedor", label: "Vendedor / local de compra" },
    { name: "status", label: "Status", type: "select", value: "em_uso", options: statuses },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];

  const openForm = async existing => {
    await formModal({
      title: existing ? "Editar item" : "Novo item",
      fields,
      record: existing || {},
      onOpen: modalRoot => {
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

        const toggle = () => {
          const consumable = modalRoot.querySelector('[name="natureza_estoque"]').value === "consumivel";
          ["quantidade_atual", "unidade_medida", "quantidade_minima_alerta"].forEach(name => {
            modalRoot.querySelector(`[name="${name}"]`).closest(".field").hidden = !consumable;
          });
          const hasDimensions = modalRoot.querySelector('[name="tem_dimensao"]').checked;
          dimensionGroup.hidden = !hasDimensions;
          dimensionNames.forEach(name => {
            modalRoot.querySelector(`[name="${name}"]`).required = hasDimensions;
          });
        };
        modalRoot.querySelector('[name="natureza_estoque"]').onchange = toggle;
        modalRoot.querySelector('[name="tem_dimensao"]').onchange = toggle;
        toggle();
      },
      onSave: async (values, record, modalRoot) => {
        const hasDimensions = values.tem_dimensao === true;
        const data = {
          ...values,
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
        const result = record.id
          ? await supabase.from("itens").update(data).eq("id", record.id)
          : await supabase.from("itens").insert(data);
        if (result.error) {
          if (uploadedPath) await deleteMedia(uploadedPath);
          throw result.error;
        }
        if (uploadedPath && record.storage_path) await deleteMedia(record.storage_path);
        modalRoot.remove();
        toast("Item salvo.");
        await reload();
      }
    });
  };

  const openUse = async item => {
    await formModal({
      title: `Dar baixa — ${item.nome}`,
      fields: [{ name: "quantidade", label: `Quantidade usada (atual: ${item.quantidade_atual} ${item.unidade_medida})`, type: "number", min: 0.01, step: "0.01", required: true }],
      onSave: async values => {
        const { error } = await supabase.rpc("dar_baixa_consumivel", {
          p_item_id: item.id,
          p_quantidade_usada: Number(values.quantidade)
        });
        if (error) throw error;
        toast("Estoque atualizado.");
        await reload();
      }
    });
  };

  const openReplenish = async item => {
    await formModal({
      title: `Repor — ${item.nome}`,
      fields: [
        { name: "quantidade", label: "Quantidade comprada", type: "number", min: 0.01, step: "0.01", required: true },
        { name: "valor", label: "Valor pago (R$)", type: "number", min: 0, step: "0.01", required: true },
        { name: "data", label: "Data da compra", type: "date", required: true, value: localDate() },
        { name: "vendedor", label: "Vendedor / local de compra" },
        { name: "observacoes", label: "Observações", type: "textarea", rows: 2, fullWidth: true }
      ],
      onSave: async values => {
        const { error } = await supabase.rpc("registrar_reposicao_item", {
          p_item_id: item.id,
          p_quantidade_comprada: Number(values.quantidade),
          p_valor_pago: Number(values.valor),
          p_data_compra: values.data,
          p_vendedor: values.vendedor,
          p_observacoes: values.observacoes
        });
        if (error) throw error;
        toast("Reposição registrada.");
        await reload();
      }
    });
  };

  const openHistory = async item => {
    const { data, error } = await supabase.from("itens_historico_compras")
      .select("*").eq("item_id", item.id).order("data_compra", { ascending: false });
    if (error) throw error;
    modal(`Compras — ${item.nome}`, `<div class="tablewrap"><table><thead><tr><th>Data</th><th>Quantidade</th><th>Valor pago</th><th>Vendedor</th><th>Observações</th></tr></thead><tbody>
      ${(data || []).map(row => `<tr><td>${dateBR(row.data_compra)}</td><td>${row.quantidade_comprada}</td><td>${brl(row.valor_pago)}</td><td>${esc(row.local_compra_vendedor || "—")}</td><td>${esc(row.observacoes || "—")}</td></tr>`).join("")}
      ${data?.length ? "" : `<tr><td colspan="5" class="empty">Ainda não há compras registradas.</td></tr>`}
    </tbody></table></div>`);
  };

  const deleteItem = async item => {
    if (!confirm(`Excluir ${item.nome} e seu histórico de compras?`)) return;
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

  root.querySelector("#item-add").onclick = () => run(() => openForm());
  root.querySelector("#item-search").oninput = () => draw();
  root.querySelector("#item-category").onchange = () => draw();
  aquariumFilter.onchange = () => {
    setAquariumContext(aquariumFilter.value);
    draw();
  };
  root.querySelector("#item-rows").addEventListener("click", event => {
    const button = event.target.closest("[data-edit],[data-use],[data-replenish],[data-history],[data-delete]");
    if (!button) return;
    const item = items.find(row => row.id === (button.dataset.edit || button.dataset.use || button.dataset.replenish || button.dataset.history || button.dataset.delete));
    if (button.dataset.edit) run(() => openForm(item));
    if (button.dataset.use) run(() => openUse(item));
    if (button.dataset.replenish) run(() => openReplenish(item));
    if (button.dataset.history) run(() => openHistory(item));
    if (button.dataset.delete) run(() => deleteItem(item));
  });

  await draw();
}
