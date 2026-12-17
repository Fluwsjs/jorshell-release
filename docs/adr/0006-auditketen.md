# 0006 — Auditlog met hash-keten

- Status: aangenomen (2026-12-17, advies "SHA-256-keten" bij vraag 3 van het plan van fase 1)
- Rol: security

## Besluit

- **Velden:** elke nieuwe auditregel krijgt `prevHash` (de hash van de regel ervoor, `null` aan
  het begin) en, als laatste veld, `hash`.
- **Berekening:** SHA-256 (hex) over `prevHash + "\n" + de exacte JSON-tekst van de regel zonder
  hash`. Omdat de tekst niet opnieuw geserialiseerd wordt, is de controle exact.
- **Schrijven:** de vorige hash bepalen en de regel schrijven gebeurt in één stap, onder de
  bestaande mutex `JorShell.Audit`. Server en console schrijven dus één keten.
- **Maanden:** de keten loopt door over de maandbestanden.
- **Oude regels:** regels van 0.26 en ouder blijven zoals ze zijn. De keten begint bij de eerste
  nieuwe regel.
- **Controleren:** `Test-JorAuditChain` meldt per bestand en regel een gewijzigde regel, een
  verwijderde, verplaatste of ingevoegde regel, of een regel zonder hash ná het begin.
- **Lezen:** `Get-JorAuditEntry` laat de hashvelden weg. Versie 0.26 leest de regels gewoon
  (extra velden worden genegeerd); de rollbacktest bewijst dat.

## Grenzen

- Wie de bestanden kan schrijven, kan de hele keten opnieuw berekenen.
- Het weghalen van de laatste regels laat geen spoor na.
- De keten toont manipulatie, maar voorkomt die niet. Een HMAC met een DPAPI-sleutel zou meer
  vangen, maar is alleen op deze computer met dit account te controleren. Daarvoor is niet
  gekozen.

## Kosten

Gemeten op 3000 regels: 5,7 ms per regel, tegen 1,9 ms zonder keten. `Test-JorAuditChain`
controleert 20.000 regels in 0,9 s.
