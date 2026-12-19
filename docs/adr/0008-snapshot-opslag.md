# 0008 — Snapshot-opslag van het assessment

- Status: **aangenomen** (Jordy, 19 december 2026; beslissingen 1, 2 en 5 van de technische audit).
- Gebouwd: fundament in 0.36.0 (nulmeting fase 1).

## Context

Het assessment verzamelde en beoordeelde in één stap en bewaarde alleen de uitkomst. Een oud
assessment liet zich niet reconstrueren, en er was niet vast te leggen welke gegevens zijn opgehaald
en met welke uitkomst.

## Besluit

- **Opslag:** JSON-bestanden in `data/<tenant>/snapshots/<snapshotId>/`. De `snapshotId` is gelijk aan
  de assessment-id; `assessment.json` krijgt `snapshotId`.
- **Manifest:** `snapshot.json` met `schemaVersion` (1), `snapshotId`, tenant-id en -GUID, `startedAt`,
  `finishedAt`, `jorshellVersion`, `scope`, `services`, `licences`, `rawData` en `datasets[]`. Per
  dataset (`Get-JorAssessmentData`): `name`, `status` (Success, Failed, NotLicensed, PermissionDenied),
  `reason`, `count`, `durationMs`, `source`.
- **Inhoud:** genormaliseerd per collector, met een vast schema, bron en tijdstempel (fase 2). Ruwe
  data alleen met de debuginstelling `keepRawData` in `config/assessment.json` (standaard uit); dan
  schrijft JorShell `<dataset>.json`.
- **Schrijven:** atomair (`Write-JorJsonFile`).
- **Bewaartermijn:** `retention.assessmentMonths` in `config/jorshell.json`, standaard 12, `0` = nooit;
  per tenant `retentionMonths` in het profiel. `Clear-JorRunHistory` verwijdert assessment en snapshot
  samen, met één auditregel per assessment (`jorshell.retention.assessment`). Het nieuwste volledige
  assessment van een tenant blijft altijd staan.

## Gevolgen

- Additief (ADR 0002): oudere versies lezen `assessment.json` met de nieuwe velden; de map `snapshots`
  negeren ze.
- In 0.36.0 is `count` het aantal objecten op het hoogste niveau (een object met een lijst telt als 1)
  en is `source` afgeleid uit het scriptblok. Fase 2 vervangt dat door collectors met een manifest.
- Bij de eerste start van 0.36.0 verdwijnen assessments die ouder zijn dan 12 maanden (behalve het
  nieuwste volledige). Wie ze wil houden, zet `retention.assessmentMonths` op `0`.
