import { supabase } from "../supabaseClient.js";
import { modal, navigateToRoutine, state, toast } from "../app.js";
import { dateBR, esc } from "./shared.js";

let refreshTimer;
let knownNotificationIds = new Set();
let hasLoaded = false;
let currentUserId;

const cutoff = () => new Date(Date.now() - 7 * 86400000).toISOString();

async function loadNotifications() {
  const notifications = [];
  const since = cutoff();
  const pageSize = 200;
  for (let start = 0; ; start += pageSize) {
    const { data, error } = await supabase.from("notificacoes")
      .select("*").gte("created_at", since)
      .order("created_at", { ascending: false }).order("id", { ascending: false })
      .range(start, start + pageSize - 1);
    if (error) throw error;
    notifications.push(...data);
    if (data.length < pageSize) return notifications;
  }
}

function updateBadge(count) {
  const badge = document.querySelector("#notification-count");
  if (!badge) return;
  badge.textContent = count > 99 ? "99+" : String(count);
  badge.hidden = count === 0;
  const button = document.querySelector("#notification-bell");
  if (button) button.setAttribute("aria-label", `${count} notificações não lidas`);
}

async function refreshBell({ showNewToast = true } = {}) {
  const notifications = await loadNotifications();
  const unread = notifications.filter(notification => !notification.read_at);
  if (hasLoaded && showNewToast) {
    unread.filter(notification => !knownNotificationIds.has(notification.id))
      .forEach(notification => toast(notification.mensagem));
  }
  notifications.forEach(notification => knownNotificationIds.add(notification.id));
  hasLoaded = true;
  updateBadge(unread.length);
  return notifications;
}

function notificationDestination(notification) {
  if (notification.tipo === "rotina_prevista" && /^\d{4}-\d{2}-\d{2}$/.test(notification.metadata?.date || "")) {
    return { href: "#rotinas", date: notification.metadata.date };
  }
  if (notification.tipo === "sem_medicao") return { href: "#parametros" };
  if (notification.tipo === "parametro_fora_faixa") return { href: "#parametros" };
  if (["estoque_baixo", "unidade_prazo", "item_validade_proxima", "item_validade_hoje"].includes(notification.tipo)) {
    return { href: "#itens" };
  }
  if (notification.tipo === "ciclagem_concluida") return { href: "#aquarios" };
  return null;
}

function notificationCard(notification) {
  const destination = notificationDestination(notification);
  const icon = {
    rotina_prevista: "fa-calendar-check",
    parametro_fora_faixa: "fa-flask",
    estoque_baixo: "fa-boxes-stacked",
    unidade_prazo: "fa-wrench",
    item_validade_proxima: "fa-box",
    item_validade_hoje: "fa-box",
    ciclagem_concluida: "fa-fish"
  }[notification.tipo] || "fa-bell";
  const text = `<span class="notification-icon" aria-hidden="true"><i class="fa-solid ${icon}"></i></span>
    <strong>${esc(notification.titulo)}</strong>
    <small>${dateBR(notification.created_at)}</small>
    <p>${esc(notification.mensagem)}</p>`;
  const content = destination
    ? `<a class="notification-content" href="${destination.href}"${destination.date ? ` data-routine-date="${esc(destination.date)}"` : ""}>${text}</a>`
    : `<div class="notification-content">${text}</div>`;
  return `<article class="notification-item ${notification.read_at ? "read" : "unread"}">
    ${content}
    <div class="notification-actions">
      ${notification.read_at ? `<span class="notification-read">✓ Lida</span>` :
    `<button type="button" class="btn notification-mark" data-read="${esc(notification.id)}">✓ Marcar como lida</button>`}
      <button type="button" class="icon-btn danger" data-delete-notification="${esc(notification.id)}" aria-label="Excluir notificação" title="Excluir notificação"><i class="fa-solid fa-trash"></i></button>
    </div>
  </article>`;
}

