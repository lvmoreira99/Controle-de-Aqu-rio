import { confirmAction } from "./confirm.js";
import { supabase } from "../supabaseClient.js";
import { modal, run, state, toast } from "../app.js";
import { dateBR, esc, localDate } from "./shared.js";

const frequencyLabels = {
  diaria: "Diária",
  semanal: "Semanal",
  mensal: "Mensal",
  anual: "Anual"
};

const dayDifference = (start, end) => {
  const [startYear, startMonth, startDay] = start.split("-").map(Number);
  const [endYear, endMonth, endDay] = end.split("-").map(Number);
  return Math.round((Date.UTC(endYear, endMonth - 1, endDay) - Date.UTC(startYear, startMonth - 1, startDay)) / 86400000);
};

const monthDate = (year, month, day) => {
  const date = new Date(Date.UTC(year, month, day));
  return date.toISOString().slice(0, 10);
};

function occursOn(routine, date) {
  if (date < routine.data_referencia || (routine.data_fim && date > routine.data_fim)) return false;
  const frequency = Number(routine.frequencia_valor);
  if (!Number.isInteger(frequency) || frequency < 1) return false;
  if (routine.frequencia_unidade === "diaria" || routine.frequencia_unidade === "semanal") {
    const interval = frequency * (routine.frequencia_unidade === "semanal" ? 7 : 1);
    return dayDifference(routine.data_referencia, date) % interval === 0;
  }
  const [year, month, day] = date.split("-").map(Number);
  const [startYear, startMonth, startDay] = routine.data_referencia.split("-").map(Number);
  const months = (year - startYear) * 12 + month - startMonth;
  const interval = frequency * (routine.frequencia_unidade === "anual" ? 12 : 1);
  if (!["mensal", "anual"].includes(routine.frequencia_unidade) || months % interval !== 0) return false;
  const lastDay = new Date(Date.UTC(year, month, 0)).getUTCDate();
  return day === Math.min(startDay, lastDay);
}

function daysBetween(start, end) {
  const result = [];
  const date = new Date(`${start}T00:00:00Z`);
  while (date.toISOString().slice(0, 10) <= end) {
    result.push(date.toISOString().slice(0, 10));
    date.setUTCDate(date.getUTCDate() + 1);
  }
  return result;
}

const dateStatus = (date, today = localDate()) => {
  if (date === today) return "Fazer hoje";
  const daysLate = dayDifference(date, today);
  return `Atrasada há ${daysLate} ${daysLate === 1 ? "dia" : "dias"}`;
};

const formatLiters = value => new Intl.NumberFormat("pt-BR", {
  minimumFractionDigits: 1,
  maximumFractionDigits: 2
}).format(Number(value || 0));
const formatPercent = value => new Intl.NumberFormat("pt-BR", {
  maximumFractionDigits: 2
}).format(Number(value || 0));
const formatDayMonth = date => date ? `${date.slice(8, 10)}/${date.slice(5, 7)}` : "";

async function loadRoutineAlerts(client, userId) {
  const today = localDate();
  const [aquariumsResult, routinesResult, executionsResult] = await Promise.all([
    client.from("aquarios").select("id,nome,proxima_tpa_prevista")
      .eq("user_id", userId).lte("proxima_tpa_prevista", today),
    client.from("rotinas").select("id,titulo,aquario_id,tipo_rotina,data_referencia,data_fim,frequencia_valor,frequencia_unidade")
      .eq("user_id", userId).eq("status", "pendente").lte("data_referencia", today),
    client.from("rotinas_historico_execucoes").select("rotina_id,data_prevista").eq("user_id", userId)
  ]);
  if (aquariumsResult.error) throw aquariumsResult.error;
  if (routinesResult.error) throw routinesResult.error;
  if (executionsResult.error) throw executionsResult.error;
  const completed = new Set((executionsResult.data || []).map(row => `${row.rotina_id}:${row.data_prevista}`));

  const alerts = (aquariumsResult.data || []).map(aquarium => ({
    type: "routine",
    title: `${dateStatus(aquarium.proxima_tpa_prevista)} — TPA`,
    message: `${aquarium.nome} · ${dateBR(aquarium.proxima_tpa_prevista)}`,
    date: aquarium.proxima_tpa_prevista,
    href: "#rotinas"
  }));
  for (const routine of routinesResult.data || []) {
    const dates = routine.tipo_rotina === "recorrente"
      ? daysBetween(routine.data_referencia, routine.data_fim && routine.data_fim < today ? routine.data_fim : today)
        .filter(date => occursOn(routine, date) && !completed.has(`${routine.id}:${date}`))
      : [routine.data_referencia];
    for (const date of dates) {
      const status = date === today ? "Fazer hoje" : dateStatus(date, today);
      alerts.push({
        type: "routine",
        title: `${status} — ${routine.titulo}`,
        message: `Tarefa ${routine.tipo_rotina === "recorrente" ? "recorrente" : "pontual"} · ${dateBR(date)}`,
        date,
        href: "#rotinas"
      });
    }
  }
  return alerts;
}

