import { supabase, SUPABASE_URL } from "../supabaseClient.js";
import { modal, state, toast } from "../app.js";
import { dateBR, esc, localDate } from "./shared.js";

let refreshTimer;
let knownNotificationIds = new Set();
let hasLoaded = false;
let vapidPublicKey;

const labelAquarium = aquarium => aquarium?.nome || "Aquário removido";

async function loadNotificationData() {
  const [aquariumsResult, rangesResult, measuresResult, stockResult, routinesResult, notificationsResult] = await Promise.all([
    supabase.from("aquarios").select("id,nome,categoria_agua"),
    supabase.from("faixas_ideais_parametros").select("aquario_id,parametro_chave,valor_min,valor_max,ativo").eq("ativo", true),
    supabase.from("parametros_agua").select("*").order("data_hora", { ascending: false }),
    supabase.from("itens").select("id,nome,quantidade_atual,quantidade_minima_alerta").eq("natureza_estoque", "consumivel").neq("status", "descartado"),
    supabase.from("cronogramas_manutencao").select("id,titulo,aquario_id,proxima_execucao").eq("ativo", true).lte("proxima_execucao", localDate()),
    supabase.from("notificacoes").select("*").order("created_at", { ascending: false }).limit(50)
  ]);
  for (const result of [aquariumsResult, rangesResult, measuresResult, stockResult, routinesResult, notificationsResult]) {
    if (result.error) throw result.error;
  }

  const aquariums = aquariumsResult.data || [];
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  const rangesByAquarium = new Map();
  for (const range of rangesResult.data || []) {
    const ranges = rangesByAquarium.get(range.aquario_id) || [];
    ranges.push(range);
    rangesByAquarium.set(range.aquario_id, ranges);
  }

  const latestMeasurement = new Map();
  for (const measurement of measuresResult.data || []) {
    if (!latestMeasurement.has(measurement.aquario_id)) latestMeasurement.set(measurement.aquario_id, measurement);
  }

  const alerts = [];
  for (const [aquariumId, measurement] of latestMeasurement) {
    const outOfRange = (rangesByAquarium.get(aquariumId) || []).filter(range => {
      const value = Number(measurement[range.parametro_chave]);
      return Number.isFinite(value) && (value < Number(range.valor_min) || value > Number(range.valor_max));
    });
    if (outOfRange.length) {
      alerts.push({
        type: "parameter",
        title: `Parâmetro fora da faixa — ${labelAquarium(aquariumById.get(aquariumId))}`,
        message: outOfRange.map(range => `${range.parametro_chave}: ${measurement[range.parametro_chave]} (ideal ${range.valor_min}–${range.valor_max})`).join(" · "),
        href: "#parametros"
      });
    }
  }

  for (const item of stockResult.data || []) {
    if (Number(item.quantidade_atual) <= Number(item.quantidade_minima_alerta)) {
      alerts.push({
        type: "stock",
        title: `Estoque baixo — ${item.nome}`,
        message: `${item.quantidade_atual} em estoque; mínimo de ${item.quantidade_minima_alerta}.`,
        href: "#itens"
      });
    }
  }

  for (const routine of routinesResult.data || []) {
    const daysLate = Math.floor((new Date(`${localDate()}T12:00:00`) - new Date(`${routine.proxima_execucao}T12:00:00`)) / 86400000);
    alerts.push({
      type: "routine",
      title: `Manutenção ${daysLate > 0 ? "atrasada" : "vence hoje"} — ${routine.titulo}`,
      message: `${labelAquarium(aquariumById.get(routine.aquario_id))} · ${dateBR(routine.proxima_execucao)}`,
      href: "#financeiro"
    });
  }

  return {
    aquariums,
    alerts,
    notifications: notificationsResult.data || []
  };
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
  const data = await loadNotificationData();
  const unread = data.notifications.filter(notification => !notification.read_at);
  const newNotifications = unread.filter(notification => !knownNotificationIds.has(notification.id));
  if (hasLoaded && showNewToast && newNotifications.length) {
    newNotifications.forEach(notification => toast(notification.mensagem));
  }
  data.notifications.forEach(notification => knownNotificationIds.add(notification.id));
  hasLoaded = true;
  updateBadge(unread.length + data.alerts.length);
  return data;
}

function notificationCard(notification) {
  return `<article class="notification-item ${notification.read_at ? "read" : "unread"}">
    <div><strong>${esc(notification.titulo)}</strong><p>${esc(notification.mensagem)}</p>
      <small>${dateBR(notification.created_at)}</small></div>
    ${notification.read_at ? "" : `<button class="btn" data-read="${esc(notification.id)}">Marcar lida</button>`}
  </article>`;
}

