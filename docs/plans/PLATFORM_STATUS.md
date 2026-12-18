# JorShell Platform: status

Laatst bijgewerkt: 2026-12-17. De werkwijze staat in `CLAUDE.md` (lokaal): zuinig, één plan per fase,
pas stoppen als een levering af is. Oudere details staan in de git-geschiedenis van dit bestand.

## Nu

- **Uitgebracht:** 0.28.0 (levering 2.1, Toolbox aan voor iedereen); daarvoor 0.27.0 (fase 0 en 1).
- **Releasen:** een nieuwe versie op `main` wordt meteen een release (geen bèta; ADR 0001 is vervangen).
- **Fase 2 (IT Toolbox):** het plan staat in [FASE_2_PLAN.md](FASE_2_PLAN.md).
  - Akkoord en de keuzes van Jordy: drie leveringen (2.1, 2.2, 2.3), en de adviezen bij de vragen.
  - Concreet: Wi-Fi via wlanapi (netsh alleen voor het rapport), DNS via `Resolve-DnsName -Server`,
    en ASN optioneel en standaard uit.
  - Flag `toolbox`: sinds 0.28.0 standaard aan (Jordy, 2026-12-17). `cases` blijft uit.
- **Branch:** `platform/fase-2-toolbox`, vanaf `main`.
- **UI 2.0:** uitgebracht als 0.29.0 (R1 t/m R3); open punten in [UI_REDESIGN_2.md](UI_REDESIGN_2.md).
- **UI 3.0** (2026-12-18, branch `ui/redesign-2`, niet gecommit): echte herindeling van shell en Start;
  af en getest, wacht op akkoord. Zie [../ui3/PLAN.md](../ui3/PLAN.md).

## Levering 2.1: af, getest door Jordy en uitgebracht als 0.28.0

- **Module `JorShell.Toolbox`:** `Resolve-JorDns`, `Test-JorTcpPort` en `Invoke-JorHttpProbe`. Elk
  controleert eerst het doel en heeft een tijdslimiet. Alleen geladen in het proces van een tool-run.
  CAA kent `Resolve-DnsName` niet: daarvoor één eigen UDP-vraag (zoals het plan voorzag).
- **Tools:** IP-calculator, DNS lookup, TCP-poortdiagnose (met "Ik ben gemachtigd") en HTTP-diagnose,
  met `references` (nieuw, optioneel manifestveld) en tests met gemockt netwerk.
- **Werkruimte Toolbox:** tegels, zoeken, favorieten, recente doelen (localStorage), checks met ruwe
  gegevens, Kopieer voor ticket.
- **Keuzes:** HTTP-doorverwijzingen worden gevolgd binnen hetzelfde domein (sub- of hoofddomein);
  naar een ander domein stopt de keten met uitleg. De HTTP-probe gebruikt geen proxy.
- **Opstarttijd** (3×, mediaan, server / UI met gegevens): koud 16,64 / 17,12 s, warm 16,48 / 16,92 s.
  De Toolbox laadt niet bij het starten; warm-UI ligt 0,36 s boven 16,56 s, binnen de ruis van 3 runs.

## Volgende stap

Levering **2.2** (ping, traceroute, MX lookup, SSL-certificaatcheck, lokale netwerk- en
Wi-Fi-diagnose).

## Wat er al is (fase 0 en 1)

- **Tests:**
  - het API-contract (`tests/contracts/api.json`, 61 routes);
  - de consolecommando's;
  - het runnerprotocol;
  - de gouden bestanden van 0.26 en een rollbacktest met 0.26;
  - Playwright (`frontend/e2e`, Edge; flags uit = navigatie identiek aan 0.26);
  - Vitest en Oxlint.
- **Manifest v2** (ADR 0004):
  - tools met `kind: tool` draaien als pseudo-tenant `_local` via `/api/tools`, achter flag `toolbox`;
  - doelvalidatie gaat via `ConvertTo-JorTargetValue`;
  - bestemmingen via `Assert-JorToolDestination`;
  - resultaten via `New-JorCheckResult`.
- **Verhoogde run via UAC** met een pipe (ADR 0005). Is nog **niet met echte UAC getest**: dat doet
  Jordy met de hand.
- **Auditlog met hash-keten** en `Test-JorAuditChain` (ADR 0006).
- **Dossiers:** het datamodel in `JorShell.Cases`, en `/api/cases` achter flag `cases`. Nog geen
  UI (fase 5).
- **Opslag:** advies in ADR 0007 (een voorstel): JSON houden, en `Get-JorAuditEntry -Last` vanaf
  het einde laten lezen.
- **Opstarttijd** (mediaan, koud en warm): 0.26 18,99 s en 18,49 s; na fase 1 17,21 s en 16,56 s.

## Open

- **Handmatig (Jordy):**
  - een verhoogde fixture-run: UAC toestaan, weigeren en annuleren;
  - de rooktest op een echte tenant (aanmelden, leesactie met export, wijzigende actie,
    assessment, onboarding-preview).
- **Frontend:** 31 lintwaarschuwingen die gedrag raken (React-effecten, `exhaustive-deps`).
- **Contract:** de stappen van workflow-events staan nog niet in het contract.
- **Audit:** een regel schrijven kost 5,7 ms (was 1,9 ms). `-Last` leest het hele log.
- **Later beslissen:**
  - elevation per run in combinatie met de stdout van de runner;
  - het naamconflict "dossiers": het nieuwe werk heet in de code `case`;
  - een LICENSE.
- **Opruimen:** de branch `stable` op origin is overbodig en wacht op Jordy.
