// Turnstile (Cloudflare) : un jeton à usage unique par inscription, connexion ou mot de passe oublié.
// La clé ci-dessous est publique ; le contrôle est fait par Supabase Auth avec la clé secrète.
(function () {
  var SITEKEY = '0x4AAAAAAG6QT0P0uezd6bYY';
  var loading = null;
  function load() {
    if (window.turnstile) return Promise.resolve();
    return loading = loading || new Promise(function (ok, ko) {
      var s = document.createElement('script');
      s.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
      s.onload = function () { ok(); };
      s.onerror = function () { loading = null; s.remove(); ko(new Error('captcha')); };
      document.head.appendChild(s);
    });
  }
  // Rend un jeton, ou une chaîne vide si la vérification échoue ou est fermée : le serveur tranche.
  window.pvCaptcha = function (action, visible) {
    return load().then(function () {
      return new Promise(function (done) {
        var fr = (navigator.language || 'fr').slice(0, 2) !== 'en';
        var veil = document.createElement('div'), box = document.createElement('div'), close = document.createElement('button');
        veil.style.cssText = 'position:fixed;inset:0;z-index:2147483647;display:' + (visible ? 'flex' : 'none') + ';flex-direction:column;gap:12px;align-items:center;justify-content:center;background:rgba(11,16,24,.85)';
        close.textContent = fr ? 'Annuler' : 'Cancel';
        close.style.cssText = 'font:16px sans-serif;padding:12px 20px;min-height:44px;color:#fff;background:transparent;border:1px solid #8a93a6;border-radius:10px;cursor:pointer';
        veil.appendChild(box); veil.appendChild(close); document.body.appendChild(veil);
        var id = null, over = false;
        function end(token) {
          if (over) return;
          over = true;
          clearTimeout(limit);
          try { if (id) window.turnstile.remove(id); } catch (_) { /* déjà retiré */ }
          veil.remove();
          done(token || '');
        }
        var limit = setTimeout(function () { end(''); }, 120000);
        close.onclick = function () { end(''); };
        id = window.turnstile.render(box, {
          sitekey: SITEKEY,
          action: action,
          appearance: visible ? 'always' : 'interaction-only',
          'before-interactive-callback': function () { veil.style.display = 'flex'; },
          callback: end,
          'error-callback': function () { end(''); return true; },
          'timeout-callback': function () { end(''); },
          'unsupported-callback': function () { end(''); },
        });
      });
    }).catch(function () { return ''; });
  };
  // Page captcha.html, ouverte par les apps Android et iOS dans une vue web.
  if (window.PVCaptcha) {
    window.addEventListener('load', function () {
      var action = new URLSearchParams(location.search).get('action');
      window.pvCaptcha(/^[a-z_]{1,32}$/.test(action || '') ? action : 'login', true).then(function (t) { window.PVCaptcha.postMessage(t); });
    });
  }
})();
