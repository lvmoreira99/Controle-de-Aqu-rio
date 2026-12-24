import { supabase, friendlyError } from "./supabaseClient.js";
import { RECOVERY_SESSION_KEY, renderAuth } from "./modules/auth.js";
import { renderAquarios } from "./modules/aquarios.js";
import { renderFauna } from "./modules/fauna.js";
import { renderItens } from "./modules/itens.js";
import { renderParametros } from "./modules/parametros.js";
import { renderFinanceiro } from "./modules/financeiro.js";
import { renderRotinas } from "./modules/rotinas.js";
import { renderConfiguracoes } from "./modules/configuracoes.js";
import { initializeNotificationBell } from "./modules/notificacoes.js";

const tabs = [
  ["aquarios", "Aquários", "fa-solid fa-fish"],
  ["fauna", "Fauna e Flora", "fa-solid fa-water"],
  ["parametros", "Parâmetros", "fa-solid fa-flask"]
];
const accountTabs = [
  ["configuracoes", "Minha Conta", "fa-solid fa-user"],
  ["itens", "Itens & Estoque", "fa-solid fa-boxes-stacked"],
  ["rotinas", "Rotinas", "fa-solid fa-calendar-check"],
  ["financeiro", "Financeiro", "fa-solid fa-chart-line"]
];
const renderers = {
  aquarios: renderAquarios,
  fauna: renderFauna,
  itens: renderItens,
  parametros: renderParametros,
  financeiro: renderFinanceiro,
  rotinas: renderRotinas,
  configuracoes: renderConfiguracoes
};
const escapeHtml = value => String(value ?? "").replace(/[&<>"']/g, character => ({
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  '"': "&quot;",
  "'": "&#39;"
}[character]));

export const state = { user: null, profile: null };
let aquariumNavigation = null;
let routineNavigationDate = null;

export function toast(message) {
  const element = document.querySelector("#toast");
  if (!element) return;
  element.className = "toast";
  element.textContent = message;
  window.clearTimeout(element.toastTimer);
  element.toastTimer = window.setTimeout(() => { element.className = ""; }, 4500);
}

export async function run(action) {
  try {
    return await action();
  } catch (error) {
    console.error(error);
    toast(friendlyError(error));
    throw error;
  }
}

export function modal(title, body) {
  const wrapper = document.createElement("div");
  wrapper.className = "modalback";
  wrapper.innerHTML = `<section class="modal" role="dialog" aria-modal="true" aria-label="${escapeHtml(title)}"><div class="modalhead"><h2>${escapeHtml(title)}</h2>
    <button class="btn" data-close aria-label="Fechar">✕</button></div>${body}</section>`;
  wrapper.addEventListener("click", event => {
    if (event.target === wrapper || event.target.closest("[data-close]")) wrapper.remove();
  });
  wrapper.addEventListener("keydown", event => {
    if (event.key === "Escape" && !event.defaultPrevented && !wrapper.querySelector('[aria-expanded="true"],dialog[open]')) wrapper.remove();
  });
  document.body.append(wrapper);
  wrapper.querySelector("[data-close]")?.focus?.({ preventScroll: true });
  wrapper.querySelector(".modal").scrollTop = 0;
  return wrapper;
}

let refreshId = 0;
export async function refresh() {
  const id = ++refreshId;
  const { data: { session }, error: sessionError } = await supabase.auth.getSession();
  if (id !== refreshId) return;
  if (sessionError) {
    toast(friendlyError(sessionError));
    return;
  }
  const user = session?.user || null;
  if (state.user?.id !== user?.id) state.profile = null;
  state.user = user;
  if (!user) {
    aquariumNavigation = null;
    sessionStorage.removeItem(RECOVERY_SESSION_KEY);
    state.profile = null;
    initializeNotificationBell();
    renderAuth();
    return;
  }

  if (sessionStorage.getItem(RECOVERY_SESSION_KEY) === user.id) {
    aquariumNavigation = null;
    renderAuth(false, {}, "recovery");
    return;
  }
  sessionStorage.removeItem(RECOVERY_SESSION_KEY);

  const { data: profile, error } = await supabase.from("profiles").select("*").eq("id", user.id).single();
  if (id !== refreshId) return;
  if (error) {
    toast(friendlyError(error));
    return;
  }
  if (sessionStorage.getItem(RECOVERY_SESSION_KEY) === user.id) {
    renderAuth(false, {}, "recovery");
    return;
  }
  state.profile = profile;
  if (profile.status_conta && profile.status_conta !== "ativo") {
    await supabase.auth.signOut();
    state.user = null;
    toast("Esta conta está inativa. Entre em contato com o suporte.");
    renderAuth();
    return;
  }
  if (!profile.cadastro_completo) {
    renderAuth(true, profile, user.app_metadata?.provider === "google" ? "google" : "profile");
    return;
  }
  await renderShell(location.hash.slice(1) || "aquarios");
}

export function navigateToAquarium(tab, aquariumId) {
  aquariumNavigation = { tab, aquariumId };
  location.hash = tab;
}

