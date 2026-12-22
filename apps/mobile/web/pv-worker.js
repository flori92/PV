// Cache de l'app : après la première visite, l'ouverture ne dépend plus du réseau.
// Une version complète par publication ; __VERSION__ est remplacé par tools/deploy_web.sh.
const CACHE = "pv-__VERSION__";
const ROOT = new URL("/", self.location.origin).href;
const key = (u) => { const x = new URL(u, ROOT); return x.origin + x.pathname; };
// Photos de stades : déjà gardées 30 jours par le navigateur. Le reste ne fait pas partie de l'app.
const mine = (u) => { const x = new URL(u, ROOT); return x.origin === self.location.origin && !/^\/(stades|alerts)\/|^\/(pv-worker|fan-worker|lecteur|captcha\.html|version\.json)/.test(x.pathname); };

async function put(cache, url) {
  // « no-cache » : le serveur confirme en quelques octets les fichiers inchangés, le moteur n'est pas retéléchargé.
  const r = await fetch(url, { cache: "no-cache" });
  if (!r.ok) return;
  // Pages répond l'accueil pour un fichier disparu : ne jamais le garder à sa place.
  if (url !== ROOT && (r.headers.get("content-type") || "").includes("text/html")) return;
  await cache.put(url, r);
}

self.addEventListener("install", (event) => event.waitUntil((async () => {
  const urls = new Set([ROOT]);
  for (const name of await caches.keys()) if (name.startsWith("pv-")) for (const r of await (await caches.open(name)).keys()) urls.add(r.url);
  const cache = await caches.open(CACHE);
  // Tout ou rien : une coupure fait échouer l'installation et l'ancienne version reste en service.
  await Promise.all([...urls].map((u) => put(cache, u)));
  await self.skipWaiting();
})()));

self.addEventListener("activate", (event) => event.waitUntil((async () => {
  for (const name of await caches.keys()) if (name !== CACHE && (name.startsWith("pv-") || name.startsWith("flutter-"))) await caches.delete(name);
  await self.clients.claim();
})()));

// Première visite : l'app est déjà chargée quand le cache démarre, la page donne la liste de ses fichiers.
self.addEventListener("message", (event) => {
  if (!Array.isArray(event.data)) return;
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    for (const u of new Set(event.data.filter(mine).map(key))) if (!await cache.match(u)) await put(cache, u).catch(() => {});
  })());
});

self.addEventListener("fetch", (event) => {
  const r = event.request;
  if (r.method !== "GET" || r.headers.has("range") || !mine(r.url)) return;
  const home = r.mode === "navigate";
  if (home && new URL(r.url).pathname !== "/") return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE), url = home ? ROOT : key(r.url), hit = await cache.match(url);
    if (hit) return hit;
    const answer = await fetch(r);
    if (answer.ok && !home && !(answer.headers.get("content-type") || "").includes("text/html")) event.waitUntil(cache.put(url, answer.clone()));
    return answer;
  })());
});
