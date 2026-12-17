# 0005 — Verhoogde run via UAC

- Status: aangenomen (2026-12-17, plan fase 1)
- Rol: security, backend-engineer

## Context

Sommige tools hebben adminrechten nodig, bijvoorbeeld om de netwerkstack te resetten. JorShell
zelf draait zonder adminrechten en moet dat blijven. Twee beperkingen van Windows:

- een proces dat via UAC verhoogd start, kan niet schrijven naar de omgeleide stdout van een
  gewoon proces;
- een gewoon proces mag een verhoogd proces niet afsluiten.

## Besluit

- **Alleen** voor `kind: tool` met target `local` en `elevation: required`. Nooit voor
  tenant-acties en nooit met tokens: `Invoke-JorChildProcess -Elevated -UseSession` weigert.
- **De preview** loopt zonder verhoging (die plant alleen). **De uitvoering** loopt verhoogd,
  met dezelfde preview- en auditflow.
- **Starten:** de server maakt een named pipe en start `JorShell.Elevated.ps1` via
  `Start-Process -Verb RunAs`.
  - De pipe heeft een willekeurige naam van 128 bit en één verbinding.
  - Toegang hebben alleen deze gebruiker en Administrators: bij UAC met een ander
    beheerdersaccount draait de run als dat account.
- **Controle:** de server stuurt het verzoek pas als het proces aan de andere kant
  (`GetNamedPipeClientProcessId`) het gestarte proces is.
- **Het verzoek** bevat de config- en datapaden. Een verhoogd proces erft de omgeving niet, en
  met een ander account is `%LOCALAPPDATA%` anders.
- **Het relais** start de gewone runner verhoogd en geeft zijn `##JOR:`-regels door over de
  pipe, daarna `##JOR:EXIT <code>`. De runner zelf blijft ongewijzigd.
- **Annuleren en tijdslimiet:** de server stuurt `CANCEL`, en het relais stopt de runner. Een
  gesloten pipe of de eigen tijdslimiet stopt de run ook.
- **UAC geweigerd:** de run eindigt als *Geannuleerd*, met "Geen toestemming gegeven".
- **Console:** zonder adminrechten weigert de uitvoering met een duidelijke melding.

## Gevolgen

- Elke verhoogde uitvoering vraagt één keer UAC.
- `JORSHELL_ELEVATION_TEST=1` laat de tests hetzelfde relais en dezelfde pipe gebruiken, zonder
  UAC. Dat is geen beveiligingsgrens: Windows dwingt de echte adminrechten af. UAC zelf staat in
  de handmatige testlijst.
