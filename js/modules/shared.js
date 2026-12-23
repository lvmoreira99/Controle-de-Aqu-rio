import { confirmAction } from "./confirm.js";
import { supabase } from "../supabaseClient.js";
import { modal, run, state, toast } from "../app.js";

export const esc = value => String(value ?? "").replace(/[&<>"']/g, character => ({
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  '"': "&quot;",
  "'": "&#39;"
}[character]));

export function attachFilterToggle(button, panel) {
  const icon = button.querySelector("img");
  button.addEventListener("click", () => {
    panel.hidden = !panel.hidden;
    const expanded = !panel.hidden;
    const label = expanded ? "Ocultar filtros" : "Mostrar filtros";
    button.setAttribute("aria-expanded", String(expanded));
    button.setAttribute("aria-label", label);
    button.title = label;
    icon.src = expanded ? "./icons/filter-off.svg" : "./icons/filter.svg";
  });
}

export async function fetchWaterParameters() {
  const { data, error } = await supabase.from("catalogo_parametros_agua")
    .select("chave,nome,ordem,legado").order("ordem", { ascending: true });
  if (error) throw error;
  if (!data?.length) throw new Error("O catálogo de parâmetros está vazio.");
  return data;
}

export async function fetchCatalogOptions(table) {
  const { data, error } = await supabase.from(table).select("id,nome").order("nome", { ascending: true });
  if (error) throw error;
  return data || [];
}

let catalogSelectId = 0;

// Envolve o select com seletor pesquisável e botão "+" centralizado verticalmente
export function enhanceCatalogSelect(select, label) {
  const wrapper = document.createElement("div");
  wrapper.className = "catalog-select";
  select.replaceWith(wrapper);
  const picker = document.createElement("button");
  picker.type = "button";
  picker.className = "select-picker";
  picker.setAttribute("aria-haspopup", "listbox");
  picker.setAttribute("aria-expanded", "false");
  const panel = document.createElement("div");
  panel.className = "select-panel";
  panel.hidden = true;
  panel.innerHTML = `<input type="search" class="search" placeholder="Pesquisar..." aria-label="Pesquisar ${esc(label)}" autocomplete="off"><div class="select-options" role="listbox"></div>`;
  const button = document.createElement("button");
  button.type = "button";
  button.className = "btn catalog-add-button";
  button.textContent = "+";
  button.setAttribute("aria-label", `Gerenciar ${label}`);
  button.title = `Gerenciar ${label}`;
  wrapper.append(select, picker, panel, button);
  select.classList.add("select-native");
  select.tabIndex = -1;

  const search = panel.querySelector("input");
  const optionsBox = panel.querySelector(".select-options");
  const listId = `catalog-options-${++catalogSelectId}`;
  optionsBox.id = listId;
  picker.setAttribute("aria-controls", listId);
  search.setAttribute("role", "combobox");
  search.setAttribute("aria-autocomplete", "list");
  search.setAttribute("aria-controls", listId);
  search.setAttribute("aria-expanded", "false");
  let matches = [];
  let active = -1;
  const sync = () => {
    const option = select.selectedOptions[0];
    picker.textContent = option?.textContent || "Selecione";
    picker.classList.toggle("is-placeholder", !select.value);
  };
  const renderOptions = () => {
    const query = normalizeSuggestion(search.value);
    matches = [...select.options].filter(option => !option.disabled && normalizeSuggestion(option.textContent).includes(query));
    active = -1;
    search.removeAttribute("aria-activedescendant");
    optionsBox.innerHTML = matches.length
      ? matches.map((option, index) => `<button type="button" role="option" tabindex="-1" id="${listId}-${index}" data-value="${esc(option.value)}" aria-selected="${option.value === select.value}">${esc(option.textContent)}</button>`).join("")
      : `<div class="item-suggestions-empty">Nenhum resultado.</div>`;
  };
  const close = () => {
    panel.hidden = true;
    active = -1;
    picker.setAttribute("aria-expanded", "false");
    search.setAttribute("aria-expanded", "false");
    search.removeAttribute("aria-activedescendant");
  };
  const choose = value => {
    select.value = value;
    close();
    select.dispatchEvent(new Event("change", { bubbles: true }));
    picker.focus();
  };
  const open = () => {
    search.value = "";
    renderOptions();
    panel.hidden = false;
    picker.setAttribute("aria-expanded", "true");
    search.setAttribute("aria-expanded", "true");
    search.focus();
  };
  picker.addEventListener("click", () => (panel.hidden ? open() : close()));
  search.addEventListener("input", renderOptions);
  search.addEventListener("keydown", event => {
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      close();
      picker.focus();
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      if (!matches.length) return;
      active = event.key === "ArrowDown"
        ? Math.min(active + 1, matches.length - 1)
        : active < 0 ? matches.length - 1 : Math.max(active - 1, 0);
      optionsBox.querySelectorAll('[role="option"]').forEach((option, index) => {
        option.classList.toggle("is-active", index === active);
        if (index === active) option.scrollIntoView({ block: "nearest" });
      });
      search.setAttribute("aria-activedescendant", `${listId}-${active}`);
    } else if (event.key === "Enter") {
      event.preventDefault();
      event.stopPropagation();
      if (active >= 0) choose(matches[active].value);
    } else if (event.key === "Tab") {
      close();
    }
  });
  optionsBox.addEventListener("click", event => {
    const choice = event.target.closest("[data-value]");
    if (!choice) return;
    choose(choice.dataset.value);
  });
  document.addEventListener("click", event => { if (!wrapper.isConnected) return; if (!wrapper.contains(event.target)) close(); });

  // Mantém o rótulo sincronizado quando o código altera o valor ou as opções
  const descriptor = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, "value");
  Object.defineProperty(select, "value", {
    get() { return descriptor.get.call(this); },
    set(value) { descriptor.set.call(this, value); sync(); }
  });
  new MutationObserver(sync).observe(select, { childList: true });
  select.addEventListener("change", sync);
  sync();
  return button;
}

