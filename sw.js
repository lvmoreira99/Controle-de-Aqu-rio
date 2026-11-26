const CACHE = "controle-aquario-v5";
const SHELL = [
  "./",
  "./index.html",
  "./manifest.json",
  "./icons/icon.svg",
  "./css/style.css",
  "./js/app.js",
  "./js/supabaseClient.js",
  "./js/modules/auth.js",
  "./js/modules/shared.js",
  "./js/modules/aquarios.js",
  "./js/modules/fauna.js",
  "./js/modules/itens.js",
  "./js/modules/parametros.js",
  "./js/modules/financeiro.js",
  "./js/modules/configuracoes.js",
  "./js/modules/notificacoes.js"
];

self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(SHELL)));
  self.skipWaiting();
});

self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys().then(keys =>
      Promise.all(keys.filter(key => key !== CACHE).map(key => caches.delete(key)))
    )
  );
  self.clients.claim();
});

self.addEventListener("fetch", event => {
  if (event.request.method !== "GET" || new URL(event.request.url).origin !== location.origin) return;
  event.respondWith(
    caches.match(event.request).then(cached => cached || fetch(event.request))
  );
});

self.addEventListener("push", event => {
  let payload = {};
  try {
    payload = event.data?.json() || {};
  } catch (error) {
    console.error("Notificação push recebeu conteúdo inválido.", error);
  }
  const title = payload.title || "Controle de Aquário";
  event.waitUntil(
    self.registration.showNotification(title, {
      body: payload.body || "Você tem uma nova notificação.",
      icon: "./icons/icon.svg",
      data: { url: payload.url || "/#aquarios" }
    })
  );
});

self.addEventListener("notificationclick", event => {
  event.notification.close();
  const requested = new URL(event.notification.data?.url || "/#aquarios", self.location.origin);
  const destination = requested.origin === self.location.origin ? requested.href : new URL("/#aquarios", self.location.origin).href;
  event.waitUntil(
    self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(clients => {
      const current = clients.find(client => client.url.startsWith(self.location.origin));
      if (current) {
        current.navigate(destination);
        return current.focus();
      }
      return self.clients.openWindow(destination);
    })
  );
});