async function openNotificationCenter() {
  let notifications = await refreshBell({ showNewToast: false });
  let filter = "unread";
  const container = modal("Notificações", `<div class="notification-center"></div>`);
  const content = container.querySelector(".notification-center");

  const render = () => {
    const unread = notifications.filter(notification => !notification.read_at);
    const read = notifications.filter(notification => notification.read_at);
    const active = filter === "history" ? [] : filter === "all" ? notifications : unread;
    const history = filter === "all" ? [] : read;
    content.innerHTML = `<div class="notification-header">
      <span class="notification-new">${unread.length} ${unread.length === 1 ? "nova" : "novas"}</span>
      <button type="button" class="notification-mark-all" data-read-all ${unread.length ? "" : "disabled"}>✓ Marcar tudo como lido</button>
    </div>
    <div class="notification-tabs" role="group" aria-label="Filtrar notificações">
      <button type="button" data-filter="unread" aria-pressed="${filter === "unread"}">Não lidas (${unread.length})</button>
      <button type="button" data-filter="all" aria-pressed="${filter === "all"}">Todas</button>
      <button type="button" data-filter="history" aria-pressed="${filter === "history"}">Histórico</button>
    </div>
    ${active.length ? `<div class="notification-list">${active.map(notificationCard).join("")}</div>` : ""}
    ${history.length ? `<h3 class="notification-history-title">Histórico recente</h3><div class="notification-list">${history.map(notificationCard).join("")}</div>` : ""}
    ${!active.length && !history.length ? `<p class="empty">Nenhuma notificação neste filtro.</p>` : ""}`;
  };

  content.addEventListener("click", async event => {
    const filterButton = event.target.closest("[data-filter]");
    if (filterButton) {
      filter = filterButton.dataset.filter;
      render();
      return;
    }
    const link = event.target.closest(".notification-content[href]");
    if (link) {
      if (event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      container.remove();
      if (link.dataset.routineDate) {
        event.preventDefault();
        navigateToRoutine(link.dataset.routineDate);
      }
      return;
    }
    const readButton = event.target.closest("[data-read]");
    const deleteButton = event.target.closest("[data-delete-notification]");
    const readAllButton = event.target.closest("[data-read-all]");
    const button = readButton || deleteButton || readAllButton;
    if (!button) return;
    button.disabled = true;
    try {
      let result;
      if (deleteButton) {
        result = await supabase.from("notificacoes").delete().eq("id", deleteButton.dataset.deleteNotification).select("id");
      } else {
        let query = supabase.from("notificacoes").update({ read_at: new Date().toISOString() });
        query = readButton ? query.eq("id", readButton.dataset.read) : query.is("read_at", null).gte("created_at", cutoff());
        result = await (readButton ? query.select("id") : query);
      }
      if (result.error) throw result.error;
      if ((readButton || deleteButton) && !result.data?.length) {
        throw new Error("Notificação não encontrada ou sem permissão.");
      }
      notifications = await refreshBell({ showNewToast: false });
      render();
    } catch (error) {
      console.error(error);
      toast(error.message || "Não foi possível atualizar a notificação.");
      button.disabled = false;
    }
  });
  render();
}

export function initializeNotificationBell() {
  clearInterval(refreshTimer);
  const button = document.querySelector("#notification-bell");
  const userId = state.user?.id;
  if (userId !== currentUserId) {
    knownNotificationIds.clear();
    hasLoaded = false;
    currentUserId = userId;
  }
  if (!button || !userId) return;
  button.onclick = async () => {
    button.disabled = true;
    try {
      await openNotificationCenter();
    } catch (error) {
      console.error(error);
      toast(error.message || "Não foi possível carregar as notificações.");
    } finally {
      button.disabled = false;
    }
  };
  refreshTimer = window.setInterval(() => {
    refreshBell().catch(error => console.error("Falha ao atualizar notificações:", error));
  }, 60000);
  refreshBell({ showNewToast: false }).catch(error => {
    console.error(error);
    toast("Não foi possível carregar as notificações.");
  });
}