function alertCard(alert) {
  return `<a class="notification-item notification-alert" href="${alert.href}">
    <div><strong>${esc(alert.title)}</strong><p>${esc(alert.message)}</p><small>Aviso atual</small></div>
  </a>`;
}

async function setPushSubscription(enabled, button) {
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
    throw new Error("Este navegador não oferece suporte a notificações push.");
  }
  if (!window.isSecureContext) {
    throw new Error("Notificações push exigem HTTPS ou localhost seguro.");
  }

  const registration = await navigator.serviceWorker.ready;
  const existing = await registration.pushManager.getSubscription();
  if (!enabled) {
    if (existing) {
      const { error } = await supabase.from("push_subscriptions").delete().eq("endpoint", existing.endpoint);
      if (error) throw error;
      await existing.unsubscribe();
    }
    toast("Notificações push desativadas neste dispositivo.");
    button.textContent = "Ativar push neste dispositivo";
    button.dataset.enabled = "false";
    return;
  }

  if (!vapidPublicKey) {
    const response = await fetch(`${SUPABASE_URL}/functions/v1/dispatch-push`);
    const configuration = await response.json();
    if (!response.ok || typeof configuration.publicKey !== "string") {
      throw new Error(configuration.error || "As notificações push ainda não estão configuradas.");
    }
    vapidPublicKey = configuration.publicKey;
  }
  const permission = Notification.permission === "default"
    ? await Notification.requestPermission()
    : Notification.permission;
  if (permission !== "granted") throw new Error("Permissão para notificações não concedida.");

  const subscription = existing || await registration.pushManager.subscribe({
    userVisibleOnly: true,
    applicationServerKey: Uint8Array.from(
      atob(vapidPublicKey.replace(/-/g, "+").replace(/_/g, "/")),
      character => character.charCodeAt(0)
    )
  });
  const keys = subscription.toJSON().keys;
  if (!keys?.p256dh || !keys.auth) throw new Error("O navegador não forneceu as chaves da assinatura push.");

  const { error } = await supabase.from("push_subscriptions").upsert({
    user_id: state.user.id,
    endpoint: subscription.endpoint,
    p256dh: keys.p256dh,
    auth_key: keys.auth,
    expires_at: subscription.expirationTime ? new Date(subscription.expirationTime).toISOString() : null,
    updated_at: new Date().toISOString()
  }, { onConflict: "endpoint" });
  if (error) throw error;
  toast("Notificações push ativadas neste dispositivo.");
  button.textContent = "Desativar push neste dispositivo";
  button.dataset.enabled = "true";
}

async function openNotificationCenter() {
  const data = await refreshBell({ showNewToast: false });
  const hasPush = "serviceWorker" in navigator && "PushManager" in window;
  const body = `<p class="muted">Avisos atuais de parâmetros, estoque e manutenção, além do histórico de alertas.</p>
    ${hasPush ? `<div class="push-controls"><button class="btn" id="push-toggle" data-enabled="false">Ativar push neste dispositivo</button>
      <span class="muted">Push exige configuração do servidor, permissão do navegador e conexão segura (HTTPS).</span></div>` : ""}
    <div class="notification-list">
      ${data.alerts.map(alertCard).join("")}
      ${data.notifications.map(notificationCard).join("")}
      ${!data.alerts.length && !data.notifications.length ? `<p class="empty">Nenhuma notificação ou alerta no momento.</p>` : ""}
    </div>`;
  const container = modal("Notificações", body);
  const pushButton = container.querySelector("#push-toggle");
  if (pushButton) {
    const currentSubscription = await navigator.serviceWorker.ready.then(registration => registration.pushManager.getSubscription());
    if (currentSubscription) {
      pushButton.textContent = "Desativar push neste dispositivo";
      pushButton.dataset.enabled = "true";
    }
    pushButton.onclick = async () => {
      pushButton.disabled = true;
      try {
        await setPushSubscription(pushButton.dataset.enabled !== "true", pushButton);
      } catch (error) {
        console.error(error);
        toast(error.message || "Não foi possível atualizar as notificações push.");
      } finally {
        pushButton.disabled = false;
      }
    };
  }

  container.querySelectorAll("[data-read]").forEach(button => {
    button.onclick = async () => {
      button.disabled = true;
      const { error } = await supabase.from("notificacoes")
        .update({ read_at: new Date().toISOString() })
        .eq("id", button.dataset.read);
      if (error) {
        console.error(error);
        toast(error.message);
        button.disabled = false;
        return;
      }
      await refreshBell({ showNewToast: false });
      await openNotificationCenter();
      container.remove();
    };
  });
}

export function initializeNotificationBell() {
  clearInterval(refreshTimer);
  const button = document.querySelector("#notification-bell");
  if (!button || !state.user) return;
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
