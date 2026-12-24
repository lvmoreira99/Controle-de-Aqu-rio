import { confirmAction } from "./confirm.js";
import { loadingCards, createPager } from "./cards.js";
import { supabase, BUCKET, deleteMedia, uploadMedia, signedMediaUrl } from "../supabaseClient.js";
import { modal, navigateToAquarium, run, state, toast } from "../app.js";
import { aquariumOptions, attachImagePreview, brl, dateBR, esc, fetchRows, fetchWaterParameters, formModal, localDate } from "./shared.js";
const statusLabels = { ativo: "Ativo", em_ciclagem: "Em ciclagem", desativado: "Desativado" };

function energiaAquario(items, allocations, aquariumId) {
  const itemById = new Map(items.map(item => [item.id, item]));
  return allocations.reduce((sum, allocation) => {
    const item = itemById.get(allocation.item_id);
    if (allocation.aquario_id !== aquariumId || !item?.catalogo_itens?.usa_energia) return sum;
    return sum + Number(item.potencia_watts || 0) * Number(item.horas_uso_dia || 0) * 30 / 1000;
  }, 0);
}

export async function renderAquarios() {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">CONTROLE DE AQUÁRIO</div><h1>Seus aquários</h1>
      <p class="muted">Visão geral dos tanques, parâmetros e consumo.</p></div>
      <button class="btn primary" id="aquarium-add"><i class="fa-solid fa-plus"></i> Novo aquário</button>
    </div>
    <div class="aquarium-toolbar">
      <input class="search" id="aquarium-search" type="search" placeholder="Buscar aquários...">
      <div class="layout-picker">
        <label for="aquarium-columns-input">Por linha</label>
        <div class="aquarium-columns-combobox">
          <select id="aquarium-columns" hidden>
          <option value="1">1 Bloco</option><option value="2">2 Blocos</option><option value="3">3 Blocos</option>
          </select>
          <div class="aquarium-columns-control">
            <input id="aquarium-columns-input" type="text" role="combobox" aria-label="Aquários por linha"
              aria-autocomplete="list" aria-expanded="false" aria-controls="aquarium-columns-options" autocomplete="off">
            <button type="button" class="aquarium-columns-toggle" aria-label="Mostrar opções de aquários por linha" tabindex="-1"></button>
          </div>
          <div class="aquarium-columns-popup" hidden>
            <div id="aquarium-columns-options" role="listbox" aria-label="Aquários por linha">
              <button type="button" role="option" tabindex="-1" id="aquarium-columns-option-1" data-columns="1">1 Bloco</button>
              <button type="button" role="option" tabindex="-1" id="aquarium-columns-option-2" data-columns="2">2 Blocos</button>
              <button type="button" role="option" tabindex="-1" id="aquarium-columns-option-3" data-columns="3">3 Blocos</button>
            </div>
            <div class="aquarium-columns-empty" role="status" hidden>Nenhuma opção encontrada.</div>
          </div>
        </div>
      </div>
    </div>
    <section class="aquarium-grid" id="aquarium-grid" aria-live="polite">${loadingCards("aquarios")}</section>
    <nav class="pager" aria-label="Paginação" hidden></nav><div class="currents" aria-hidden="true"></div>`;

  const grid = root.querySelector("#aquarium-grid");
  const search = root.querySelector("#aquarium-search");
  const columnPicker = root.querySelector("#aquarium-columns");
  let aquariums = [];
  let summaries = new Map();
  let catalog = [];
  let parameterLabels = new Map();
  const savedColumns = localStorage.getItem("aquarium-grid-columns");
  columnPicker.value = ["1", "2", "3"].includes(savedColumns) ? savedColumns : "3";
  grid.dataset.columns = columnPicker.value;
  const columnCombo = root.querySelector(".aquarium-columns-combobox");
  const columnInput = root.querySelector("#aquarium-columns-input");
  const columnPopup = root.querySelector(".aquarium-columns-popup");
  const columnList = root.querySelector("#aquarium-columns-options");
  const columnEmpty = root.querySelector(".aquarium-columns-empty");
  const columnToggle = root.querySelector(".aquarium-columns-toggle");
  const columnOptions = [...columnList.querySelectorAll("[data-columns]")];
  let visibleColumnOptions = columnOptions;
  let activeColumn = -1;
  const columnLabel = () => `${columnPicker.value} ${columnPicker.value === "1" ? "Bloco" : "Blocos"}`;
  const closeColumns = () => {
    columnPopup.hidden = true;
    columnInput.value = columnLabel();
    columnInput.setAttribute("aria-expanded", "false");
    columnInput.removeAttribute("aria-activedescendant");
    activeColumn = -1;
  };
  const showColumns = query => {
    const term = query.trim().toLocaleLowerCase("pt-BR");
    visibleColumnOptions = columnOptions.filter(option => {
      const matches = option.textContent.toLocaleLowerCase("pt-BR").includes(term);
      option.hidden = !matches;
      option.classList.remove("is-active");
      option.setAttribute("aria-selected", String(option.dataset.columns === columnPicker.value));
      return matches;
    });
    activeColumn = -1;
    columnEmpty.hidden = visibleColumnOptions.length > 0;
    columnPopup.hidden = false;
    columnInput.setAttribute("aria-expanded", "true");
    columnInput.removeAttribute("aria-activedescendant");
  };
  const chooseColumns = option => {
    const changed = columnPicker.value !== option.dataset.columns;
    columnPicker.value = option.dataset.columns;
    if (changed) columnPicker.dispatchEvent(new Event("change", { bubbles: true }));
    columnInput.focus();
    closeColumns();
  };
  columnInput.value = columnLabel();
  columnInput.addEventListener("focus", () => {
    showColumns("");
    columnInput.select();
  });
  columnInput.addEventListener("click", () => {
    if (columnPopup.hidden) showColumns("");
  });
  columnInput.addEventListener("input", () => showColumns(columnInput.value));
  columnInput.addEventListener("keydown", event => {
    if (event.key === "Escape" && !columnPopup.hidden) {
      event.preventDefault();
      event.stopPropagation();
      closeColumns();
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      if (columnPopup.hidden) showColumns("");
      if (!visibleColumnOptions.length) return;
      activeColumn = event.key === "ArrowDown"
        ? Math.min(activeColumn + 1, visibleColumnOptions.length - 1)
        : activeColumn < 0 ? visibleColumnOptions.length - 1 : Math.max(activeColumn - 1, 0);
      columnOptions.forEach(option => option.classList.remove("is-active"));
      const option = visibleColumnOptions[activeColumn];
      option.classList.add("is-active");
      columnInput.setAttribute("aria-activedescendant", option.id);
      option.scrollIntoView({ block: "nearest" });
    } else if (event.key === "Enter" && !columnPopup.hidden) {
      event.preventDefault();
      if (activeColumn >= 0) chooseColumns(visibleColumnOptions[activeColumn]);
    } else if (event.key === "Tab") {
      closeColumns();
    }
  });
  columnToggle.addEventListener("click", () => {
    if (columnPopup.hidden) {
      columnInput.focus();
      showColumns("");
    } else {
      columnInput.focus();
      closeColumns();
    }
  });
  columnList.addEventListener("mousedown", event => event.preventDefault());
  columnList.addEventListener("click", event => {
    const option = event.target.closest("[data-columns]");
    if (option) chooseColumns(option);
  });
  columnCombo.addEventListener("focusout", () => {
    window.setTimeout(() => {
      if (!columnCombo.contains(document.activeElement)) closeColumns();
    }, 0);
  });

  const load = async () => {
    const [aquariumsResult, faunaResult, measurementResult, itemsResult, allocationsResult, settingsResult, costsResult, parameters] = await Promise.all([
      supabase.from("aquarios").select("*").order("nome", { ascending: true }),
      supabase.from("fauna_saldos").select("aquario_id,quantidade"),
      supabase.from("parametros_agua").select("*").order("data_hora", { ascending: false }),
      supabase.from("itens").select("*,catalogo_itens(usa_energia)"),
      supabase.from("itens_energia_aquarios").select("item_id,posicao,aquario_id"),
      supabase.from("user_settings").select("tarifa_kwh").eq("user_id", state.user.id).maybeSingle(),
      supabase.from("custos_manutencao").select("aquario_id,valor"),
      fetchWaterParameters()
    ]);
    for (const result of [aquariumsResult, faunaResult, measurementResult, itemsResult, allocationsResult, settingsResult, costsResult]) {
      if (result.error) throw result.error;
    }

    aquariums = aquariumsResult.data || [];
    catalog = parameters;
    parameterLabels = new Map(catalog.map(parameter => [parameter.chave, parameter.nome]));
    const latestMeasurements = new Map();
    for (const measurement of measurementResult.data || []) {
      if (!latestMeasurements.has(measurement.aquario_id)) latestMeasurements.set(measurement.aquario_id, measurement);
    }
    const tariff = Number(settingsResult.data?.tarifa_kwh ?? 0.9);
    summaries = new Map(aquariums.map(aquarium => {
      const activeFauna = (faunaResult.data || []).filter(row => row.aquario_id === aquarium.id)
        .reduce((sum, row) => sum + Number(row.quantidade), 0);
      const energyKwh = energiaAquario(itemsResult.data || [], allocationsResult.data || [], aquarium.id);
      const maintenance = (costsResult.data || []).filter(cost => cost.aquario_id === aquarium.id)
        .reduce((sum, cost) => sum + Number(cost.valor || 0), 0);
      return [aquarium.id, {
        activeFauna,
        measurement: latestMeasurements.get(aquarium.id),
        energyKwh,
        energyCost: energyKwh * tariff,
        maintenance
      }];
    }));

    await draw();
  };

  const paginate = createPager(root.querySelector(".pager"), () => draw().catch(error => toast(error.message)));
  const draw = async () => {
    grid.dataset.columns = columnPicker.value;
    const needle = search.value.trim().toLocaleLowerCase("pt-BR");
    const visible = paginate(aquariums.filter(aquarium =>
      `${aquarium.nome} ${aquarium.categoria_agua} ${aquarium.tipo_filtragem} ${aquarium.status}`.toLocaleLowerCase("pt-BR").includes(needle)
    ), needle);
    if (!visible.length) {
      grid.innerHTML = `<p class="empty">${aquariums.length ? "Nenhum aquário corresponde à busca." : "Nenhum aquário cadastrado."}</p>`;
      return;
    }

    grid.innerHTML = visible.map(aquarium => {
      const summary = summaries.get(aquarium.id);
      return `<article class="card aquarium-card" data-aquarium-id="${esc(aquarium.id)}">
        <button type="button" class="aquarium-detail-trigger" data-detail="${esc(aquarium.id)}" aria-label="Ver detalhes de ${esc(aquarium.nome)}"></button>
        <div class="aquarium-cover">
          <img data-cover="${esc(aquarium.id)}" alt="" loading="lazy" hidden>
          <div class="cover-placeholder"><i class="fa-solid fa-fish-fins"></i></div>
          <div class="aquarium-header-actions">
            <span class="badge aquarium-status status-${esc(aquarium.status)}">${esc(statusLabels[aquarium.status] || aquarium.status)}</span>
            <div class="aquarium-icon-buttons">
              <button type="button" class="icon-btn" data-edit="${esc(aquarium.id)}" aria-label="Editar ${esc(aquarium.nome)}" title="Editar"><span class="aquarium-icon aquarium-icon-edit" aria-hidden="true"></span></button>
              <button type="button" class="icon-btn danger" data-delete="${esc(aquarium.id)}" aria-label="Excluir ${esc(aquarium.nome)}" title="Excluir"><span class="aquarium-icon aquarium-icon-delete" aria-hidden="true"></span></button>
            </div>
          </div>
        </div>
        <div class="aquarium-card-body">
          <div class="aquarium-title"><h2>${esc(aquarium.nome)}</h2><span class="badge">${aquarium.categoria_agua === "doce" ? "Doce" : "Salgado"}</span></div>
          <p class="muted">${Number(aquarium.comprimento_cm)} × ${Number(aquarium.largura_cm)} × ${Number(aquarium.altura_cm)} cm · ${Number(aquarium.litragem_bruta || 0).toLocaleString("pt-BR")} L</p>
          <p class="muted">Filtragem: ${esc(aquarium.tipo_filtragem)} · Montado em ${dateBR(aquarium.data_montagem)}</p>
          <div class="aquarium-metrics">
            <div><small>Fauna ativa</small><strong>${summary.activeFauna}</strong></div>
            <div><small>${esc(parameterLabels.get("ph"))} / ${esc(parameterLabels.get("temperatura"))}</small><strong>${summary.measurement?.ph ?? "—"} / ${summary.measurement?.temperatura ?? "—"}</strong></div>
            <div><small>Energia/mês</small><strong>${brl(summary.energyCost)}</strong><small>${summary.energyKwh.toFixed(2)} kWh</small></div>
          </div>
        </div>
      </article>`;
    }).join("");

    await Promise.all(visible.map(async aquarium => {
      if (!aquarium.foto_capa_path) return;
      const image = grid.querySelector(`[data-cover="${CSS.escape(aquarium.id)}"]`);
      try {
        image.src = await signedMediaUrl(aquarium.foto_capa_path);
        image.hidden = false;
        image.nextElementSibling.hidden = true;
      } catch (error) {
        console.error("Falha ao carregar foto de capa:", error);
      }
    }));
  };

  const formFields = [
    { name: "nome", label: "Nome do aquário", required: true },
    { name: "categoria_agua", label: "Tipo de água", type: "select", required: true, value: "doce", options: [
      { value: "doce", label: "Doce" }, { value: "marinho", label: "Salgado" }
    ] },
    { name: "comprimento_cm", label: "Comprimento", shortLabel: "Comp.", placeholder: "cm", type: "number", step: "0.01", min: 0.01, required: true },
    { name: "largura_cm", label: "Largura", shortLabel: "Larg.", placeholder: "cm", type: "number", step: "0.01", min: 0.01, required: true },
    { name: "altura_cm", label: "Altura", shortLabel: "Alt.", placeholder: "cm", type: "number", step: "0.01", min: 0.01, required: true },
    { name: "tipo_filtragem", label: "Tipo de filtragem", type: "select", required: true, value: "Sump", options: [
      { value: "Canister", label: "Canister" }, { value: "Hang-On", label: "Hang-On" }, { value: "Sump", label: "Sump" }
    ] },
    { name: "data_montagem", label: "Data da montagem", type: "date", required: true, value: localDate() },
    { name: "custo_aquisicao", label: "Custo de aquisição (R$)", type: "number", min: 0, step: "0.01", value: 0 },
    { name: "status", label: "Status", type: "select", value: "ativo", options: [
      { value: "ativo", label: "Ativo" }, { value: "em_ciclagem", label: "Em ciclagem" }, { value: "desativado", label: "Desativado" }
    ] },
    { name: "observacoes", label: "Observações", type: "textarea", rows: 6, fullWidth: true }
  ];

  const openAquariumForm = async aquarium => {
    const record = aquarium ? {
      ...aquarium,
      categoria_agua: aquarium.categoria_agua === "doce" ? "doce" : "marinho"
    } : { data_montagem: localDate(), categoria_agua: "doce", tipo_filtragem: "Sump", status: "ativo" };
    await formModal({
      title: record.id ? "Editar aquário" : "Novo aquário",
      fields: formFields,
      record,
      onOpen: modalRoot => {
        const gridRoot = modalRoot.querySelector(".formgrid");
        const dimensionFields = ["comprimento_cm", "largura_cm", "altura_cm"].map(name =>
          gridRoot.querySelector(`[name="${name}"]`).closest(".field")
        );
        const dimensions = document.createElement("div");
        dimensions.className = "dimension-grid field-wide";
        gridRoot.insertBefore(dimensions, dimensionFields[0]);
        dimensionFields.forEach(field => dimensions.append(field));

        const fileField = document.createElement("div");
        fileField.className = "field field-wide";
        fileField.innerHTML = `<label for="aquarium-cover-file">Foto de capa</label>
          <input id="aquarium-cover-file" type="file" accept="image/jpeg,image/png,image/webp">
          <small class="muted">${record.foto_capa_path ? "Selecione outra imagem para substituir a atual." : "JPG, PNG ou WEBP; até 5 MB."}</small>`;
        gridRoot.append(fileField);
        attachImagePreview(fileField.querySelector('input[type="file"]'));
      },
      onSave: async (values, original, modalRoot) => {
        const data = { ...values };
        if (aquarium?.categoria_agua === "salobro" && data.categoria_agua === "marinho") {
          data.categoria_agua = "salobro";
        }
        data.tipo = aquarium && data.categoria_agua === aquarium.categoria_agua
          ? aquarium.tipo
          : (data.categoria_agua === "doce" ? "doce_comunitario" : "marinho_fish_only");
        data.foto_capa_url = original.foto_capa_url || null;
        data.foto_capa_path = original.foto_capa_path || null;
        const file = modalRoot.querySelector("#aquarium-cover-file").files[0];
        let uploadedPath;
        if (file) {
          const uploaded = await uploadMedia(file, "aquarios");
          uploadedPath = uploaded.path;
          data.foto_capa_path = uploaded.path;
          data.foto_capa_url = null;
        }

        const result = original.id
          ? await supabase.from("aquarios").update(data).eq("id", original.id)
          : await supabase.from("aquarios").insert(data);
        if (result.error) {
          if (uploadedPath) await deleteMedia(uploadedPath);
          throw result.error;
        }
        if (uploadedPath && original.foto_capa_path) await deleteMedia(original.foto_capa_path);
        modalRoot.remove();
        toast("Aquário salvo.");
        if (!original.id) window.mobilePush?.created("aquarios");
        await load();
      }
    });
  };

  const openGallery = async aquarium => {
    const photos = await fetchRows("aquario_galeria", "data_foto", false);
    const rows = photos.filter(photo => photo.aquario_id === aquarium.id);
    const body = `<div class="gallery-toolbar"><span class="muted">Fotos organizadas por data.</span>
        <button class="btn primary" id="gallery-add"><i class="fa-solid fa-camera"></i> Adicionar foto</button></div>
      <div class="photo-grid">${rows.map(photo => `<article class="photo-card">
        <button class="photo-preview" data-photo="${esc(photo.id)}" aria-label="Ampliar foto">
          <img data-photo-url="${esc(photo.id)}" alt="${esc(photo.titulo || aquarium.nome)}" loading="lazy">
        </button>
        <div><strong>${esc(photo.titulo || "Registro de evolução")}</strong><p>${esc(photo.descricao || "")}</p>
          <small>${dateBR(photo.data_foto)}</small>
          <button class="btn danger" data-photo-delete="${esc(photo.id)}">Excluir foto</button></div></article>`).join("")}
        ${rows.length ? "" : `<p class="empty">Ainda não há fotos de evolução.</p>`}
      </div>`;
    const galleryModal = modal(`Galeria — ${aquarium.nome}`, body);
    await Promise.all(rows.map(async photo => {
      const image = galleryModal.querySelector(`[data-photo-url="${CSS.escape(photo.id)}"]`);
      image.src = await signedMediaUrl(photo.storage_path);
    }));
    galleryModal.querySelector("#gallery-add").onclick = () => openPhotoForm(aquarium, galleryModal);
    galleryModal.querySelectorAll("[data-photo]").forEach(button => button.onclick = () => {
      const photo = rows.find(row => row.id === button.dataset.photo);
      const image = galleryModal.querySelector(`[data-photo-url="${CSS.escape(photo.id)}"]`);
      modal(`Foto — ${dateBR(photo.data_foto)}`, `<img class="lightbox-image" src="${esc(image.src)}" alt="${esc(photo.titulo || aquarium.nome)}"><p>${esc(photo.descricao || "")}</p>`);
    });
    galleryModal.querySelectorAll("[data-photo-delete]").forEach(button => button.onclick = async () => {
      if (!await confirmAction("Excluir esta foto da galeria?")) return;
      const photo = rows.find(row => row.id === button.dataset.photoDelete);
      await run(async () => {
        const { error } = await supabase.from("aquario_galeria").delete().eq("id", photo.id);
        if (error) throw error;
        await deleteMedia(photo.storage_path);
        galleryModal.remove();
        await openGallery(aquarium);
        toast("Foto excluída.");
      });
    });
  };

  const openPhotoForm = async (aquarium, parentModal) => {
    await formModal({
      title: "Adicionar foto de evolução",
      fields: [
        { name: "titulo", label: "Título" },
        { name: "data_foto", label: "Data da foto", type: "date", required: true, value: localDate() },
        { name: "descricao", label: "Legenda", type: "textarea", rows: 3, fullWidth: true }
      ],
      onOpen: modalRoot => {
        const fileField = document.createElement("div");
        fileField.className = "field field-wide";
        fileField.innerHTML = `<label for="gallery-photo-file">Imagem</label><input id="gallery-photo-file" type="file" accept="image/jpeg,image/png,image/webp" required>`;
        modalRoot.querySelector(".formgrid").prepend(fileField);
        attachImagePreview(fileField.querySelector('input[type="file"]'));
      },
      onSave: async (values, _record, modalRoot) => {
        const file = modalRoot.querySelector("#gallery-photo-file").files[0];
        if (!file) throw new Error("Selecione uma imagem para continuar.");
        const uploaded = await uploadMedia(file, "galeria");
        const { error } = await supabase.from("aquario_galeria").insert({
          aquario_id: aquarium.id,
          foto_url: "",
          storage_path: uploaded.path,
          titulo: values.titulo,
          descricao: values.descricao,
          data_foto: values.data_foto
        });
        if (error) {
          await deleteMedia(uploaded.path);
          throw error;
        }
        parentModal.remove();
        modalRoot.remove();
        toast("Foto adicionada à galeria.");
        await openGallery(aquarium);
      }
    });
  };

  const openRanges = async aquarium => {
    const parameterOrder = new Map(catalog.map((parameter, index) => [parameter.chave, index]));
    const rows = (await fetchRows("faixas_ideais_parametros", null))
      .filter(range => range.aquario_id === aquarium.id)
      .sort((a, b) => parameterOrder.get(a.parametro_chave) - parameterOrder.get(b.parametro_chave));
    const body = `<div class="range-header"><p class="muted">Defina os limites usados para os alertas deste aquário.</p>
      <button class="btn primary" id="range-add"><i class="fa-solid fa-plus"></i> Nova faixa</button></div>
      <div class="tablewrap"><table><thead><tr><th>Parâmetro</th><th>Mínimo</th><th>Máximo</th><th>Ações</th></tr></thead><tbody>
      ${rows.map(range => `<tr><td>${esc(parameterLabels.get(range.parametro_chave))}</td>
        <td>${esc(range.valor_min)}</td><td>${esc(range.valor_max)}</td><td>
        <button class="btn" data-range-edit="${esc(range.id)}">Editar</button>
        <button class="btn danger" data-range-delete="${esc(range.id)}">Excluir</button></td></tr>`).join("")}
      ${rows.length ? "" : `<tr><td colspan="4" class="empty">Nenhuma faixa ideal definida.</td></tr>`}
      </tbody></table></div>`;
    const rangeModal = modal(`Faixas ideais — ${aquarium.nome}`, body);
    rangeModal.querySelector("#range-add").onclick = () => openRangeForm(aquarium, null, rangeModal);
    rangeModal.querySelectorAll("[data-range-edit]").forEach(button => button.onclick = () =>
      openRangeForm(aquarium, rows.find(row => row.id === button.dataset.rangeEdit), rangeModal));
    rangeModal.querySelectorAll("[data-range-delete]").forEach(button => button.onclick = async () => {
      if (!await confirmAction("Excluir esta faixa ideal?")) return;
      await run(async () => {
        const { error } = await supabase.from("faixas_ideais_parametros").delete().eq("id", button.dataset.rangeDelete);
        if (error) throw error;
        rangeModal.remove();
        await openRanges(aquarium);
      });
    });
  };

  const openRangeForm = async (aquarium, range, parentModal) => {
    const existing = (await fetchRows("faixas_ideais_parametros", null))
      .filter(item => item.aquario_id === aquarium.id)
      .map(item => item.parametro_chave);
    const fields = [
      { name: "parametro_chave", label: "Parâmetro", type: "select", required: true, value: range?.parametro_chave || "", placeholder: "Selecione...", options:
        catalog.map(parameter => ({ value: parameter.chave, label: parameter.nome }))
          .filter(option => !existing.includes(option.value) || option.value === range?.parametro_chave) },
      { name: "valor_min", label: "Valor mínimo", type: "number", step: "0.001", required: true },
      { name: "valor_max", label: "Valor máximo", type: "number", step: "0.001", required: true },
      { name: "ativo", label: "Usar para alertas", type: "checkbox", value: true }
    ];
    await formModal({
      title: range ? "Editar faixa ideal" : "Nova faixa ideal",
      fields,
      record: range || {},
      onSave: async (values, _record, modalRoot) => {
        if (Number(values.valor_max) < Number(values.valor_min)) throw new Error("O valor máximo precisa ser igual ou maior que o mínimo.");
        const result = range
          ? await supabase.from("faixas_ideais_parametros").update(values).eq("id", range.id)
          : await supabase.from("faixas_ideais_parametros").insert({ ...values, aquario_id: aquarium.id });
        if (result.error) throw result.error;
        modalRoot.remove();
        parentModal.remove();
        toast("Faixa ideal salva.");
        await openRanges(aquarium);
      }
    });
  };

  const openDetails = async aquarium => {
    const [items, allocations, expenses, settings] = await Promise.all([
      supabase.from("itens").select("*,catalogo_itens(usa_energia)"),
      supabase.from("itens_energia_aquarios").select("item_id,posicao,aquario_id").eq("aquario_id", aquarium.id),
      supabase.from("custos_manutencao").select("valor").eq("aquario_id", aquarium.id),
      supabase.from("user_settings").select("tarifa_kwh").eq("user_id", state.user.id).single()
    ]);
    if (items.error) throw items.error;
    if (allocations.error) throw allocations.error;
    if (expenses.error) throw expenses.error;
    if (settings.error) throw settings.error;
    const energyKwh = energiaAquario(items.data || [], allocations.data || [], aquarium.id);
    const monthlyCost = energyKwh * Number(settings.data.tarifa_kwh);
    const coverUrl = aquarium.foto_capa_path ? await signedMediaUrl(aquarium.foto_capa_path) : "";
    const details = modal(aquarium.nome, `<div class="aquarium-detail">
      ${coverUrl ? `<img class="detail-cover" src="${esc(coverUrl)}" alt="${esc(aquarium.nome)}">` : ""}
      <div class="detail-stat-grid">
        <div><i class="fa-solid fa-droplet" aria-hidden="true"></i><span><small>Tipo de água</small><strong>${aquarium.categoria_agua === "doce" ? "Doce" : "Salgado"}</strong></span></div>
        <div><i class="fa-solid fa-ruler-combined" aria-hidden="true"></i><span><small>Dimensões</small><strong>${esc(aquarium.comprimento_cm)} × ${esc(aquarium.largura_cm)} × ${esc(aquarium.altura_cm)} cm</strong></span></div>
        <div><i class="fa-solid fa-bucket" aria-hidden="true"></i><span><small>Litragem bruta</small><strong>${Number(aquarium.litragem_bruta || 0).toLocaleString("pt-BR")} L</strong></span></div>
        <div><i class="fa-solid fa-wallet" aria-hidden="true"></i><span><small>Custo de aquisição</small><strong>${brl(aquarium.custo_aquisicao)}</strong></span></div>
        <div><i class="fa-solid fa-filter" aria-hidden="true"></i><span><small>Filtragem</small><strong>${esc(aquarium.tipo_filtragem)}</strong></span></div>
        <div><i class="fa-solid fa-bolt" aria-hidden="true"></i><span><small>Energia estimada</small><strong>${brl(monthlyCost)} / mês</strong></span></div>
        <div><i class="fa-solid fa-calendar" aria-hidden="true"></i><span><small>Montagem</small><strong>${dateBR(aquarium.data_montagem)}</strong></span></div>
      </div>
      <div class="detail-observations"><small><i class="fa-regular fa-note-sticky" aria-hidden="true"></i> Observações</small><p>${esc(aquarium.observacoes || "Sem observações.")}</p></div>
      <nav class="detail-actions" aria-label="Ações do aquário">
        <button class="btn" id="details-gallery"><i class="fa-solid fa-camera" aria-hidden="true"></i> Galeria</button>
        <button class="btn" id="details-ranges"><i class="fa-solid fa-sliders" aria-hidden="true"></i> Faixas ideais</button>
        <button class="btn" data-tab-link="fauna"><i class="fa-solid fa-fish" aria-hidden="true"></i> Fauna</button>
        <button class="btn" data-tab-link="itens"><i class="fa-solid fa-box" aria-hidden="true"></i> Itens</button>
        <button class="btn" data-tab-link="parametros"><i class="fa-solid fa-chart-column" aria-hidden="true"></i> Parâmetros</button>
      </nav>
    </div>`);
    details.classList.add("aquarium-details-modal");
    details.querySelector(".modalhead h2").insertAdjacentHTML("beforeend",
      ` <span class="badge detail-status status-${esc(aquarium.status)}">${esc(statusLabels[aquarium.status] || aquarium.status)}</span>`);
    details.querySelector("#details-gallery").onclick = () => run(() => openGallery(aquarium));
    details.querySelector("#details-ranges").onclick = () => run(() => openRanges(aquarium));
    details.querySelectorAll("[data-tab-link]").forEach(button => button.onclick = () => {
      details.remove();
      navigateToAquarium(button.dataset.tabLink, aquarium.id);
    });
  };

  const removeAquarium = async aquarium => {
    const others = (await aquariumOptions()).filter(item => item.id !== aquarium.id);
    const body = `<p>Escolha o que fazer com os registros vinculados a <strong>${esc(aquarium.nome)}</strong>.</p>
      <label class="choice-card"><input type="radio" name="delete-mode" value="migrate" ${others.length ? "" : "disabled"}>
        <span><strong>Migrar fauna e itens</strong><small>Os demais registros do aquário — medições, faixas, fotos, rotinas e despesas — serão excluídos.</small></span></label>
      <div class="field" id="destination-field" hidden><label for="aquarium-destination">Aquário de destino</label>
        <select id="aquarium-destination" required><option value="">Selecione um destino</option>
        ${others.map(item => `<option value="${esc(item.id)}">${esc(item.nome)}</option>`).join("")}</select></div>
      <label class="choice-card"><input type="radio" name="delete-mode" value="delete" ${others.length ? "" : "checked"}>
        <span><strong>Excluir registros do aquário</strong><small>A fauna e os demais dados do aquário serão excluídos; as compras de itens serão preservadas e desvinculadas.</small></span></label>
      ${others.length ? "" : `<p class="notice">Não há outro aquário para receber os vínculos. As compras de itens serão preservadas sem aquário.</p>`}
      <div class="form-actions"><button class="btn" data-close>Cancelar</button><button class="btn danger" id="confirm-aquarium-delete">Continuar</button></div>`;
    const container = modal(`Excluir ${aquarium.nome}`, body);
    const destinationField = container.querySelector("#destination-field");
    const destination = container.querySelector("#aquarium-destination");
    container.querySelectorAll('[name="delete-mode"]').forEach(radio => radio.onchange = () => {
      destinationField.hidden = radio.value !== "migrate" || !radio.checked;
      destination.required = radio.value === "migrate" && radio.checked;
    });
    container.querySelector("#confirm-aquarium-delete").onclick = async () => {
      const mode = container.querySelector('[name="delete-mode"]:checked')?.value;
      if (!mode) return toast("Escolha uma opção antes de continuar.");
      const destinationId = mode === "migrate" ? destination.value : null;
      if (mode === "migrate" && !destinationId) return toast("Selecione um aquário de destino.");
      const warning = mode === "migrate"
        ? `Migrar fauna e itens para ${destination.options[destination.selectedIndex].text} e apagar os demais dados de ${aquarium.nome}?`
        : `Excluir permanentemente ${aquarium.nome}, sua fauna e os demais dados associados? As compras de itens serão preservadas e desvinculadas.`;
      if (!await confirmAction(warning)) return;

      const button = container.querySelector("#confirm-aquarium-delete");
      button.disabled = true;
      try {
        const paths = [];
        const faunaPaths = [];
        if (aquarium.foto_capa_path) paths.push(aquarium.foto_capa_path);
        const gallery = await supabase.from("aquario_galeria").select("storage_path").eq("aquario_id", aquarium.id);
        if (gallery.error) throw gallery.error;
        paths.push(...(gallery.data || []).map(photo => photo.storage_path).filter(Boolean));
        if (!destinationId) {
          const fauna = await supabase.from("fauna").select("storage_path").eq("aquario_id", aquarium.id);
          if (fauna.error) throw fauna.error;
          faunaPaths.push(...(fauna.data || []).map(row => row.storage_path).filter(Boolean));
        }

        const { error } = await supabase.rpc("excluir_aquario", {
          p_aquario_id: aquarium.id,
          p_destino_id: destinationId
        });
        if (error) throw error;
        container.remove();
        for (const path of new Set(faunaPaths)) {
          const references = await Promise.all([
            supabase.from("fauna_grupos").select("id").eq("storage_path", path).limit(1),
            supabase.from("fauna").select("id").eq("storage_path", path).limit(1)
          ]);
          for (const reference of references) if (reference.error) throw reference.error;
          if (references.every(reference => !reference.data.length)) paths.push(path);
        }
        if (paths.length) {
          const { error: storageError } = await supabase.storage.from(BUCKET).remove([...new Set(paths)]);
          if (storageError) {
            console.error("O aquário foi excluído, mas algumas imagens não puderam ser removidas:", storageError);
            toast("Aquário excluído; não foi possível limpar uma ou mais imagens do Storage.");
          } else {
            toast(mode === "migrate" ? "Fauna e itens migrados; aquário excluído." : "Aquário excluído; compras de itens preservadas.");
          }
        } else {
          toast(mode === "migrate" ? "Fauna e itens migrados; aquário excluído." : "Aquário excluído; compras de itens preservadas.");
        }
        await load();
      } catch (error) {
        console.error(error);
        toast(error.message || "Não foi possível excluir o aquário.");
        button.disabled = false;
      }
    };
  };

  grid.addEventListener("click", event => {
    const detailButton = event.target.closest("[data-detail]");
    const editButton = event.target.closest("[data-edit]");
    const deleteButton = event.target.closest("[data-delete]");

    if (editButton) {
      run(() => openAquariumForm(aquariums.find(row => row.id === editButton.dataset.edit)));
    } else if (deleteButton) {
      run(() => removeAquarium(aquariums.find(row => row.id === deleteButton.dataset.delete)));
    } else if (detailButton) {
      run(() => openDetails(aquariums.find(row => row.id === detailButton.dataset.detail)));
    }
  });
  root.querySelector("#aquarium-add").onclick = () => run(() => openAquariumForm());
  search.oninput = () => draw();
  columnPicker.onchange = () => {
    localStorage.setItem("aquarium-grid-columns", columnPicker.value);
    draw();
  };

  await run(load);
}
