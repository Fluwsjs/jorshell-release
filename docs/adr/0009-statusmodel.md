# 0009 — Statusmodel van een bevinding

- Status: **aangenomen** (Jordy, 19 december 2026; beslissing 4 van de technische audit).
- Gebouwd: 0.36.0 (nulmeting fase 1).

## Context

`NotApplicable` dekte vier gevallen (geen licentie, geen Exchange, echt niet van toepassing, geen
gegevens) en `Error` twee (geen recht, technische fout). Een rapport kon daardoor niet eerlijk zeggen
wat beoordeeld is en wat niet.

## Besluit

Tien statussen:

| Status | Betekenis | Score | Dekking |
|---|---|---|---|
| Pass | In orde | telt volledig | beoordeeld |
| Fail | Niet in orde | telt, 0 punten | beoordeeld |
| Warning | Aandachtspunt | telt half | beoordeeld |
| Partial | Op een deel beoordeeld (gereserveerd voor fase 2, nog niet gezet) | telt half | beoordeeld |
| NotApplicable | Echt niet van toepassing (bijv. geen apparaten) | telt niet | beoordeeld |
| NotLicensed | Licentie ontbreekt | telt niet | niet beoordeeld |
| PermissionDenied | Recht of rol ontbreekt (403) | telt niet | niet beoordeeld |
| Skipped | Dienst niet verbonden of buiten scope | telt niet | niet beoordeeld |
| Unsupported | De API kan het niet leveren (gereserveerd) | telt niet | niet beoordeeld |
| Error | Technische fout | telt niet | niet beoordeeld |

- `Invoke-JorCheck` en `Resolve-JorCheckError` delen fouten in via `Get-JorCheckErrorKind`.
- In de vergelijking is een bevinding open bij Fail, Warning of Partial.
- `summary.counts` en de tellingen per categorie hebben alle tien sleutels; `coverage` telt
  per categorie en in totaal: beoordeeld = Pass + Fail + Warning + Partial + NotApplicable.

## Gevolgen

- De score verandert niet: wat vroeger NotApplicable of Error was, telde al niet mee. Een test vergelijkt
  de score van de testtenant met die van 0.35.0.
- Oude assessments houden hun vijf statussen en hebben geen `coverage`. API, scherm en rapporten
  kennen beide; het rapport zegt bij een oud assessment dat de dekking niet is vastgelegd.
