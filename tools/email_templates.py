"""Génère les modèles d'e-mails de Supabase Auth (français puis anglais) : python tools/email_templates.py
Les fichiers vont dans supabase/templates et se publient avec `npx supabase config push`."""
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / 'supabase' / 'templates'
LOGO = 'https://predvibe.pages.dev/assets/icon-192.png'
SITE = 'https://predvibe.pages.dev'

# (fichier, titre FR, texte FR, bouton FR, titre EN, texte EN, bouton EN, pied FR, pied EN, code à usage unique)
MAILS = [
    ('confirmation', 'Confirme ton adresse', 'Ouvre ce lien dans le même navigateur, ou sur le téléphone où PredVibe est installé. Ton compte sera alors actif et tu recevras tes 10 000 VibeCoins.', 'Confirmer mon adresse',
     'Confirm your address', 'Open this link in the same browser, or on the phone where PredVibe is installed. Your account will then be active and you will get your 10,000 VibeCoins.', 'Confirm my address',
     'Tu n’as pas créé de compte ? Ignore ce message.', 'Did not create an account? Ignore this message.', False),
    ('recovery', 'Choisis un nouveau mot de passe', 'Ouvre ce lien dans le même navigateur, ou sur le téléphone où PredVibe est installé, puis saisis ton nouveau mot de passe.', 'Changer mon mot de passe',
     'Choose a new password', 'Open this link in the same browser, or on the phone where PredVibe is installed, then enter your new password.', 'Change my password',
     'Tu n’as rien demandé ? Ignore ce message, ton mot de passe reste le même.', 'Did not ask for this? Ignore this message. Your password stays the same.', False),
    ('invite', 'Tu es invité sur PredVibe', 'Un administrateur t’a ouvert un compte. Ouvre ce lien pour l’activer et choisir ton mot de passe.', 'Activer mon compte',
     'You are invited to PredVibe', 'An administrator opened an account for you. Open this link to activate it and choose your password.', 'Activate my account',
     'Tu ne t’attendais pas à cette invitation ? Ignore ce message.', 'Not expecting this invitation? Ignore this message.', False),
    ('magic_link', 'Ton lien de connexion', 'Ouvre ce lien sur le téléphone où PredVibe est installé pour te connecter sans mot de passe. Il ne sert qu’une fois.', 'Me connecter',
     'Your sign-in link', 'Open this link on the phone where PredVibe is installed to sign in without a password. It works only once.', 'Sign in',
     'Tu n’as rien demandé ? Ignore ce message.', 'Did not ask for this? Ignore this message.', False),
    ('email_change', 'Confirme ta nouvelle adresse', 'Tu as demandé à remplacer {{ .Email }} par {{ .NewEmail }}. Ouvre ce lien pour confirmer.', 'Confirmer le changement',
     'Confirm your new address', 'You asked to replace {{ .Email }} with {{ .NewEmail }}. Open this link to confirm.', 'Confirm the change',
     'Tu n’as rien demandé ? Ignore ce message et change ton mot de passe.', 'Did not ask for this? Ignore this message and change your password.', False),
    ('reauthentication', 'Ton code de vérification', 'Saisis ce code dans PredVibe pour confirmer l’opération en cours.', None,
     'Your verification code', 'Enter this code in PredVibe to confirm the current action.', None,
     'Tu n’as rien demandé ? Change ton mot de passe.', 'Did not ask for this? Change your password.', True),
    # Alertes de sécurité, sans lien : on prévient, on n'invite à rien cliquer.
    ('password_changed', 'Ton mot de passe a changé', 'Le mot de passe du compte {{ .Email }} vient d’être modifié.', None,
     'Your password changed', 'The password for {{ .Email }} was just changed.', None,
     'Ce n’est pas toi ? Utilise « Mot de passe oublié » dans l’app et écris à contact@predvibe.eu.org.', 'Not you? Use “Forgot password” in the app and write to contact@predvibe.eu.org.', False),
    ('email_changed', 'Ton adresse e-mail a changé', 'L’adresse de ton compte PredVibe est maintenant {{ .Email }}.', None,
     'Your email address changed', 'Your PredVibe account address is now {{ .Email }}.', None,
     'Ce n’est pas toi ? Écris à contact@predvibe.eu.org.', 'Not you? Write to contact@predvibe.eu.org.', False),
    ('mfa_factor_enrolled', 'Double authentification activée', 'Une application d’authentification vient d’être associée au compte {{ .Email }}.', None,
     'Two-factor authentication on', 'An authenticator app was just linked to {{ .Email }}.', None,
     'Ce n’est pas toi ? Change ton mot de passe et écris à contact@predvibe.eu.org.', 'Not you? Change your password and write to contact@predvibe.eu.org.', False),
]

BUTTON = '<p style="margin:0 0 24px"><a href="{{{{ .ConfirmationURL }}}}" style="display:inline-block;background:#c2ff38;color:#0b1018;text-decoration:none;font-size:16px;font-weight:bold;padding:14px 24px;border-radius:8px">{}</a></p>'
CODE = '<p style="margin:0 0 24px;font-size:32px;font-weight:bold;letter-spacing:6px;color:#0b1018">{{ .Token }}</p>'


def page(t_fr, p_fr, b_fr, t_en, p_en, b_en, f_fr, f_en, code):
    action = CODE if code else (BUTTON.format(b_fr) if b_fr else '')
    link_en = '' if code or not b_en else f' <a href="{{{{ .ConfirmationURL }}}}" style="color:#5733e0">{b_en}</a>.'
    return f"""<!DOCTYPE html>
<html lang="fr">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="light"></head>
<body style="margin:0;background:#f3f4f8;font-family:Arial,Helvetica,sans-serif;color:#1a1d29">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;background:#ffffff;border-radius:12px"><tr><td style="padding:32px">
<table role="presentation" cellpadding="0" cellspacing="0" style="margin:0 0 24px"><tr>
<td style="background:#0b1018;border-radius:10px;padding:6px"><img src="{LOGO}" width="32" height="32" alt="" style="display:block;border:0"></td>
<td style="padding-left:10px;font-size:20px;font-weight:bold;font-style:italic">PRED<span style="color:#5733e0">VIBE</span></td>
</tr></table>
<h1 style="margin:0 0 12px;font-size:22px;line-height:28px">{t_fr}</h1>
<p style="margin:0 0 24px;font-size:16px;line-height:24px">{p_fr}</p>
{action}
<p style="margin:0 0 24px;font-size:14px;line-height:20px;color:#52607a">{f_fr}</p>
<hr style="border:0;border-top:1px solid #e3e5ee;margin:0 0 20px">
<p lang="en" style="margin:0 0 20px;font-size:14px;line-height:20px;color:#52607a"><strong>{t_en}.</strong> {p_en}{link_en} {f_en}</p>
<p style="margin:0;font-size:12px;line-height:18px;color:#8a93a6">PredVibe, jeu gratuit de pronostics réservé aux 18 ans et plus. Aucun argent réel. <a href="{SITE}/privacy/" style="color:#8a93a6">Confidentialité</a></p>
</td></tr></table>
</td></tr></table>
</body>
</html>
"""


OUT.mkdir(parents=True, exist_ok=True)
for name, *rest in MAILS:
    (OUT / f'{name}.html').write_text(page(*rest), encoding='utf-8', newline='\n')
print(f'{len(MAILS)} modèles écrits dans {OUT}')
