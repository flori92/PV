// Page chargée par les apps Android et iOS : YouTube refuse un lecteur dont la page ne s'identifie pas (erreur 153).
const v = new URLSearchParams(location.search).get('v') || '';
if (/^[\w-]{11}$/.test(v)) {
  const f = document.createElement('iframe');
  f.referrerPolicy = 'strict-origin-when-cross-origin';
  f.allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen';
  f.src = 'https://www.youtube-nocookie.com/embed/' + v + '?autoplay=1&playsinline=1&rel=0';
  document.body.append(f);
}