// Modal em lista com busca no topo e botão flutuante "+" para adicionar
export function openCatalogList({ title, subtitle, rows, onEdit, onAdd, onDelete }) {
  const dialog = modal(title, `<p class="muted catalog-subtitle">${esc(subtitle)}</p>
    <input type="search" class="search catalog-search" placeholder="Pesquisar..." aria-label="Pesquisar" autocomplete="off">
    <div class="catalog-manager-list"></div>
    <button class="btn primary catalog-fab" type="button" data-catalog-add aria-label="Adicionar novo" title="Adicionar novo">+</button>`);
  dialog.querySelector(".modal").classList.add("catalog-modal");
  const list = dialog.querySelector(".catalog-manager-list");
  const searchInput = dialog.querySelector(".catalog-search");
  const render = () => {
    const query = normalizeSuggestion(searchInput.value);
    const matches = rows.filter(row => normalizeSuggestion(`${row.label || row.nome} ${row.hint || ""}`).includes(query));
    list.innerHTML = matches.length
      ? matches.map(row => `<div class="catalog-row" data-id="${esc(row.id)}"><button type="button" class="catalog-row-main" data-action="edit"><span>${esc(row.label || row.nome)}${row.hint ? `<small>${esc(row.hint)}</small>` : ""}</span><i class="fa-solid fa-pen" aria-hidden="true"></i></button><button type="button" class="catalog-row-delete" data-action="delete" aria-label="Excluir ${esc(row.nome)}" title="Excluir"><i class="fa-solid fa-trash" aria-hidden="true"></i></button></div>`).join("")
      : `<p class="empty">Nenhum registro encontrado.</p>`;
  };
  searchInput.addEventListener("input", render);
  list.addEventListener("click", async event => {
    const control = event.target.closest("[data-action]");
    const row = rows.find(item => item.id === control?.closest("[data-id]")?.dataset.id);
    if (!row) return;
    if (control.dataset.action === "edit") return onEdit(row, dialog);
    if (!await confirmAction(`Excluir "${row.nome}"?`)) return;
    void run(async () => {
      await onDelete(row);
      rows.splice(rows.indexOf(row), 1);
      render();
      toast("Registro excluído.");
    }).catch(() => {});
  });
  dialog.querySelector("[data-catalog-add]").addEventListener("click", () => onAdd(dialog));
  render();
  return dialog;
}

