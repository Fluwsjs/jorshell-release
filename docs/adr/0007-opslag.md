# 0007 — Opslag: JSON/JSONL of SQLite (advies)

- Status: **voorstel**, wacht op akkoord van Jordy. Er is niets gebouwd.
- Rol: software-architect, release-engineer

## Wat er nu is

- Runs: een map per run met `run.json`, `events.jsonl` en `result.json`.
- Audit: JSONL per maand, nu met een hash-keten (ADR 0006).
- Dossiers, assessments en on/offboarding: een JSON-bestand per stuk.
- Schrijven is atomair (een tijdelijk bestand, dan vervangen) of append onder een mutex.

## Metingen (20.000 auditregels, 8,9 MB, deze machine)

| Bewerking | Tijd |
|---|---|
| Laatste 200 regels (`Get-JorAuditEntry -Last 200`) | **3,5 s**, want alles wordt geparsed |
| Zoeken op tekst (met de bestaande voorfilter) | 0,47 s |
| Filter op tenant (1000 treffers) | 0,55 s |
| Keten controleren | 0,87 s |

De runlijst leest per tenant de nieuwste 200 mappen. Dat blijft snel, ook bij veel runs.

## Opties

1. **JSON/JSONL houden, met gerichte verbeteringen.**
   - `-Last` leest vanaf het einde en stopt na N regels. Daarmee wordt 3,5 s ongeveer 0,1 s.
   - Later eventueel een klein index-bestand per maand.
   - Geen nieuwe afhankelijkheid. Rollback en migratie blijven zoals in ADR 0002.
2. **SQLite** via `Microsoft.Data.Sqlite`.
   - Voordelen: zoeken, transacties en één bestand.
   - Nadelen:
     - een native DLL (`e_sqlite3`, x64 en arm64) en NuGet-pakketten in de release, dus supply
       chain en grootte;
     - laden in elke Pode-runspace die zoekt, wat de opstarttijd raakt;
     - een migratie van alle data, plus een weg terug: 0.26 kan geen SQLite lezen, dus bij een
       rollback moet de JSON blijven bestaan of teruggeschreven worden.
3. **LiteDB** (.NET, zonder native code). Minder bekend en minder onderhouden, dezelfde
   migratiekosten. Afgeraden.

## Advies

**Optie 1 nu.** SQLite pas heroverwegen in fase 5, als zoeken over dossiers, de kennisbank en
runs echt nodig is.

## Migratieplan als het ooit SQLite wordt

1. SQLite als **index** naast de JSON-bestanden, die de bron blijven. De index is altijd opnieuw
   op te bouwen en een rollback heeft niets nodig.
2. Pas als de index een release stabiel draait, nieuwe data alleen in SQLite. Dat wordt een
   migratie volgens ADR 0002: een formaatversie, een back-up vooraf, en het weigeren van een
   nieuwer formaat. Bij rollback zet de launcher de JSON-back-up terug.
3. Het auditlog blijft altijd JSONL met hash-keten: append-only en leesbaar zonder JorShell.
