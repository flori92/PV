// Installation sur l'écran d'accueil : Chrome et Edge envoient l'invitation avant le chargement de l'app.
window.pvInstall = null;
window.addEventListener('beforeinstallprompt', function (e) { e.preventDefault(); window.pvInstall = e; });
window.addEventListener('appinstalled', function () { window.pvInstall = null; });
window.pvCanPrompt = function () { return !!window.pvInstall; };
window.pvPrompt = function () {
  var e = window.pvInstall;
  if (!e) return Promise.resolve('none');
  window.pvInstall = null;
  e.prompt();
  return e.userChoice.then(function (r) { return r.outcome; });
};
window.pvStandalone = function () { return window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true; };
window.pvIOS = function () { return /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1); };
