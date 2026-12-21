"""Contrôle la clé secrète Turnstile enregistrée dans Supabase, sans la lire : python tools/check_captcha.py
Un faux jeton est refusé pour « réponse invalide » si la clé est bonne, pour « clé invalide » sinon."""
import json, pathlib, urllib.error, urllib.request

cfg = json.loads((pathlib.Path(__file__).parent.parent / 'apps/mobile/config/production.json').read_text(encoding='utf8'))
key = next(v for n, v in cfg.items() if n != 'SUPABASE_URL' and 'KEY' in n)
body = {'email': 'essai@example.test', 'password': 'essai-inexistant', 'gotrue_meta_security': {'captcha_token': 'XXXX.DUMMY.TOKEN.XXXX'}}
req = urllib.request.Request(cfg['SUPABASE_URL'] + '/auth/v1/token?grant_type=password', json.dumps(body).encode(), {'apikey': key, 'Content-Type': 'application/json'})
try:
    urllib.request.urlopen(req, timeout=30)
    print('Inattendu : connexion acceptée')
except urllib.error.HTTPError as e:
    msg = json.loads(e.read()).get('msg', '')
    print('Clé FAUSSE' if 'invalid-input-secret' in msg else 'Clé BONNE, captcha actif' if 'invalid-input-response' in msg else 'Captcha désactivé' if 'credentials' in msg else msg)