export function attachCatalogManager(select, { table, title, onChange } = {}) {
  const tipo = table === "marcas" ? "marca" : "fornecedor";
  const button = enhanceCatalogSelect(select, title);

  const refresh = async selectedId => {
    const rows = await fetchCatalogOptions(table);
    const current = selectedId ?? select.value;
    select.innerHTML = `${select.required ? `<option value="">Selecione</option>` : `<option value="">Nenhum</option>`}${
      rows.map(row => `<option value="${esc(row.id)}">${esc(row.nome)}</option>`).join("")
    }`;
    select.value = rows.some(row => row.id === current) ? current : "";
    onChange?.(rows, select.value);
    return rows;
  };

  button.addEventListener("click", () => {
    void run(async () => {
      const rows = await fetchCatalogOptions(table);
      const lower = title.toLocaleLowerCase("pt-BR");
      const edit = (existing, list) => {
        list.remove();
        void formModal({
          title: existing ? `Editar ${title.toLocaleLowerCase("pt-BR")}` : `Nova ${title.toLocaleLowerCase("pt-BR")}`,
          record: existing || {},
          fields: [{ name: "nome", label: title, required: true }],
          onSave: async (values, record, formRoot) => {
            const name = values.nome.trim();
            if (!name) throw new Error(`Informe ${title.toLocaleLowerCase("pt-BR")}.`);
            const result = record.id
              ? await supabase.from(table).update({ nome: name }).eq("id", record.id)
              : await supabase.from(table).insert({ nome: name });
            if (result.error) throw result.error;
            formRoot.remove();
            const saved = await refresh(record.id);
            if (!record.id) {
              const match = saved.find(row => row.nome.toLocaleLowerCase("pt-BR") === name.toLocaleLowerCase("pt-BR"));
              if (match) select.value = match.id;
            }
          }
        });
      };
        openCatalogList({
          title: `Gerenciar ${title}`,
          subtitle: `Pesquise, edite o nome ou adicione ${lower}.`,
          rows,
          onEdit: (row, dialog) => edit(row, dialog),
          onAdd: dialog => edit(null, dialog),
          onDelete: async row => {
            const { error } = await supabase.rpc("excluir_catalogo_item", { p_tipo: tipo, p_id: row.id });
            if (error) throw error;
            await refresh();
          }
      });
    }).catch(() => {});
  });
  return refresh;
}

export const normalizeSuggestion = value => (value || "").trim().toLocaleLowerCase("pt-BR")
  .normalize("NFD").replace(/[\u0300-\u036f]/g, "");

export function createSuggestionList(input, emptyMessage = "Nenhuma sugestão. Você pode digitar outra opção.") {
  const list = document.createElement("div");
  list.id = `${input.id}-suggestions`;
  list.className = "item-suggestions";
  list.hidden = true;
  list.setAttribute("role", "listbox");
  input.closest(".field").classList.add("item-suggestion-field");
  input.after(list);
  let options = [];
  let visible = [];
  let active = -1;
  let enabled = true;

  const close = () => {
    list.hidden = true;
    active = -1;
    input.setAttribute("aria-expanded", "false");
    input.removeAttribute("aria-activedescendant");
  };
  const render = (filter = "") => {
    if (!enabled || input.disabled) return;
    const query = normalizeSuggestion(filter);
    visible = options.filter(option => normalizeSuggestion(option).includes(query));
    active = -1;
    list.innerHTML = visible.length
      ? visible.map((option, index) => `<div role="option" id="${esc(list.id)}-${index}" data-option-index="${index}" aria-selected="false">${esc(option)}</div>`).join("")
      : `<div class="item-suggestions-empty">${esc(emptyMessage)}</div>`;
    list.hidden = false;
    input.setAttribute("aria-expanded", "true");
    input.removeAttribute("aria-activedescendant");
  };
  const select = index => {
    if (index < 0 || index >= visible.length) return;
    input.value = visible[index];
    input.dispatchEvent(new Event("input", { bubbles: true }));
    input.dispatchEvent(new Event("change", { bubbles: true }));
    close();
  };
  input.setAttribute("autocomplete", "off");
  input.addEventListener("focus", () => render());
  input.addEventListener("click", () => {
    render();
    input.select();
  });
  input.addEventListener("input", () => render(input.value));
  input.addEventListener("blur", close);
  input.addEventListener("keydown", event => {
    if (!enabled) return;
    if (event.key === "Escape") {
      if (!list.hidden) {
        event.preventDefault();
        event.stopPropagation();
        close();
      }
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      if (list.hidden) render();
      if (!visible.length) return;
      active = event.key === "ArrowDown"
        ? Math.min(active + 1, visible.length - 1)
        : active < 0 ? visible.length - 1 : Math.max(active - 1, 0);
      list.querySelectorAll('[role="option"]').forEach((option, index) => {
        option.setAttribute("aria-selected", String(index === active));
        if (index === active) option.scrollIntoView({ block: "nearest" });
      });
      input.setAttribute("aria-activedescendant", `${list.id}-${active}`);
    } else if (event.key === "Enter" && !list.hidden && active >= 0) {
      event.preventDefault();
      event.stopPropagation();
      select(active);
    }
  });
  list.addEventListener("mousedown", event => event.preventDefault());
  list.addEventListener("click", event => {
    const option = event.target.closest("[data-option-index]");
    if (option) select(Number(option.dataset.optionIndex));
  });

  const setEnabled = value => {
    enabled = value;
    close();
    if (enabled) {
      input.setAttribute("role", "combobox");
      input.setAttribute("aria-autocomplete", "list");
      input.setAttribute("aria-controls", list.id);
    } else {
      input.removeAttribute("role");
      input.removeAttribute("aria-autocomplete");
      input.removeAttribute("aria-controls");
    }
  };
  setEnabled(true);
  return {
    setEnabled,
    setOptions(values) {
      options = values;
      if (!list.hidden) render(input.value);
    }
  };
}