export async function getAlertasRotinas(client, userId) {
  if (!client || !userId) return [];
  return loadRoutineAlerts(client, userId);
}

export async function renderRotinas(initialDate) {
  const root = document.querySelector("#view");
  const userId = state.user?.id;
  if (!userId) throw new Error("Faça login para visualizar suas rotinas.");

  root.innerHTML = `<div class="pagehead routine-pagehead">
      <div><div class="eyebrow">CUIDADOS DO AQUÁRIO</div><h1>Rotinas</h1></div>
      <label class="field routine-filter" for="routine-aquarium-filter"><span>Aquário</span>
        <select id="routine-aquarium-filter"><option value="">Todos os Aquários</option></select>
      </label>
    </div>
    <section class="card routine-block" aria-labelledby="routine-status-heading">
      <div class="section-head"><div><h2 id="routine-status-heading">Status da TPA</h2></div></div>
      <div id="routine-status-list" class="routine-status-list"></div>
    </section>
    <section class="card routine-block" aria-label="Calendário mensal">
      <div class="routine-calendar-heading">
        <button class="icon-btn" type="button" data-month-shift="-1" aria-label="Mês anterior"><i class="fa-solid fa-chevron-left"></i></button>
        <h2 id="routine-month-title"></h2>
        <button class="icon-btn" type="button" data-month-shift="1" aria-label="Próximo mês"><i class="fa-solid fa-chevron-right"></i></button>
      </div>
      <div class="routine-calendar-weekdays" aria-hidden="true">
        ${["Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"].map(day => `<span>${day}</span>`).join("")}
      </div>
      <div id="routine-calendar-grid" class="routine-calendar-grid" role="grid" aria-label="Dias do mês"></div>
    </section>
    <section class="card routine-block routine-day-details" aria-labelledby="routine-day-title">
      <div class="section-head"><div><h2 id="routine-day-title"></h2></div></div>
      <div id="routine-day-events"></div>
    </section>
    <details class="routine-menu" id="routine-menu">
      <summary class="btn primary account-menu-toggle routine-fab" id="routine-fab" aria-label="Adicionar evento" title="Registrar TPA ou criar tarefa">+</summary>
      <div class="account-dropdown">
        <button class="account-menu-item" type="button" data-quick-add="tpa"><i class="fa-solid fa-droplet" aria-hidden="true"></i>Registrar TPA</button>
        <button class="account-menu-item" type="button" data-quick-add="task"><i class="fa-solid fa-list-check" aria-hidden="true"></i>Criar tarefa</button>
      </div>
    </details>`;

  let aquariums = [];
  let routines = [];
  let executions = [];
  let filterAquariumId = "";
  let selectedDate = initialDate || localDate();
  let displayedMonth = new Date(`${selectedDate}T12:00:00`);
  const aquariumFilter = root.querySelector("#routine-aquarium-filter");
  const dayTitle = root.querySelector("#routine-day-title");

  const activeAquariums = () => aquariums.filter(aquarium => aquarium.status === "ativo");
  const visibleAquariums = () => activeAquariums().filter(aquarium => !filterAquariumId || aquarium.id === filterAquariumId);
  const matchesFilter = aquariumId => !filterAquariumId || !aquariumId || aquariumId === filterAquariumId;

  const loadData = async () => {
    const [aquariumsResult, routinesResult, executionsResult] = await Promise.all([
      supabase.from("aquarios").select("id,nome,litragem_bruta,status,proxima_tpa_prevista")
        .eq("user_id", userId).order("nome", { ascending: true }),
      supabase.from("rotinas").select("id,user_id,aquario_id,tipo_rotina,titulo,percentual_agua_substituida,litros_substituidos,data_referencia,data_fim,frequencia_valor,frequencia_unidade,status,data_conclusao,observacoes,created_at")
        .eq("user_id", userId).order("data_referencia", { ascending: true }),
      supabase.from("rotinas_historico_execucoes").select("id,rotina_id,aquario_id,titulo_snapshot,data_prevista,data_conclusao")
        .eq("user_id", userId).order("data_conclusao", { ascending: true })
    ]);
    for (const result of [aquariumsResult, routinesResult, executionsResult]) {
      if (result.error) throw result.error;
    }
    aquariums = aquariumsResult.data || [];
    routines = routinesResult.data || [];
    executions = executionsResult.data || [];
    if (filterAquariumId && !aquariums.some(aquarium => aquarium.id === filterAquariumId)) filterAquariumId = "";
    aquariumFilter.innerHTML = `<option value="">Todos os Aquários</option>${aquariums.map(aquarium =>
      `<option value="${esc(aquarium.id)}" ${aquarium.id === filterAquariumId ? "selected" : ""}>${esc(aquarium.nome)}</option>`).join("")}`;
  };

  const renderStatus = () => {
    const today = localDate();
    const rows = visibleAquariums();
    const container = root.querySelector("#routine-status-list");
    if (!rows.length) {
      container.innerHTML = `<p class="empty">Nenhum aquário ativo.</p>`;
      return;
    }
    container.innerHTML = rows.map(aquarium => {
      const forecast = aquarium.proxima_tpa_prevista;
      const status = forecast > today ? "Em dia" : forecast === today ? "Fazer hoje" : dateStatus(forecast, today);
      const badge = forecast > today ? "routine-badge-success" : forecast === today ? "routine-badge-warning" : "routine-badge-danger";
      const forecastDate = forecast > today ? `<small>Prevista para ${formatDayMonth(forecast)}</small>` : "";
      return `<article class="routine-status-item"><strong>${esc(aquarium.nome)}</strong>
        <div><span class="routine-badge ${badge}">${esc(status)}</span>${forecastDate}</div></article>`;
    }).join("");
  };

  const eventDates = () => {
    const dates = new Set();
    for (const aquarium of visibleAquariums()) {
      if (aquarium.proxima_tpa_prevista) dates.add(aquarium.proxima_tpa_prevista);
    }
    for (const routine of routines) {
      if (!matchesFilter(routine.aquario_id)) continue;
      if (routine.tipo_rotina === "recorrente" && routine.status === "pendente") {
        const start = monthDate(displayedMonth.getFullYear(), displayedMonth.getMonth(), 1);
        const end = monthDate(displayedMonth.getFullYear(), displayedMonth.getMonth() + 1, 0);
        for (const date of daysBetween(start, end)) {
          if (occursOn(routine, date)) dates.add(date);
        }
      } else {
        dates.add(routine.data_referencia);
      }
    }
    for (const execution of executions) {
      if (matchesFilter(execution.aquario_id)) dates.add(execution.data_prevista);
    }
    return dates;
  };

  const renderCalendar = () => {
    const year = displayedMonth.getFullYear();
    const month = displayedMonth.getMonth();
    const monthTitle = new Intl.DateTimeFormat("pt-BR", { month: "long", year: "numeric" })
      .format(displayedMonth);
    root.querySelector("#routine-month-title").textContent = monthTitle.charAt(0).toLocaleUpperCase("pt-BR") + monthTitle.slice(1);
    const firstWeekday = new Date(Date.UTC(year, month, 1)).getUTCDay();
    const daysInMonth = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    const datesWithEvents = eventDates();
    const cellCount = Math.ceil((firstWeekday + daysInMonth) / 7) * 7;
    root.querySelector("#routine-calendar-grid").innerHTML = Array.from({ length: cellCount }, (_, index) => {
      const dayNumber = index - firstWeekday + 1;
      if (dayNumber < 1 || dayNumber > daysInMonth) return `<span class="routine-calendar-empty" role="gridcell"></span>`;
      const date = monthDate(year, month, dayNumber);
      const isToday = date === localDate();
      const isSelected = date === selectedDate;
      return `<button type="button" role="gridcell" class="routine-calendar-day${isToday ? " is-today" : ""}${isSelected ? " is-selected" : ""}"
        data-calendar-date="${date}" aria-label="${dateBR(date)}" aria-selected="${isSelected}">
        <span>${dayNumber}</span><span class="routine-event-dot${datesWithEvents.has(date) ? " has-event" : ""}" aria-hidden="true"></span>
      </button>`;
    }).join("");
  };

  const renderDayEvents = () => {
    dayTitle.textContent = `Eventos de ${dateBR(selectedDate)}`;
    const aquariumsById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
    const events = root.querySelector("#routine-day-events");
    const effectiveTpas = routines.filter(row => row.tipo_rotina === "tpa" && row.data_referencia === selectedDate && matchesFilter(row.aquario_id));
    const forecasts = visibleAquariums().filter(aquarium => aquarium.proxima_tpa_prevista === selectedDate &&
      !effectiveTpas.some(row => row.aquario_id === aquarium.id));
    const completedOccurrences = executions.filter(row => row.data_prevista === selectedDate && matchesFilter(row.aquario_id));
    const punctualAndRecurring = routines.filter(row => matchesFilter(row.aquario_id) &&
      (row.tipo_rotina === "pontual" && row.data_referencia === selectedDate ||
        row.tipo_rotina === "recorrente" && row.status === "pendente" && occursOn(row, selectedDate) &&
        !completedOccurrences.some(execution => execution.rotina_id === row.id)));
    const hasEvents = effectiveTpas.length || forecasts.length || punctualAndRecurring.length || completedOccurrences.length;
    if (!hasEvents) {
      events.innerHTML = `<p class="empty">Nenhum evento previsto</p>`;
      return;
    }

    const tpaItems = [
      ...effectiveTpas.map(row => `<article class="routine-event-card">
        <div><strong>${esc(aquariumsById.get(row.aquario_id)?.nome || "Aquário removido")} • ${formatPercent(row.percentual_agua_substituida)}% substituída (${formatLiters(row.litros_substituidos)} L)</strong>
          ${row.observacoes ? `<p>${esc(row.observacoes)}</p>` : ""}</div>
        <button type="button" class="icon-btn danger" data-delete-routine="${esc(row.id)}" aria-label="Excluir registro de TPA" title="Excluir"><i class="fa-solid fa-trash"></i></button>
      </article>`),
      ...forecasts.map(aquarium => `<article class="routine-event-card routine-forecast-card">
        <div><strong>TPA Prevista • ${esc(aquarium.nome)}</strong><small>Troca de água ainda não registrada.</small></div>
        <button type="button" class="icon-btn" data-register-forecast="${esc(aquarium.id)}" aria-label="Registrar TPA de ${esc(aquarium.nome)}" title="Registrar TPA"><i class="fa-regular fa-circle-check"></i></button>
      </article>`)
    ].join("");

    const pendingTasks = punctualAndRecurring.filter(row => row.status === "pendente")
      .map(row => taskMarkup(row, aquariumsById.get(row.aquario_id)?.nome, false)).join("");
    const completedTasks = [
      ...punctualAndRecurring.filter(row => row.status === "concluida")
        .map(row => taskMarkup(row, aquariumsById.get(row.aquario_id)?.nome, false)),
      ...completedOccurrences.map(row => {
        const parent = routines.find(routine => routine.id === row.rotina_id);
        return taskMarkup({
          ...parent,
          id: row.rotina_id,
          aquario_id: row.aquario_id,
          titulo: row.titulo_snapshot,
          tipo_rotina: "recorrente",
          status: "concluida"
        }, aquariumsById.get(row.aquario_id)?.nome, true);
      })
    ].join("");

    const taskSections = `${pendingTasks ? `<h4 class="routine-task-group-title">Pendentes</h4>${pendingTasks}` : ""}
      ${completedTasks ? `<h4 class="routine-task-group-title">Concluídas</h4>${completedTasks}` : ""}`;
    events.innerHTML = `<section class="routine-event-section"><h3>TPAs do Dia</h3>${tpaItems || `<p class="muted">Nenhuma TPA neste dia.</p>`}</section>
      <section class="routine-event-section"><h3>Tarefas do Dia</h3>${taskSections || `<p class="muted">Nenhuma tarefa neste dia.</p>`}</section>`;
  };

  function taskMarkup(row, aquariumName, historical) {
    const completed = row.status === "concluida";
    const name = row.titulo;
    return `<article class="routine-event-card${completed ? " is-completed" : ""}">
      <div class="routine-task-copy"><strong>${esc(name)}</strong>
        <small>${esc(aquariumName || "Geral / Todos os Aquários")}</small>
        ${row.observacoes ? `<p>${esc(row.observacoes)}</p>` : ""}
        ${row.tipo_rotina === "recorrente" ? `<span class="routine-repeat-badge" title="Tarefa recorrente"><i class="fa-solid fa-rotate"></i> ${Number(row.frequencia_valor) || ""} ${esc(frequencyLabels[row.frequencia_unidade] || "")}</span>` : ""}
      </div>
      <div class="routine-event-actions">
        ${!completed && !historical ? `<button type="button" class="icon-btn" data-complete-routine="${esc(row.id)}" aria-label="Concluir ${esc(name)}" title="Concluir"><i class="fa-regular fa-circle-check"></i></button>` : ""}
        <button type="button" class="icon-btn" data-view-task="${esc(row.id)}" aria-label="Visualizar ${esc(name)}" title="Visualizar"><span class="aquarium-icon routine-icon-view" aria-hidden="true"></span></button>
      </div>
    </article>`;
  }

  const refresh = async () => {
    await loadData();
    renderStatus();
    renderCalendar();
    renderDayEvents();
  };

  const openTpaModal = ({ aquariumId = filterAquariumId, date = selectedDate } = {}) => {
    const defaultAquariumId = activeAquariums().some(aquarium => aquarium.id === aquariumId)
      ? aquariumId
      : activeAquariums()[0]?.id || "";
    const content = `<form class="routine-modal-form" id="routine-tpa-form">
      <label class="field"><span>Aquário</span><select name="aquario_id" required>
        <option value="">Selecione um aquário        </option>${activeAquariums().map(aquarium =>
      `<option value="${esc(aquarium.id)}" ${aquarium.id === defaultAquariumId ? "selected" : ""}>${esc(aquarium.nome)}</option>`).join("")}
      </select></label>
      <label class="field"><span>Data da TPA</span><input name="data_referencia" type="date" value="${esc(date)}" required></label>
      <label class="field"><span>Água Substituída (%)</span><input name="percentual_agua_substituida" type="number" min="1" max="100" step="1" required>
        <small id="routine-liters-preview" class="muted">Equivalente a 0,0 litros</small></label>
      <label class="field"><span>Observações</span><input name="observacoes" type="text" placeholder="Ex.: Sifonagem + Prime"></label>
      <div class="form-actions"><button class="btn" type="button" data-close>Cancelar</button>
        <button class="btn primary" type="submit">Salvar</button></div>
    </form>`;
    const container = modal("Registrar TPA", content);
    container.classList.add("routine-modalback");
    const form = container.querySelector("form");
    const aquariumField = form.elements.namedItem("aquario_id");
    const percentField = form.elements.namedItem("percentual_agua_substituida");
    const preview = container.querySelector("#routine-liters-preview");
    const updatePreview = () => {
      const aquarium = aquariums.find(item => item.id === aquariumField.value);
      const liters = Number(aquarium?.litragem_bruta || 0) * Number(percentField.value || 0) / 100;
      preview.textContent = `Equivalente a ${formatLiters(liters)} litros`;
    };
    aquariumField.addEventListener("change", updatePreview);
    percentField.addEventListener("input", updatePreview);
    form.addEventListener("submit", async event => {
      event.preventDefault();
      if (!form.reportValidity()) return;
      const saveButton = form.querySelector('[type="submit"]');
      saveButton.disabled = true;
      saveButton.innerHTML = `<span class="spinner" aria-hidden="true"></span> Salvando...`;
      try {
        await run(async () => {
          const { error } = await supabase.from("rotinas").insert({
            tipo_rotina: "tpa",
            aquario_id: aquariumField.value,
            titulo: "TPA - Troca Parcial de Água",
            percentual_agua_substituida: Number(percentField.value),
            data_referencia: form.elements.namedItem("data_referencia").value,
            observacoes: form.elements.namedItem("observacoes").value.trim() || null
          });
          if (error) throw error;
          container.remove();
          toast("TPA registrada.");
          await refresh();
        });
      } catch {
        // run() já apresenta o erro ao usuário.
      } finally {
        if (saveButton.isConnected) {
          saveButton.disabled = false;
          saveButton.textContent = "Salvar";
        }
      }
    });
    updatePreview();
  };

  const openTaskModal = ({ date = selectedDate, routine = null, mode = "create" } = {}) => {
    const viewing = mode === "view";
    const editing = mode === "edit";
    const content = `<form class="routine-modal-form" id="routine-task-form">
      ${routine ? `<div class="routine-task-header"><strong>Tarefa: ${routine.tipo_rotina === "recorrente" ? "Recorrente" : "Pontual"}</strong>
        <div class="routine-task-header-actions">
          ${viewing ? `<button type="button" class="icon-btn" data-edit-task aria-label="Editar tarefa" title="Editar"><span class="aquarium-icon aquarium-icon-edit" aria-hidden="true"></span></button>` : ""}
          <button type="button" class="icon-btn danger" data-delete-task aria-label="Excluir tarefa" title="Excluir"><span class="aquarium-icon aquarium-icon-delete" aria-hidden="true"></span></button>
        </div></div>` : `<div class="routine-type-toggle" role="group" aria-label="Tipo de tarefa">
        <button type="button" class="is-active" data-task-type="pontual" aria-pressed="true">Pontual</button>
        <button type="button" data-task-type="recorrente" aria-pressed="false">Recorrente</button>
      </div>`}
      <label class="field"><span>Aquário</span><select name="aquario_id">
        <option value="">Geral / Todos os Aquários</option>${aquariums.map(aquarium =>
      `<option value="${esc(aquarium.id)}" ${aquarium.id === filterAquariumId ? "selected" : ""}>${esc(aquarium.nome)}</option>`).join("")}
      </select></label>
      <label class="field"><span>Nome da Tarefa</span><input name="titulo" type="text" maxlength="100" required>
        <small class="muted"><span id="routine-title-count">0/100</span></small></label>
      <label class="field" data-task-date-field><span>Data</span><input name="pontual_date" type="date" value="${esc(date)}" required></label>
      <div class="routine-recurring-fields" data-recurring-fields hidden>
        <div class="routine-date-row">
          <label class="field"><span>Data de Início</span><input name="recurring_date" type="date" value="${esc(date)}" disabled></label>
          <label class="field"><span>Fim</span><input name="recurring_end" type="date" min="${esc(date)}" disabled></label>
        </div>
        <div class="routine-frequency-row"><span>Repetir a cada:</span>
          <input name="frequencia_valor" type="number" min="1" max="365" value="1" required disabled aria-label="Número de repetições">
          <select name="frequencia_unidade" required disabled aria-label="Unidade de repetição">
            <option value="diaria">Diária</option><option value="semanal">Semanal</option>
            <option value="mensal">Mensal</option><option value="anual">Anual</option>
          </select>
        </div>
      </div>
      <label class="field"><span>Descrição</span><textarea name="descricao" maxlength="1000" rows="4"></textarea>
        <small class="muted"><span id="routine-description-count">0/1000</span></small></label>
      ${viewing ? "" : `<div class="form-actions"><button class="btn" type="button" data-close>Cancelar</button>
        <button class="btn primary" type="submit">Salvar</button></div>`}
    </form>`;
    const container = modal(viewing ? "Visualizando tarefa" : editing ? "Editando tarefa" : "Criar Tarefa", content);
    container.classList.add("routine-modalback");
    const form = container.querySelector("form");
    let taskType = routine?.tipo_rotina || "pontual";
    const recurringFields = form.querySelector("[data-recurring-fields]");
    const punctualDate = form.elements.namedItem("pontual_date");
    const recurringDate = form.elements.namedItem("recurring_date");
    const recurringEnd = form.elements.namedItem("recurring_end");
    const frequencyValue = form.elements.namedItem("frequencia_valor");
    const frequencyUnit = form.elements.namedItem("frequencia_unidade");
    const aquariumField = form.elements.namedItem("aquario_id");
    const titleInput = form.elements.namedItem("titulo");
    const descriptionInput = form.elements.namedItem("descricao");
    const setTaskType = type => {
      taskType = type;
      for (const button of form.querySelectorAll("[data-task-type]")) {
        const selected = button.dataset.taskType === type;
        button.classList.toggle("is-active", selected);
        button.setAttribute("aria-pressed", String(selected));
      }
      recurringFields.hidden = type !== "recorrente";
      form.querySelector("[data-task-date-field]").hidden = type === "recorrente";
      punctualDate.disabled = viewing || type !== "pontual";
      punctualDate.required = type === "pontual";
      recurringDate.disabled = viewing || type !== "recorrente";
      recurringDate.required = type === "recorrente";
      recurringEnd.disabled = viewing || type !== "recorrente";
      frequencyValue.disabled = viewing || type !== "recorrente";
      frequencyUnit.disabled = viewing || type !== "recorrente";
    };
    form.querySelectorAll("[data-task-type]").forEach(button => {
      button.addEventListener("click", () => setTaskType(button.dataset.taskType));
    });
    if (routine) {
      aquariumField.value = routine.aquario_id || "";
      titleInput.value = routine.titulo;
      descriptionInput.value = routine.observacoes || "";
      punctualDate.value = routine.data_referencia;
      recurringDate.value = routine.data_referencia;
      recurringEnd.value = routine.data_fim || "";
      recurringEnd.min = routine.data_referencia;
      frequencyValue.value = routine.frequencia_valor || 1;
      frequencyUnit.value = routine.frequencia_unidade || "diaria";
    }
    aquariumField.disabled = viewing;
    titleInput.disabled = viewing;
    descriptionInput.disabled = viewing;
    container.querySelector("#routine-title-count").textContent = `${titleInput.value.length}/100`;
    container.querySelector("#routine-description-count").textContent = `${descriptionInput.value.length}/1000`;
    titleInput.addEventListener("input", () => {
      container.querySelector("#routine-title-count").textContent = `${titleInput.value.length}/100`;
    });
    descriptionInput.addEventListener("input", () => {
      container.querySelector("#routine-description-count").textContent = `${descriptionInput.value.length}/1000`;
    });
    recurringDate.addEventListener("change", () => { recurringEnd.min = recurringDate.value; });
    container.querySelector("[data-edit-task]")?.addEventListener("click", async () => {
      if (!await confirmAction("Editar esta tarefa alterará todos os eventos da série. Datas removidas da programação serão excluídas, inclusive as concluídas. Continuar?", "Continuar")) return;
      container.remove();
      openTaskModal({ routine, mode: "edit" });
    });
    container.querySelector("[data-delete-task]")?.addEventListener("click", async () => {
      if (!await confirmAction("Esta ação não pode ser desfeita. Todos os eventos da série, inclusive os concluídos, serão excluídos. Continuar?")) return;
      void run(async () => {
        const { data, error } = await supabase.from("rotinas").delete().eq("id", routine.id).select("id");
        if (error) throw error;
        if (!data?.length) throw new Error("A tarefa não foi encontrada ou você não tem permissão para excluí-la.");
        container.remove();
        toast("Tarefa excluída.");
        await refresh();
      }).catch(() => {});
    });
    form.addEventListener("submit", async event => {
      event.preventDefault();
      if (viewing) return;
      if (!form.reportValidity()) return;
      const saveButton = form.querySelector('[type="submit"]');
      saveButton.disabled = true;
      saveButton.innerHTML = `<span class="spinner" aria-hidden="true"></span> Salvando...`;
      try {
        await run(async () => {
          const payload = {
            tipo_rotina: taskType,
            aquario_id: aquariumField.value || null,
            titulo: titleInput.value.trim(),
            data_referencia: taskType === "pontual" ? punctualDate.value : recurringDate.value,
            observacoes: descriptionInput.value.trim() || null
          };
          if (taskType === "recorrente") {
            payload.frequencia_valor = Number(frequencyValue.value);
            payload.frequencia_unidade = frequencyUnit.value;
            payload.data_fim = recurringEnd.value || null;
          }
          const { error } = editing
            ? await supabase.rpc("editar_rotina_tarefa", {
              p_rotina_id: routine.id,
              p_titulo: payload.titulo,
              p_aquario_id: payload.aquario_id,
              p_data_referencia: payload.data_referencia,
              p_data_fim: payload.data_fim || null,
              p_frequencia_valor: payload.frequencia_valor || null,
              p_frequencia_unidade: payload.frequencia_unidade || null,
              p_observacoes: payload.observacoes
            })
            : await supabase.from("rotinas").insert(payload);
          if (error) throw error;
          container.remove();
          toast(editing ? "Tarefa atualizada." : "Tarefa criada.");
        if (!editing) window.mobilePush?.created("rotinas");
          await refresh();
        });
      } catch {
        // run() já apresenta o erro ao usuário.
      } finally {
        if (saveButton.isConnected) {
          saveButton.disabled = false;
          saveButton.textContent = "Salvar";
        }
      }
    });
    setTaskType(taskType);
  };

  root.addEventListener("change", event => {
    if (event.target === aquariumFilter) {
      filterAquariumId = aquariumFilter.value;
      renderStatus();
      renderCalendar();
      renderDayEvents();
    }
  });
  root.addEventListener("click", async event => {
    const target = event.target.closest("button");
    if (!target) return;
    if (target.dataset.quickAdd) {
      root.querySelector("#routine-menu").open = false;
      if (target.dataset.quickAdd === "tpa") openTpaModal({ date: selectedDate });
      else openTaskModal({ date: selectedDate });
    } else if (target.dataset.calendarDate) {
      selectedDate = target.dataset.calendarDate;
      renderCalendar();
      renderDayEvents();
    } else if (target.dataset.monthShift) {
      const day = selectedDate.slice(-2);
      const month = new Date(`${selectedDate}T12:00:00`);
      month.setDate(1);
      month.setMonth(month.getMonth() + Number(target.dataset.monthShift));
      const lastDay = new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate();
      selectedDate = `${monthDate(month.getFullYear(), month.getMonth(), Math.min(Number(day), lastDay))}`;
      displayedMonth = month;
      renderCalendar();
      renderDayEvents();
    } else if (target.dataset.registerForecast) {
      openTpaModal({ aquariumId: target.dataset.registerForecast, date: selectedDate });
    } else if (target.dataset.viewTask) {
      const routine = routines.find(row => row.id === target.dataset.viewTask && row.tipo_rotina !== "tpa");
      if (!routine) {
        toast("Tarefa não encontrada.");
        return;
      }
      openTaskModal({ routine, mode: "view" });
    } else if (target.dataset.completeRoutine) {
      void run(async () => {
        const { error } = await supabase.rpc("concluir_rotina_tarefa", {
          p_rotina_id: target.dataset.completeRoutine,
          p_data_conclusao: localDate(),
          p_data_prevista: selectedDate
        });
        if (error) throw error;
        toast("Tarefa concluída.");
        await refresh();
      }).catch(() => {});
    } else if (target.dataset.deleteRoutine) {
      if (!await confirmAction("Excluir este registro?")) return;
      void run(async () => {
        const { data, error } = await supabase.from("rotinas").delete()
          .eq("id", target.dataset.deleteRoutine).select("id");
        if (error) throw error;
        if (!data?.length) throw new Error("A rotina não foi encontrada ou você não tem permissão para excluí-la.");
        toast("Registro excluído.");
        await refresh();
      }).catch(() => {});
    }
  });

  try {
    await refresh();
  } catch (error) {
    console.error(error);
    toast(error.message || "Não foi possível carregar as rotinas.");
    throw error;
  }
}