export function navigateToRoutine(date) {
  routineNavigationDate = date;
  if (location.hash === "#rotinas") {
    renderShell("rotinas").catch(error => {
      console.error(error);
      toast(friendlyError(error));
    });
  } else {
    location.hash = "rotinas";
  }
}

async function renderShell(tab) {
  if (!renderers[tab]) tab = "aquarios";
  if (!state.user || !state.profile?.cadastro_completo || sessionStorage.getItem(RECOVERY_SESSION_KEY) === state.user.id) return;
  const aquariumId = aquariumNavigation?.tab === tab ? aquariumNavigation.aquariumId : "";
  aquariumNavigation = null;
  const routineDate = tab === "rotinas" ? routineNavigationDate : null;
  routineNavigationDate = null;
  const renderNavigation = () => tabs.map(([id, label, icon]) =>
    `<button class="navbtn ${id === tab ? "active" : ""}" data-tab="${id}">
      <i class="${icon}"></i>${label}</button>`).join("");
  const app = document.querySelector("#app");
  app.innerHTML = `<div class="shell"><header class="top">
    <div class="brand"><i class="fa-solid fa-fish-fins"></i> Controle de Aquário</div>
    <div class="topright">
      <button class="btn notification-bell" id="notification-bell" aria-label="Notificações">
        <i class="fa-solid fa-bell"></i><span id="notification-count" class="notification-count" hidden>0</span>
      </button>
      <details class="account-menu" id="account-menu">
        <summary class="btn account-menu-toggle" title="Conta" aria-label="Conta"><i class="fa-solid fa-gear"></i></summary>
        <div class="account-dropdown">
          ${accountTabs.map(([id, label, icon]) =>
    `<button class="account-menu-item ${id === tab ? "active" : ""}" data-tab="${id}">
            <i class="${icon}"></i>${label}</button>`).join("")}
          <button class="account-menu-item account-menu-signout" id="signout"><i class="fa-solid fa-right-from-bracket"></i>Sair</button>
        </div>
      </details>
    </div></header>
    <div class="layout"><aside class="side">${renderNavigation()}</aside><main id="view"></main>
      <nav class="bottom">${renderNavigation()}</nav></div></div>`;

  document.querySelectorAll("[data-tab]").forEach(button => {
    button.onclick = () => {
      document.querySelector("#account-menu").open = false;
      location.hash = button.dataset.tab;
    };
  });
  document.querySelector("#signout").onclick = () => run(async () => {
    await window.mobilePush?.logout();
    const { error } = await supabase.auth.signOut(window.mobilePush ? { scope:"local" } : undefined);
    if (error) throw error;
    state.user = null;
    state.profile = null;
    initializeNotificationBell();
    renderAuth();
  }).catch(() => {});
  initializeNotificationBell();
  window.mobilePush?.login(state.user.id);
  void run(() => renderers[tab](tab === "rotinas" ? routineDate : aquariumId)).catch(() => {});
}

const dropdowns = ["#account-menu", "#routine-menu"];
window.addEventListener("click", event => {
  for (const selector of dropdowns) {
    const menu = document.querySelector(selector);
    if (menu?.open && !menu.contains(event.target)) menu.open = false;
  }
});
window.addEventListener("keydown", event => {
  if (event.key !== "Escape") return;
  for (const selector of dropdowns) {
    const menu = document.querySelector(selector);
    if (menu?.open) {
      menu.open = false;
      menu.querySelector("summary").focus({ preventScroll: true });
    }
  }
});
window.addEventListener("hashchange", () => {
  if (state.user && sessionStorage.getItem(RECOVERY_SESSION_KEY) !== state.user.id) renderShell(location.hash.slice(1)).catch(error => {
    console.error(error);
    toast(friendlyError(error));
  });
});
supabase.auth.onAuthStateChange((event, session) => {
  // A chamada explícita de refresh abaixo já lê a sessão inicial.
  if (event === "INITIAL_SESSION") return;
  if (event === "PASSWORD_RECOVERY" && session?.user?.id) {
    sessionStorage.setItem(RECOVERY_SESSION_KEY, session.user.id);
  } else if (event === "SIGNED_OUT") {
    window.mobilePush?.signedOut();
    sessionStorage.removeItem(RECOVERY_SESSION_KEY);
  }
  window.setTimeout(() => refresh().catch(error => {
    console.error(error);
    toast(friendlyError(error));
  }), 0);
});
if (!window.Capacitor?.isNativePlatform?.() && "serviceWorker" in navigator) {
  let hadController = Boolean(navigator.serviceWorker.controller);
  navigator.serviceWorker.addEventListener("controllerchange", () => {
    if (hadController) window.location.reload();
    else hadController = true;
  });
  window.addEventListener("load", async () => {
    try {
      const registration = await navigator.serviceWorker.register("./sw.js", { updateViaCache: "none" });
      await registration.update();
    } catch (error) {
      console.error("Falha ao verificar atualizações do aplicativo:", error);
    }
  });
}
refresh().catch(error => {
  console.error(error);
  toast(friendlyError(error));
});