export const localDate = (date = new Date()) => {
  const offset = date.getTimezoneOffset() * 60000;
  return new Date(date.getTime() - offset).toISOString().slice(0, 10);
};

export const dateBR = value => value
  ? new Intl.DateTimeFormat("pt-BR").format(new Date(`${value.slice(0, 10)}T12:00:00`))
  : "—";

export const brl = value => new Intl.NumberFormat("pt-BR", {
  style: "currency",
  currency: "BRL"
}).format(Number(value || 0));

export function attachImagePreview(input) {
  const field = input.closest(".field");
  const choose = document.createElement("button");
  choose.type = "button";
  choose.id = `${input.id}-choose`;
  choose.className = "btn image-choose";
  choose.innerHTML = `<span class="image-camera-icon" aria-hidden="true"></span> Incluir foto`;
  choose.setAttribute("aria-label", "Incluir foto");
  field.querySelectorAll("label[for]").forEach(label => {
    if (label.htmlFor === input.id) label.htmlFor = choose.id;
  });
  input.classList.add("image-file-input");
  input.setAttribute("aria-hidden", "true");
  input.tabIndex = -1;
  input.before(choose);
  input.addEventListener("invalid", event => {
    event.preventDefault();
    choose.focus();
    toast(input.validationMessage);
  });

  choose.addEventListener("click", () => {
    const dialog = document.createElement("dialog");
    dialog.className = "image-dialog";
    dialog.setAttribute("aria-labelledby", `${input.id}-source-title`);
    dialog.innerHTML = `<h2 id="${esc(input.id)}-source-title">Incluir foto</h2>
      <p class="muted">Como deseja adicionar a imagem?</p>
      <div class="image-dialog-options">
        <button type="button" class="btn" data-camera><span class="image-camera-icon" aria-hidden="true"></span> Usar câmera</button>
        <button type="button" class="btn" data-files><i class="fa-solid fa-folder-open" aria-hidden="true"></i> Escolher arquivo</button>
      </div>
      <button type="button" class="btn image-dialog-cancel" data-cancel>Cancelar</button>`;
    field.append(dialog);
    dialog.addEventListener("close", () => {
      dialog.remove();
      if (choose.isConnected) choose.focus();
    });
    dialog.querySelector("[data-cancel]").addEventListener("click", () => dialog.close());
    dialog.querySelector("[data-files]").addEventListener("click", () => {
      dialog.close();
      input.click();
    });
    dialog.querySelector("[data-camera]").addEventListener("click", () => {
      dialog.close();
      openImageCamera(input, choose);
    });
    dialog.showModal();
  });

  const preview = document.createElement("div");
  preview.className = "image-upload-preview";
  preview.hidden = true;
  const image = document.createElement("img");
  image.alt = "Prévia da imagem selecionada";
  const remove = document.createElement("button");
  remove.type = "button";
  remove.className = "btn";
  remove.textContent = "Remover seleção";
  preview.append(image, remove);
  input.after(preview);

  let version = 0;
  const clear = () => {
    version++;
    image.removeAttribute("src");
    preview.hidden = true;
    input.setCustomValidity("");
  };
  remove.addEventListener("click", () => {
    input.value = "";
    clear();
  });
  input.addEventListener("change", () => {
    clear();
    const file = input.files[0];
    if (!file) return;
    if (!["image/jpeg", "image/png", "image/webp"].includes(file.type) || file.size > 5 * 1024 * 1024) {
      input.setCustomValidity("Selecione uma imagem JPG, PNG ou WEBP de até 5 MB.");
      input.reportValidity();
      return;
    }
    input.setCustomValidity("Aguarde a prévia da imagem.");
    const currentVersion = version;
    const reader = new FileReader();
    reader.onload = () => {
      if (currentVersion !== version || !input.isConnected) return;
      const candidate = new Image();
      candidate.onload = () => {
        if (currentVersion !== version || !input.isConnected) return;
        image.src = candidate.src;
        preview.hidden = false;
        input.setCustomValidity("");
      };
      candidate.onerror = () => {
        if (currentVersion !== version || !input.isConnected) return;
        input.setCustomValidity("Não foi possível exibir a imagem selecionada.");
        input.reportValidity();
      };
      candidate.src = reader.result;
    };
    reader.onerror = () => {
      if (currentVersion !== version || !input.isConnected) return;
      input.setCustomValidity("Não foi possível ler a imagem selecionada.");
      input.reportValidity();
    };
    reader.readAsDataURL(file);
  });
}

