# 0002 — Migratiebeleid voor config en data

- Status: aangenomen (2026-12-13)
- Rollen: software-architect, release-engineer

## Context

Een installatie heeft twee programmaversies (`app\current.txt` en `app\previous.txt`), maar één set
config en data in `%LOCALAPPDATA%\JorShell`. `JorShell.ps1 -Rollback` wisselt alleen de
programmaversie. Tot en met 0.26 heeft geen enkel config- of databestand een formaatversie.

## Besluit

1. **Liefst additief.** Een nieuw veld is optioneel en heeft een standaardwaarde. Lezers negeren
   onbekende velden en sleutels. Dan is er geen migratie nodig, en leest de vorige versie na een
   rollback alles gewoon.
2. **Breekt een formaat toch, dan:**
   - krijgt die opslag een formaatversie (`data/format.json`, of `configVersion` in de config);
   - draait de migratie bij het starten, vóór de server;
   - komt er eerst een back-up in `data/backups/migrations/<van>-naar-<naar>-<tijd>/`, met een
     beschrijving van wat er migreert en waarom;
   - schrijft de migratie atomair (tijdelijk bestand en dan hernoemen), is hij idempotent, en komt
     hij in log en audit.
3. **Een formaat dat nieuwer is dan de code kent:** JorShell start niet. Het zegt welke versie de
   data bijwerkte en hoe je terug kunt. Het overschrijft niets.
4. **Rollback:** de launcher (`JorShell.ps1 -Rollback`) komt met elke release mee. Hij zet na
   bevestiging de back-up van die migratie terug, en bewaart de gemigreerde data ook als back-up.
5. **Elke migratie heeft een test** met gouden bestanden van het oude formaat
   (`tests/fixtures/<versie>/`): het resultaat is zoals verwacht, en terugzetten levert weer het
   oude formaat op.
6. **Migratieback-ups blijven bewaard** zolang de vorige programmaversie er nog staat.

## Wanneer

Fase 0 legt de gouden bestanden van 0.26 vast, en een test dat de code ze leest
(`tests/JorShell.Formats.Tests.ps1`).

Punt 2 tot en met 4 worden gebouwd met de **eerste echte migratie**. Een raamwerk zonder migratie
valt niet te testen. De launcher die de rollback regelt, komt bovendien met die release mee, dus er
gaat niets verloren.

## Gevolgen

- Elke wijziging aan een formaat zegt in het plan van de fase of hij additief is. Zo niet, dan
  beschrijft het plan de migratie en de test.
- De gouden bestanden van 0.26 mogen niet aangepast worden. Ze zijn het bewijs dat oude data blijft
  werken.
