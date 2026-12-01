# Apelar la restricción de la cuenta de GitHub

Cuenta: `steaks-base`
Repositorio: `steaks-base/a9-crdroid-gapps`

## Síntomas comprobados

| Comprobación | Resultado |
| --- | --- |
| `gh api repos/steaks-base/a9-crdroid-gapps` (autenticado) | 200 |
| `https://api.github.com/repos/steaks-base/a9-crdroid-gapps` (anónimo) | 404 |
| `https://raw.githubusercontent.com/steaks-base/a9-crdroid-gapps/main/README.md` | 404 |
| `https://github.com/steaks-base` | 404 |
| `gh workflow run build.yml` | `HTTP 422: Actions has been disabled for this user` |
| `gh api repos/.../actions/permissions` | `enabled: true` |

Conclusión: la restricción es **a nivel de cuenta**, no del repo ni del YAML.

## Pasos previos al ticket

1. Verifica el email: <https://github.com/settings/emails>
2. Activa 2FA: <https://github.com/settings/security>
3. Entra en <https://github.com> y busca un banner amarillo de cuenta
   restringida. Si aparece, usa su botón **Contact Support**.
4. Si no hay banner, abre: <https://support.github.com/contact>
   → *Account and profile* → *Account access* / *Account flagged*.

## Texto para el ticket (inglés)

```text
Subject: Account restricted — Actions disabled and public profile returns 404

Hello,

My account (steaks-base) appears to be restricted. Everything works while
authenticated, but the account and its repository are invisible to the public
internet, and GitHub Actions is disabled for the account.

Evidence:
- https://github.com/steaks-base returns HTTP 404 (logged out).
- GET https://api.github.com/repos/steaks-base/a9-crdroid-gapps returns
  HTTP 404 unauthenticated, but HTTP 200 with my token.
- GET https://raw.githubusercontent.com/steaks-base/a9-crdroid-gapps/main/README.md
  returns HTTP 404.
- Running "gh workflow run build.yml" returns:
  HTTP 422: Actions has been disabled for this user.
- GET /repos/steaks-base/a9-crdroid-gapps/actions/permissions returns
  {"enabled": true, "allowed_actions": "all"}, so the restriction is at
  account level, not repository level.

Context: the repository is a personal, non-commercial project to build a
custom Android ROM (crDroid with GApps) for a Samsung Galaxy A9 2018
(a9y18qlte) that I own. It contains only build configuration: a repo local
manifest, a CI pipeline and documentation. It includes no copyrighted
binaries and no spam or affiliate content.

The account has an email address verified (please confirm) and 2FA enabled.

Could you please review the restriction and restore access to the account,
its public profile and GitHub Actions?

Thank you.
```

## Después de la resolución

```sh
# Debe devolver 200 y el objeto del usuario
curl -s -o /dev/null -w "%{http_code}\n" https://api.github.com/users/steaks-base

# Debe encolar el build
gh workflow run build.yml -R steaks-base/a9-crdroid-gapps \
  -f rom_branch=16.0 -f gapps=true

gh run list -R steaks-base/a9-crdroid-gapps -L 3
```

## Si tardan o lo rechazan

- Crear la organización/repo en una cuenta antigua con historial.
- O compilar en un VPS por horas (`docs/VPS.md`), que no depende de GitHub.
