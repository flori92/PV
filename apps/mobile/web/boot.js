// Écran de démarrage retiré à la première image de l'app, puis mise en cache pour les ouvertures suivantes.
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
