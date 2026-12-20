# 0004 — Manifest v2: target, kind, network en elevation

- Status: aangenomen (2026-12-17, plan fase 1)
- Rol: software-architect, security

## Context

De Toolbox en het Troubleshooting Center hebben tools die zonder tenant werken: op deze computer
of naar een doel op het netwerk. De 37 bestaande acties moeten ongewijzigd blijven werken.

## Besluit

- **Optionele velden** in `action.json`. De standaard is het gedrag van nu:
  - `target` (`tenant`, `local`, `network`, `device`; standaard `["tenant"]`);
  - `kind` (`action`, `tool`, `check`; standaard `action`);
  - `network.destinations` (`"target"` of een lijst hostnamen; sinds 0.37.0 mag `"target"` ook in die lijst staan, dan mogen de doelen van de gebruiker er ook bij);
  - `elevation` (`none`, `required`);
  - `output.type` (`table` of `checks`).
- **Versie:** een manifest met minstens één van deze velden is **v2**, anders **v1**. De loader
  meldt de versie (`manifestVersion`). `tests/contracts/actions.json` bewaakt dat de 37 acties
  ongewijzigd blijven.
- **Regels:**
  - een tool werkt zonder tenant, heeft geen `services` en geen `graphScopes`, heet product
    `Toolbox` en heeft een vaste categorie;
  - `network` in `target` vraagt `network.destinations`;
  - `elevation: required` mag alleen bij een tool met als enige target `local`, en met risk
    `change`;
  - `device` wordt geaccepteerd, maar een run ernaar wordt geweigerd (fase 6).
- **Waar een tool draait:** via de bestaande runweg, met de pseudo-tenant `_local`
  ("Deze computer").
  - Runs staan in `data/_local/runs`.
  - Registreren, runproces, records, preview en uitvoeren, audit en opruimen werken zoals bij
    acties. Er zijn geen tokens.
  - Een tenant-id kan niet met `_` beginnen. Een tenant draait alleen `kind: action`, `_local`
    alleen `kind: tool`.
- **API:** `/api/tools` en `/api/tools/runs/...`.
  - De routes zijn altijd geregistreerd, maar geven met flag `toolbox` uit `404` met code
    `feature-off`. Dat beantwoordt de open vraag uit ADR 0003.
  - Ook de console weigert tool-runs als de flag uit staat.
  - De tenantroutes weigeren `_local`.
- **Bestemmingen:** een tool roept `Assert-JorToolDestination` aan voor elke verbinding. De
  loader weigert in tool-scripts directe netwerk-, proces- en uitvoeropdrachten, zoals
  `Invoke-WebRequest`, `Start-Process`, `Invoke-Expression` en `[System.Net.WebClient]`.
- **Doelen** (parametertypes `host`, `ip`, `cidr`, `url`, `port`) worden streng gecontroleerd in
  `ConvertTo-JorTargetValue`: geen spaties, stuurtekens of richtingstekens, en IPv4 alleen in
  punt-notatie.
- **Resultaat:** `New-JorCheckResult` maakt `{ check, target, status, summary, evidence,
  durationMs }`.
  - `result.json` bewaart de checks en dezelfde gegevens als rijen, zodat de tabel, de export en
    de historie werken.
  - Geheimen in `evidence` worden gemaskeerd. Meer dan 32 kB wordt vervangen door een melding.

## Gevolgen

- Bestemmingen afdwingen is een vangrail, geen sandbox. PowerShell kan netwerkverkeer niet
  afschermen; de statische controle en de hulpfuncties maken een fout lastig, niet onmogelijk.
- Assessmentbevindingen passen op het resultaatmodel (Pass/Warning/Fail/Error, plus
  NotApplicable). Ze worden niet gemigreerd.
