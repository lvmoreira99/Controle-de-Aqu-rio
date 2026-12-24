const CACHE = "controle-aquario-v91";
const SHELL = [
  "./",
  "./index.html",
  "./manifest.json",
  "./icons/icon.svg",
  "./icons/logo.svg",
  "./icons/edit.svg",
  "./icons/delete.svg",
  "./icons/add-purchase.svg",
  "./icons/view.svg",
  "./icons/camera.svg",
  "./icons/filter.svg",
  "./icons/filter-off.svg",
  "./css/style.css",
  "./css/theme.css",
  "./icons/correntes.svg",
  "./js/theme.js",
  "./js/modules/cards.js",
  "./js/modules/confirm.js",
  "./css/fauna.css",
  "./js/app.js",
  "./js/supabaseClient.js",
  "./js/modules/auth.js",
  "./js/modules/shared.js",
  "./js/modules/aquarios.js",
  "./js/modules/fauna.js",
  "./js/modules/itens.js",
  "./js/modules/parametros.js",
  "./js/modules/financeiro.js",
  "./js/modules/rotinas.js",
  "./js/modules/configuracoes.js",
  "./js/modules/notificacoes.js"
];
const SHELL_URLS = new Set(SHELL.map(path => new URL(path, self.registration.scope).href));

self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(SHELL.map(path => new Request(path, { cache: "reload" })))));
  self.skipWaiting();
});

self.addEventListener("activate", event => {
  event.waitUntil(
    Promise.all([
      caches.keys().then(keys =>
        Promise.all(keys.filter(key => key.startsWith("controle-aquario-") && key !== CACHE).map(key => caches.delete(key)))
      ),
      self.clients.claim()
    ])
  );
});

self.addEventListener("fetch", event => {
  if (event.request.method !== "GET" || !SHELL_URLS.has(event.request.url)) return;
  event.respondWith((async () => {
    let response;
    try {
      response = await fetch(event.request, { cache: "no-cache" });
    } catch (error) {
      const cached = await caches.match(event.request);
      if (cached) return cached;
      throw error;
    }
    if (response.ok) {
      try {
        const cache = await caches.open(CACHE);
        await cache.put(event.request, response.clone());
      } catch (error) {
        console.error("Não foi possível atualizar o cache offline:", error);
      }
    }
    return response;
  })());
});
