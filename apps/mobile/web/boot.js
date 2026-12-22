// Écran de démarrage retiré à la première image de l'app, puis mise en cache pour les ouvertures suivantes.
if ("serviceWorker" in navigator && !/admin/.test(location.hostname)) {
  // Une nouvelle version vient de s'installer : on l'affiche seule, sans jamais couper une saisie.
  const old = navigator.serviceWorker.controller;
  let used = false, ready = false, away = 0;
  for (const e of ["pointerdown", "keydown"]) addEventListener(e, () => { used = true; }, { capture: true, once: true });
  navigator.serviceWorker.addEventListener("controllerchange", () => {
    if (!old || ready) return; // Première visite : la page est déjà à jour.
    ready = true;
    if (!used) location.reload();
  });
  document.addEventListener("visibilitychange", async () => {
    if (document.hidden) { away = Date.now(); return; }
    // Cinq minutes : assez pour aller chercher un code dans ses e-mails sans perdre l'inscription en cours.
    const long = away && Date.now() - away > 300000;
    if (long && ready) { location.reload(); return; }
    // App restée ouverte en arrière-plan : elle ne chercherait jamais de mise à jour d'elle-même.
    if (long) (await navigator.serviceWorker.getRegistration())?.update().catch(() => {});
  });
}
window.addEventListener("flutter-first-frame", () => {
  document.getElementById("boot")?.remove();
  // Le back-office n'a pas de cache : il doit toujours montrer la dernière version.
  if (!("serviceWorker" in navigator) || /admin/.test(location.hostname)) return;
  setTimeout(async () => {
    try {
      await navigator.serviceWorker.register("/pv-worker.js", { updateViaCache: "none" });
      const reg = await navigator.serviceWorker.ready;
      reg.active.postMessage(performance.getEntriesByType("resource").map((e) => e.name));
    } catch (_) { /* Navigation privée ou stockage refusé : l'app marche sans cache. */ }
  }, 3000);
}, { once: true });
