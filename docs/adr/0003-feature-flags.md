# 0003 — Feature flags

- Status: aangenomen (2026-12-13)
- Rol: software-architect

## Context

Nieuwe werkruimtes moeten aan en uit kunnen, en mogen in het stabiele kanaal standaard niet
zichtbaar zijn. Volgens ADR 0001 draaien bèta en stabiel na een promotie dezelfde bytes. Een build
weet dus niet in welk kanaal hij draait.

## Besluit

- **Register in code** (`$script:JorFeatureRegistry` in `JorShell.Core`): per flag een naam, een
  omschrijving en een standaardwaarde voor `stable` en voor `beta`.
- **Kanaal:** de standaard volgt het gekozen updatekanaal (`updates.channel`). Een
  ontwikkelcheckout zonder `release.json` telt als bèta.
- **Override per flag** in `config/jorshell.json` → `features`, bijvoorbeeld
  `{ "features": { "toolbox": true } }`. Alleen `true`/`false`.
  - Een andere waarde geeft een duidelijke fout.
  - Een onbekende naam geeft een waarschuwing in het log, geen fout. Zo laat een config van een
    nieuwere versie een oudere versie niet stuklopen.
- **Gebruik:**
  - PowerShell: `(Get-JorConfig).Features` (naam → bool) en `Test-JorFeature -Name`.
  - API: `/api/session` → `features` (additief).
  - Frontend: `useFeature(name)`.
- **Klaar:** is een werkruimte stabiel, dan gaat de standaard voor `stable` naar `true`. Daarna
  verdwijnt de flag in een latere versie.

## Gevolgen

- Een flag aan- of uitzetten vraagt een herstart van JorShell. Dat is genoeg voor dit gebruik.
- Routes van een uitgezette werkruimte zijn wel geregistreerd, maar geven `404` met code
  `feature-off` (besloten in fase 1, zie ADR 0004). Ook de console weigert dan.
- Fase 1 registreert `toolbox` en `cases`, allebei uit in stabiel en bèta.