function openImageCamera(input, choose) {
  const dialog = document.createElement("dialog");
  dialog.className = "image-dialog image-camera-dialog";
  dialog.setAttribute("aria-labelledby", `${input.id}-camera-title`);
  dialog.innerHTML = `<h2 id="${esc(input.id)}-camera-title">Tirar foto</h2>
    <p class="muted">Permita o acesso à câmera para registrar a imagem.</p>
    <video autoplay playsinline muted aria-label="Prévia da câmera"></video>
    <p class="image-camera-error" role="alert"></p>
    <div class="image-camera-actions">
      <button type="button" class="btn" data-cancel>Cancelar</button>
      <button type="button" class="btn primary" data-capture disabled><span class="image-camera-icon" aria-hidden="true"></span> Capturar foto</button>
    </div>`;
  input.closest(".field").append(dialog);
  const video = dialog.querySelector("video");
  video.muted = true;
  const capture = dialog.querySelector("[data-capture]");
  const errorMessage = dialog.querySelector(".image-camera-error");
  let stream;
  let closed = false;
  const observer = new MutationObserver(() => {
    if (!input.isConnected) cleanup();
  });
  const cleanup = () => {
    closed = true;
    observer.disconnect();
    if (stream) stream.getTracks().forEach(track => track.stop());
    video.srcObject = null;
    dialog.remove();
    if (choose.isConnected) choose.focus();
  };
  observer.observe(document.body, { childList: true, subtree: true });
  dialog.addEventListener("close", cleanup);
  dialog.querySelector("[data-cancel]").addEventListener("click", () => dialog.close());
  video.addEventListener("loadedmetadata", () => { capture.disabled = false; });
  capture.addEventListener("click", () => {
    capture.disabled = true;
    const canvas = document.createElement("canvas");
    canvas.width = video.videoWidth;
    canvas.height = video.videoHeight;
    const context = canvas.getContext("2d");
    if (!context || !canvas.width || !canvas.height) {
      errorMessage.textContent = "Não foi possível capturar a imagem. Tente novamente.";
      capture.disabled = false;
      return;
    }
    context.drawImage(video, 0, 0);
    canvas.toBlob(blob => {
      if (closed) return;
      if (!blob) {
        errorMessage.textContent = "Não foi possível gerar a imagem. Tente novamente.";
        capture.disabled = false;
        return;
      }
      try {
        const files = new DataTransfer();
        files.items.add(new File([blob], `foto-${Date.now()}.jpg`, { type: "image/jpeg" }));
        input.files = files.files;
        input.dispatchEvent(new Event("change", { bubbles: true }));
        dialog.close();
      } catch (error) {
        console.error("Não foi possível anexar a foto:", error);
        errorMessage.textContent = "Não foi possível anexar a foto. Tente escolher um arquivo.";
        capture.disabled = false;
      }
    }, "image/jpeg", 0.9);
  });
  dialog.showModal();
  if (!navigator.mediaDevices?.getUserMedia) {
    errorMessage.textContent = "Câmera indisponível. Use HTTPS ou localhost e verifique o suporte do navegador.";
    return;
  }
  navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: "environment" } }, audio: false })
    .then(cameraStream => {
      if (closed || !input.isConnected) {
        cameraStream.getTracks().forEach(track => track.stop());
        return;
      }
      stream = cameraStream;
      video.srcObject = stream;
      video.play().catch(error => {
        if (closed) return;
        console.error("Não foi possível iniciar a prévia da câmera:", error);
        errorMessage.textContent = "Não foi possível iniciar a prévia da câmera.";
      });
    })
    .catch(error => {
      if (closed) return;
      console.error("Não foi possível acessar a câmera:", error);
      errorMessage.textContent = error.name === "NotAllowedError"
        ? "Acesso à câmera negado. Autorize a câmera nas configurações do navegador."
        : "Não foi possível acessar a câmera. Verifique se ela está conectada e disponível.";
    });
}

