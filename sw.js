const CACHE = "controle-aquario-v40";
const SHELL = [
  "./",
  "./index.html",
  "./manifest.json",
  "./icons/icon.svg",
  "./icons/edit.svg",
  "./icons/delete.svg",
  "./css/style.css",
  "./css/fauna.css",
  "./js/app.js",
  "./js/supabaseClient.js",
  "./js/modules/auth.js",
  "./js/modules/shared.js",
  "./js/modules/aquarios.js",
  "./js/modules/fauna.js",
  "./js/modules/itens.js",
  "./js/modules/patrimonio.js",
  "./js/modules/parametros.js",
  "./js/modules/financeiro.js",
  "./js/modules/rotinas.js",
  "./js/modules/configuracoes.js",
  "./js/modules/notificacoes.js"
];

self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(SHELL.map(path => new Request(path, { cache: "reload" })))));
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
