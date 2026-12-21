// Research only. No image download, publication or write to the reviewed catalog.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
const read = path => readFileSync(new URL('../' + path, import.meta.url));
const q = process.argv.slice(2).join(' ').trim();
const license = /^https:\/\/creativecommons\.org\/licenses\/by\/(1\.0|2\.0|2\.5|3\.0|4\.0)\/?$/;
if (q === '--check') {
  const seen = new Set();
  for (const p of JSON.parse(read('docs/photo-licenses.json'))) {
    assert.match(p.photo, /^[a-z0-9-]+$/);
    assert.ok(p.title && p.creator && p.id && p.teams.length && !seen.has(p.id));
    seen.add(p.id);
    assert.equal(p.license, 'by');
    assert.equal(license.exec(p.license_url)?.[1], p.license_version);
    assert.match(p.foreign_landing_url, /^https:\/\/(commons\.wikimedia\.org|www\.flickr\.com)\//);
    const bytes = read('apps/mobile/assets/images/poster-' + p.photo + '.webp');
    assert.equal(createHash('sha256').update(bytes).digest('hex'), p.sha256);
  }
  assert.ok(seen.size);
  console.log(seen.size, 'photos vérifiées');
} else {
  assert.ok(q && q.length <= 120, 'node tools/photos.mjs "nom du stade"');
  const url = new URL('https://api.openverse.org/v1/images/');
  url.search = new URLSearchParams({q, license:'by', page_size:'20', mature:'false'});
  const response = await fetch(url, {redirect:'error', signal:AbortSignal.timeout(15000)});
  if (!response.ok) throw Error('Openverse HTTP ' + response.status + ', attendre avant de réessayer');
  const {results} = await response.json();
  const candidates = results.filter(p => p.license === 'by' && license.test(p.license_url)
    && p.creator && !p.mature && ['flickr','wikimedia'].includes(p.source)
    && p.width >= 800 && p.width > p.height && /^https:\/\/(commons\.wikimedia\.org|www\.flickr\.com)\//.test(p.foreign_landing_url))
    .map(({id, title, creator, source, license, license_version, license_url, foreign_landing_url}) =>
      ({id, title, creator, source, license, license_version, license_url, foreign_landing_url}));
  console.log(JSON.stringify({reviewRequired:true, candidates}, null, 2));
}
