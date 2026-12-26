# Entwicklung: Branches und Images

| Branch / Tag | Zweck | Images (`licensevault`, `-app`, `-web`) |
|---|---|---|
| `main` | freigegebener Stand | `:latest` |
| `dev` | Stand zum Ausprobieren | `:dev` |
| Tag `vX.Y.Z` | Version für das Unraid-Template | `:X.Y.Z` |
| `feat/...`, `fix/...` | eine einzelne Änderung | nur CI beim Pull Request |

## Ablauf

1. Von `dev` abzweigen: `git checkout dev && git pull && git checkout -b feat/name`.
2. Pull Request **nach `dev`**, CI muss grün sein.
3. Nach dem Merge entsteht `ghcr.io/alexanderschubert/licensevault:dev`. Auf dem NAS ausprobieren.
4. Passt alles: Pull Request **`dev` → `main`** als **Merge-Commit** (kein Squash), danach Versions-Tag setzen.

Tippfehler dürfen als Pull Request direkt nach `main`; danach `main` in `dev` mergen.
Gemergte Feature-Branches löscht `.github/workflows/branches.yml`.

## `:dev` testen, ohne die echten Daten anzufassen

`:dev` kann Datenbank-Migrationen enthalten, die sich nicht zurücknehmen lassen. Deshalb als **zweiten Container** testen:
eigener Name, eigener Port und ein **eigener `/data`-Ordner** (z. B. `/mnt/user/appdata/licensevault-dev`),
Repository `ghcr.io/alexanderschubert/licensevault:dev`.
