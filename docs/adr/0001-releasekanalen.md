# 0001 — Releasekanalen: bèta en stabiel

- Status: **vervangen** (2026-12-17). Jordy wil geen bèta en geen promotiestap: elke nieuwe versie op `main` wordt meteen een release voor iedereen (`--latest`), zoals vóór fase 0. Het menu Updatekanaal is uit de app gehaald. De code voor `updates.channel` blijft, maar doet niets zolang niemand `beta` instelt. De branch `stable` is niet meer nodig.
- Oorspronkelijke status: aangenomen (2026-12-13)
- Rollen: release-engineer, security engineer

## Context

Tot en met 0.26 maakt elke push naar `main` met een nieuwe `ModuleVersion` een gewone
GitHub-release. Iedereen krijgt die release. De updater vraagt
`GET /repos/{repo}/releases/latest`. Volgens GitHub geeft dat de nieuwste release die geen draft en
geen pre-release is. Nieuwe werkruimtes moeten eerst alleen naar bètatesters.

## Besluit

| Kanaal | Bron | GitHub |
|---|---|---|
| Bèta | push naar `main` met een nieuwe versie | pre-release |
| Stabiel | promotie van een bèta | dezelfde release, vlag pre-release eraf (`gh release edit vX --prerelease=false --latest`) |
| Hotfix stabiel | push naar `stable` met een nieuwe versie | gewone release, `--latest` |

- **Promoveren bouwt niet opnieuw.** Stabiele gebruikers krijgen de bytes die de bètatesters
  draaiden.
  - Het ondertekende manifest krijgt daarom géén kanaalveld.
  - De pre-release-vlag kiest alleen *welke* ondertekende release de updater bekijkt. De
    handtekening, de grootte en de SHA-256 bewaken de inhoud, en de updater installeert nooit een
    lagere versie dan de huidige.
- **`stable`** is gemaakt van tag `v0.26.0`. Na een promotie spoel je `stable` door naar de
  gepromoveerde tag. Een hotfix gaat op `stable` en wordt daarna naar `main` gecherry-pickt.
- **Versies** blijven drie delen en zijn uniek over beide kanalen. De bètalijn loopt een minor voor
  (stabiel 0.26.x, bèta 0.27.x).
- **Updater:** `updates.channel` in `config/jorshell.json` (`stable` of `beta`, standaard
  `stable`).
  - Stabiel gebruikt het bestaande codepad, ongewijzigd.
  - Bèta leest `/releases?per_page=30`, slaat drafts over en neemt de hoogste versie. Daarna volgen
    dezelfde controles op manifest en pakket.
- **Terug naar stabiel** downgradet niet. Je blijft op je versie tot er een hogere stabiele versie
  is. `JorShell.ps1 -Rollback` blijft werken zoals het werkt.
- **Nieuwe installaties** (`JorShell-Setup.cmd`, `Install-JorShell.ps1`) gebruiken altijd de nieuwste
  stabiele release.

## Gevolgen

- **Bestaand gedrag verandert:** een push naar `main` met een nieuwe versie is een bèta, geen
  stabiele release meer. Dit staat in de README.
- Installaties tot en met 0.26 zien nooit een bèta. Zij krijgen pas iets na een promotie of een
  hotfix.
- Op `stable` staat de workflow van 0.26: daar publiceert een push niets. De eerste hotfix op
  `stable` neemt eerst de workflow-commit van fase 0 over (cherry-pick).
