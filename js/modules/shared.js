import { supabase } from "../supabaseClient.js";
import { modal, run, state, toast } from "../app.js";

export const esc = value => String(value ?? "").replace(/[&<>"']/g, character => ({
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  '"': "&quot;",
  "'": "&#39;"
}[character]));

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

export function attachCatalogManager(select, { table, title, onChange } = {}) {
  const button = document.createElement("button");
  button.type = "button";
  button.className = "btn catalog-add-button";
  button.textContent = "+";
  button.setAttribute("aria-label", `Gerenciar ${title}`);
  button.title = `Gerenciar ${title}`;
  select.after(button);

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
      const list = modal(`Gerenciar ${title}`, `<p class="muted">Adicione ${title.toLocaleLowerCase("pt-BR")} ou altere um nome existente.</p>
        <div class="catalog-manager-list">${rows.map(row => `<button class="btn" type="button" data-catalog-edit="${esc(row.id)}">${esc(row.nome)}</button>`).join("") || `<p class="empty">Nenhum registro cadastrado.</p>`}</div>
        <button class="btn primary" type="button" data-catalog-add>+ Nova ${title.toLocaleLowerCase("pt-BR")}</button>`);
      const edit = existing => {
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
      list.querySelectorAll("[data-catalog-edit]").forEach(control => {
        control.addEventListener("click", () => edit(rows.find(row => row.id === control.dataset.catalogEdit)));
      });
      list.querySelector("[data-catalog-add]").addEventListener("click", () => edit(null));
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
  const sourceOptions = document.createElement("div");
  sourceOptions.className = "image-source-options";
  sourceOptions.setAttribute("role", "group");
  sourceOptions.setAttribute("aria-label", "Opções para adicionar a imagem");
  const sourceHint = document.createElement("small");
  sourceHint.className = "muted";
  sourceHint.textContent = "Tire uma foto ou escolha uma imagem nos arquivos do dispositivo.";
  const cameraButton = document.createElement("button");
  cameraButton.type = "button";
  cameraButton.className = "btn primary";
  cameraButton.textContent = "Tirar foto";
  cameraButton.setAttribute("aria-label", "Tirar foto com a câmera do dispositivo");
  sourceOptions.append(sourceHint, cameraButton);
  input.before(sourceOptions);

  let cameraRequested = false;
  cameraButton.addEventListener("click", () => {
    input.setAttribute("capture", "environment");
    cameraRequested = true;
    input.click();
    cameraRequested = false;
  });
  input.addEventListener("click", () => {
    if (!cameraRequested) input.removeAttribute("capture");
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
  const label = `<label for="${modalId}-${field.name}">${esc(field.label)}</label>`;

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
      if (field.type === "checkbox") {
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