export async function aquariumOptions(orderBy = "nome") {
  const { data, error } = await supabase
    .from("aquarios")
    .select("id,nome,categoria_agua,status,litragem_bruta,custo_aquisicao")
    .order(orderBy, { ascending: true });
  if (error) throw error;
  return data || [];
}

function fieldMarkup(field, record, modalId) {
  const value = record[field.name] ?? field.value ?? "";
  const required = field.required ? "required" : "";
  const layout = field.fullWidth ? " field-wide" : "";
  const label = field.shortLabel
    ? `<label for="${modalId}-${field.name}" aria-label="${esc(field.label)} em centímetros"><span>${esc(field.label)}</span><abbr title="${esc(field.label)}">${esc(field.shortLabel)}</abbr></label>`
    : `<label for="${modalId}-${field.name}">${esc(field.label)}</label>`;

  if (field.type === "search-select") {
    const options = field.options || [];
    const selected = options.find(option => String(option.value) === String(value));
    return `<div class="field${layout} searchable-field">
      ${label}
      <input id="${modalId}-${field.name}" type="search" autocomplete="off"
        value="${esc(selected?.label || "")}" placeholder="${esc(field.placeholder || "Digite para pesquisar...")}" ${required}
        data-search-select="${field.name}">
      <input type="hidden" name="${field.name}" value="${esc(value)}">
    </div>`;
  }

  if (field.type === "select") {
    return `<div class="field${layout}">${label}<select id="${modalId}-${field.name}" name="${field.name}" ${required}>
      ${field.placeholder ? `<option value="">${esc(field.placeholder)}</option>` : ""}
      ${(field.options || []).map(option => `<option value="${esc(option.value)}" ${String(value) === String(option.value) ? "selected" : ""}>${esc(option.label)}</option>`).join("")}
    </select></div>`;
  }

  if (field.type === "textarea") {
    return `<div class="field${layout}">${label}<textarea id="${modalId}-${field.name}" name="${field.name}" rows="${field.rows || 3}" placeholder="${esc(field.placeholder || "")}" ${required}>${esc(value)}</textarea></div>`;
  }

  if (field.type === "checkbox") {
    return `<label class="field checkbox-field${layout}" for="${modalId}-${field.name}">
      <input id="${modalId}-${field.name}" name="${field.name}" type="checkbox" ${value ? "checked" : ""}>
      <span>${esc(field.label)}</span>
    </label>`;
  }

  if (field.type === "switch") {
    return `<div class="field${layout}"><label for="${modalId}-${field.name}">${esc(field.label)}</label>
      <label class="catalog-switch">
        <input id="${modalId}-${field.name}" name="${field.name}" type="checkbox" role="switch" ${value ? "checked" : ""}>
        <span class="catalog-switch-track" aria-hidden="true"></span>
        <span class="catalog-switch-status" aria-hidden="true"><span>Não</span><span>Sim</span></span>
      </label></div>`;
  }

  return `<div class="field${layout}">${label}<input id="${modalId}-${field.name}" name="${field.name}"
    type="${field.type || "text"}" value="${esc(value)}" placeholder="${esc(field.placeholder || "")}" ${required}
    ${field.step ? `step="${esc(field.step)}"` : ""}
    ${field.min !== undefined ? `min="${esc(field.min)}"` : ""}
    ${field.max !== undefined ? `max="${esc(field.max)}"` : ""}
    ${field.readonly ? "readonly" : ""}></div>`;
}

