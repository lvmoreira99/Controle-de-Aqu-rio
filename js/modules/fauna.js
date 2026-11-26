import { supabase, deleteMedia, signedMediaUrl, uploadMedia } from "../supabaseClient.js";
import { modal, run, setAquariumContext, state, toast } from "../app.js";
import { aquariumOptions, attachImagePreview, brl, dateBR, esc, formModal, localDate } from "./shared.js";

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
const statusLabels = { ativo: "Ativo", morto: "Morto", doado: "Doado", vendido: "Vendido" };

export async function renderFauna() {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">VIDA NOS TANQUES</div><h1>Fauna e Flora</h1>
      <p class="muted">Acompanhe lotes, entradas, transferências e baixas.</p></div>
      <button class="btn primary" id="fauna-add"><i class="fa-solid fa-plus"></i> Novo registro</button>
    </div>
    <div class="toolbar">
      <input class="search" id="fauna-search" type="search" placeholder="Buscar espécies...">
      <select class="search" id="fauna-aquarium"><option value="">Todos os aquários</option></select>
      <select class="search" id="fauna-status"><option value="">Todos os status</option>
        <option value="ativo">Ativos</option><option value="morto">Mortos</option>
        <option value="doado">Doados</option><option value="vendido">Vendidos</option></select>
    </div>
    <section class="card tablewrap"><table><thead><tr><th>Espécie</th><th>Aquário</th><th>Categoria</th><th>Qtd.</th><th>Investimento</th><th>Entrada</th><th>Status</th><th>Ações</th></tr></thead>
      <tbody id="fauna-rows"><tr><td colspan="8" class="empty">Carregando...</td></tr></tbody></table></section>`;
  const aquariumFilter = root.querySelector("#fauna-aquarium");
  const [aquariumsResult, faunaResult] = await Promise.all([
    aquariumOptions(),
    supabase.from("fauna").select("*").order("created_at", { ascending: false })
  ]);
  if (faunaResult.error) throw faunaResult.error;
  const aquariums = aquariumResultToArray(aquariumsResult);
  aquariumFilter.innerHTML = `<option value="">Todos os aquários</option>${aquariums.map(aquarium =>
    `<option value="${esc(aquarium.id)}">${esc(aquarium.nome)}</option>`).join("")}`;
  aquariumFilter.value = aquariums.some(aquarium => aquarium.id === state.aquarioId) ? state.aquarioId : "";
  let rows = faunaResult.data || [];
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));

  const draw = async () => {
    let visible = rows;
    const aquariumId = aquariumFilter.value;
    const status = root.querySelector("#fauna-status").value;
    const query = root.querySelector("#fauna-search").value.trim().toLocaleLowerCase("pt-BR");
    if (aquariumId) visible = visible.filter(row => row.aquario_id === aquariumId);
    if (status) visible = visible.filter(row => row.status === status);
    if (query) visible = visible.filter(row =>
      `${row.nome_popular} ${row.especie_cientifica || ""} ${row.observacoes || ""}`.toLocaleLowerCase("pt-BR").includes(query)
    );
    const body = root.querySelector("#fauna-rows");
    if (!visible.length) {
      body.innerHTML = `<tr><td colspan="8" class="empty">Nenhum registro de fauna encontrado.</td></tr>`;
      return;
    }
    body.innerHTML = visible.map(row => `<tr>
      <td><div class="fauna-name">${row.storage_path ? `<img data-fauna-photo="${esc(row.id)}" alt="" loading="lazy">` : ""}
        <span>${esc(row.nome_popular)}${row.especie_cientifica ? `<small>${esc(row.especie_cientifica)}</small>` : ""}</span></div></td>
      <td>${esc(aquariumById.get(row.aquario_id)?.nome || "Aquário não encontrado")}</td>
      <td>${esc(categories.find(item => item.value === row.categoria_fauna)?.label || row.categoria_fauna)}</td>
      <td>${row.quantidade}</td><td>${brl(row.custo_total)}</td><td>${dateBR(row.data_entrada)}</td>
      <td><span class="badge">${esc(statusLabels[row.status] || row.status)}</span></td>
      <td><div class="row-actions">
        <button class="btn" data-edit="${esc(row.id)}">Editar</button>
        ${row.status === "ativo" ? `<button class="btn" data-transfer="${esc(row.id)}">Transferir</button><button class="btn" data-discharge="${esc(row.id)}">Dar baixa</button>` : ""}
        <button class="btn danger" data-delete="${esc(row.id)}">Excluir</button>
      </div></td></tr>`).join("");
    await Promise.all(visible.filter(row => row.storage_path).map(async row => {
      const image = body.querySelector(`[data-fauna-photo="${CSS.escape(row.id)}"]`);
      image.src = await signedMediaUrl(row.storage_path);
    }));
  };

  const fields = [
    { name: "aquario_id", label: "Aquário", type: "search-select", required: true, placeholder: "Pesquise e selecione um aquário", options: async () =>
      (await aquariumOptions()).map(aquarium => ({ value: aquarium.id, label: aquarium.nome })) },
    { name: "nome_popular", label: "Nome popular", required: true },
    { name: "especie_cientifica", label: "Espécie científica" },
    { name: "categoria_fauna", label: "Categoria", type: "select", required: true, value: "peixe", options: categories },
    { name: "quantidade", label: "Quantidade", type: "number", min: 1, step: 1, required: true, value: 1 },
    { name: "custo_unitario", label: "Custo unitário", type: "number", min: 0, step: "0.01", placeholder: "R$ 12,00" },
    { name: "custo_total", label: "Custo total", type: "number", min: 0, step: "0.01" },
    { name: "tipo_entrada", label: "Entrada", type: "select", required: true, value: "compra", options: entries },
    { name: "data_entrada", label: "Data da entrada", type: "date", required: true, value: localDate() },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
  ];

  const openForm = async existing => {
    const aquariumId = existing?.aquario_id || "";
    await formModal({
      title: existing ? "Editar registro de fauna" : "Novo registro de fauna",
      fields,
      record: { ...existing, aquario_id: aquariumId },
      onOpen: modalRoot => {
        const quantity = modalRoot.querySelector('[name="quantidade"]');
        const unit = modalRoot.querySelector('[name="custo_unitario"]');
        const total = modalRoot.querySelector('[name="custo_total"]');
        let totalManuallyEdited = existing
          ? Math.abs(Number(existing.custo_total || 0) - Number(existing.quantidade || 0) * Number(existing.custo_unitario || 0)) > 0.009
          : false;
        const calculate = () => {
          if (!totalManuallyEdited && unit.value !== "") {
            total.value = (Number(quantity.value || 0) * Number(unit.value || 0)).toFixed(2);
          }
        };
        quantity.addEventListener("input", calculate);
        unit.addEventListener("input", () => {
          totalManuallyEdited = false;
          calculate();
        });
        total.addEventListener("input", () => { totalManuallyEdited = true; });
        const imageField = document.createElement("div");
        imageField.className = "field field-wide";
        imageField.innerHTML = `<label for="fauna-photo-file">Foto (opcional)</label>
          <input id="fauna-photo-file" type="file" accept="image/jpeg,image/png,image/webp">
          <small class="muted">${existing?.storage_path ? "Selecione outra foto para substituir a atual." : "JPG, PNG ou WEBP; até 5 MB."}</small>`;
        modalRoot.querySelector(".formgrid").append(imageField);
        attachImagePreview(imageField.querySelector('input[type="file"]'));
      },
      onSave: async (values, record, modalRoot) => {
        const quantity = Number(values.quantidade);
        const total = Number(values.custo_total ?? 0);
        const enteredUnitCost = values.custo_unitario !== null;
        let unit = enteredUnitCost ? Number(values.custo_unitario) : 0;
        if (!enteredUnitCost && values.custo_total !== null) unit = Number((total / quantity).toFixed(2));
        const calculatedTotal = values.custo_total !== null ? total : Number((quantity * unit).toFixed(2));
        const data = {
          ...values,
          quantidade: quantity,
          custo_unitario: unit,
          custo_total: calculatedTotal,
          foto_url: record.foto_url || null,
          storage_path: record.storage_path || null
        };
        const file = modalRoot.querySelector("#fauna-photo-file").files[0];
        let uploadedPath;
        if (file) {
          const uploaded = await uploadMedia(file, "fauna");
          uploadedPath = uploaded.path;
          data.foto_url = "";
          data.storage_path = uploaded.path;
        }
        const result = record.id
          ? await supabase.from("fauna").update(data).eq("id", record.id)
          : await supabase.from("fauna").insert(data);
        if (result.error) {
          if (uploadedPath) await deleteMedia(uploadedPath);
          throw result.error;
        }
        if (uploadedPath && record.storage_path) await deleteMedia(record.storage_path);
        modalRoot.remove();
        toast("Registro de fauna salvo.");
        await reload();
      }
    });
  };

  const openTransfer = async row => {
    const options = aquariums.filter(aquarium => aquarium.id !== row.aquario_id);
    if (!options.length) return toast("Cadastre outro aquário antes de transferir a fauna.");
    await formModal({
      title: `Transferir ${row.nome_popular}`,
      fields: [
        { name: "aquario_id", label: "Aquário de destino", type: "search-select", required: true, placeholder: "Pesquise o aquário", options:
          options.map(aquarium => ({ value: aquarium.id, label: aquarium.nome })) },
        { name: "quantidade", label: "Quantidade a transferir", type: "number", min: 1, max: row.quantidade, step: 1, required: true, value: row.quantidade }
      ],
      onSave: async (values, _record, modalRoot) => {
        const { error } = await supabase.rpc("transferir_fauna_tanque", {
          p_fauna_id: row.id,
          p_aquario_destino_id: values.aquario_id,
          p_quantidade_transferir: Number(values.quantidade)
        });
        if (error) throw error;
        modalRoot.remove();
        toast("Fauna transferida.");
        await reload();
      }
    });
  };

  const openDischarge = async row => {
    await formModal({
      title: `Registrar baixa — ${row.nome_popular}`,
      fields: [
        { name: "quantidade", label: `Quantidade (disponível: ${row.quantidade})`, type: "number", min: 1, max: row.quantidade, step: 1, required: true, value: row.quantidade },
        { name: "status", label: "Motivo", type: "select", required: true, options: [
          { value: "morto", label: "Morte" }, { value: "doado", label: "Doado" }, { value: "vendido", label: "Vendido" }
        ] },
        { name: "data_saida", label: "Data da saída", type: "date", required: true, value: localDate() },
        { name: "motivo_saida", label: "Observação", type: "textarea", rows: 3, fullWidth: true }
      ],
      onSave: async (values, _record, modalRoot) => {
        const { error } = await supabase.rpc("registrar_baixa_fauna", {
          p_fauna_id: row.id,
          p_quantidade_baixa: Number(values.quantidade),
          p_novo_status: values.status,
          p_data_saida: values.data_saida,
          p_motivo: values.motivo_saida
        });
        if (error) throw error;
        modalRoot.remove();
        toast("Baixa registrada.");
        await reload();
      }
    });
  };

  const reload = async () => {
    const { data, error } = await supabase.from("fauna").select("*").order("created_at", { ascending: false });
    if (error) throw error;
    rows = data || [];
    await draw();
  };

  const deleteFauna = async row => {
    if (!confirm(`Excluir ${row.nome_popular} e seu histórico de movimentações?`)) return;
    await run(async () => {
      const { error } = await supabase.from("fauna").delete().eq("id", row.id);
      if (error) throw error;
      if (row.storage_path) await deleteMedia(row.storage_path);
      toast("Registro excluído.");
      await reload();
    });
  };

  root.querySelector("#fauna-add").onclick = () => run(() => openForm());
  root.querySelector("#fauna-search").oninput = () => draw();
  root.querySelector("#fauna-status").onchange = () => draw();
  aquariumFilter.onchange = () => {
    setAquariumContext(aquariumFilter.value);
    draw();
  };
  root.querySelector("#fauna-rows").addEventListener("click", event => {
    const edit = event.target.closest("[data-edit]");
    const transfer = event.target.closest("[data-transfer]");
    const discharge = event.target.closest("[data-discharge]");
    const remove = event.target.closest("[data-delete]");
    const rowId = edit?.dataset.edit || transfer?.dataset.transfer || discharge?.dataset.discharge || remove?.dataset.delete;
    const row = rows.find(item => item.id === rowId);
    if (edit) run(() => openForm(row));
    if (transfer) run(() => openTransfer(row));
    if (discharge) run(() => openDischarge(row));
    if (remove) run(() => deleteFauna(row));
  });

  await draw();
}

function aquariumResultToArray(result) {
  return Array.isArray(result) ? result : [];
}
