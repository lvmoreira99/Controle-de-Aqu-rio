import { supabase } from "../supabaseClient.js";
import { modal, run, state, toast } from "../app.js";

export const esc = value => String(value ?? "").replace(/[&<>"']/g, character => ({
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  '"': "&quot;",
  "'": "&#39;"
}[character]));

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

export async function aquariumOptions() {
  const { data, error } = await supabase
    .from("aquarios")
    .select("id,nome,categoria_agua,status,litragem_bruta,custo_aquisicao")
    .order("nome", { ascending: true });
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
    const listId = `${modalId}-${field.name}-options`;
    const selected = options.find(option => String(option.value) === String(value));
    return `<div class="field${layout} searchable-field">
      ${label}
      <input id="${modalId}-${field.name}" type="search" list="${listId}" autocomplete="off"
        value="${esc(selected?.label || "")}" placeholder="${esc(field.placeholder || "Digite para pesquisar...")}" ${required}
        data-search-select="${field.name}">
      <input type="hidden" name="${field.name}" value="${esc(value)}">
      <datalist id="${listId}">${options.map(option => `<option value="${esc(option.label)}"></option>`).join("")}</datalist>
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