export async function formModal({
  title,
  fields,
  record = {},
  saveLabel = "Salvar",
  onOpen,
  onSave
}) {
  const modalId = `form-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const preparedFields = await Promise.all(fields.map(async field => ({
    ...field,
    options: typeof field.options === "function" ? await field.options() : field.options
  })));
  const body = `<form id="${modalId}-form" class="record-form">
    <div class="formgrid">${preparedFields.map(field => fieldMarkup(field, record, modalId)).join("")}</div>
    <div class="form-actions">
      <button class="btn" type="button" data-close>Cancelar</button>
      <button class="btn primary" type="submit">${esc(saveLabel)}</button>
    </div>
  </form>`;
  const container = modal(title, body);
  const form = container.querySelector("form");

  container.querySelectorAll("[data-search-select]").forEach(input => {
    const field = preparedFields.find(item => item.name === input.dataset.searchSelect);
    const hidden = form.elements.namedItem(field.name);
    const suggestions = createSuggestionList(input, "Nenhuma opção encontrada.");
    suggestions.setOptions((field.options || []).map(option => option.label));
    const sync = () => {
      const option = (field.options || []).find(item => item.label.toLocaleLowerCase("pt-BR") === input.value.trim().toLocaleLowerCase("pt-BR"));
      hidden.value = option?.value || "";
      input.setCustomValidity(!input.value || option ? "" : "Selecione uma opção da lista.");
    };
    input.addEventListener("input", sync);
    input.addEventListener("change", sync);
    sync();
  });

  onOpen?.(container, form);

  form.addEventListener("submit", async event => {
    event.preventDefault();
    if (!form.reportValidity()) return;

    const button = form.querySelector('[type="submit"]');
    button.disabled = true;
    button.dataset.originalLabel = button.textContent;
    button.innerHTML = `<span class="spinner" aria-hidden="true"></span> Salvando...`;

    const values = {};
    preparedFields.forEach(field => {
      const control = form.elements.namedItem(field.name);
      if (field.type === "checkbox" || field.type === "switch") {
        values[field.name] = control.checked;
      } else {
        const value = control.value;
        values[field.name] = value === "" && field.nullable !== false ? null : value;
      }
    });

    try {
      await run(() => onSave(values, record, container));
    } catch {
      // run() already reports the error to the user.
    } finally {
      if (button.isConnected) {
        button.disabled = false;
        button.textContent = button.dataset.originalLabel || saveLabel;
      }
    }
  });

  return container;
}

export async function fetchRows(table, orderBy = "created_at", ascending = false) {
  let query = supabase.from(table).select("*");
  if (orderBy) query = query.order(orderBy, { ascending });
  const { data, error } = await query;
  if (error) throw error;
  return data || [];
}

export async function saveRow(table, record, values) {
  const result = record.id
    ? await supabase.from(table).update(values).eq("id", record.id)
    : await supabase.from(table).insert(values);
  if (result.error) throw result.error;
}

export async function deleteRow(table, id) {
  const { error } = await supabase.from(table).delete().eq("id", id);
  if (error) throw error;
}

export function filterText(rows, query) {
  const needle = query.trim().toLocaleLowerCase("pt-BR");
  return needle ? rows.filter(row => JSON.stringify(row).toLocaleLowerCase("pt-BR").includes(needle)) : rows;
}

export function currentUserId() {
  return state.user?.id || "";
}

export function showOperationError(error, fallback = "Não foi possível concluir a operação.") {
  console.error(error);
  toast(error?.message || fallback);
}
