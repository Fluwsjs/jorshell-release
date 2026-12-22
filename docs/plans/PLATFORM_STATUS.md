# JorShell Platform: status

Laatst bijgewerkt: 2026-12-20. De werkwijze staat in `CLAUDE.md` (lokaal): zuinig, één plan per fase,
pas stoppen als een levering af is. Oudere details staan in de git-geschiedenis van dit bestand.

## Nu

- **Uitgebracht:** 0.31.0 (Assessment 2.0, fase 1). Uitgebracht ook 0.31.1 (preview-garantie). Lokaal klaar: 0.32.0, 0.33.0 (Assessment fase 2 en 3) 0.34.0 (ochtendcheck), 0.35.0 (Toolbox 2.2) en 0.36.0 (nulmeting fase 1).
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

## Invoer bewaren (0.39.1, 2026-12-22): af

- Concepten in het geheugen (per component een `Map`), weg bij afsluiten: actieformulier per tenant en actie, functieprofielen
  per tenant, tenantformulier per tenant. Een nieuwe prefill wint van een concept; na uitvoeren of inplannen vervalt het.
  Een preview blijft niet bewaard. Zonder spec, op verzoek van Jordy. Browsertests in `e2e/drafts.spec.ts`.

## Redesign: kader en blad (0.39.0, 2026-12-22): af

- **Ontwerp:** één donker kader (zijbalk) met daarop één blad. Diepte komt uit lijnen, niet uit schaduw of gloed; blauw alleen voor de
  hoofdactie, focus en links. Lettertypen Geist en Geist Mono. Tokens in `frontend/src/index.css`, basis in `components/ui.tsx`.
- **Schil:** de bovenbalk is weg. Tenant, verbinding, zoeken, lopende runs, updates en account zitten in de zijbalk (`TopBar` alleen
  nog bij een eerste start zonder tenant). Terug (Alt+pijl links) gaat naar het vorige scherm.
- **Schermen:** Start, Assessments, Alle tenants (tabel), Toolbox, actielijst en detailpaneel opnieuw ingedeeld; de rest volgt de
  nieuwe basis. Onder 900 px toont een actiescherm de lijst of de details. Laadscherm (`JorShellSplash.ps1`) en opening zijn één geheel.
- Hiermee zijn A2 t/m A4 en B1 t/m B6 uit de audit opgepakt. A1 zit in 0.39.1.

## UI-afwerking (0.38.1, 2026-12-22): af

- Punten C1 t/m C8 uit `docs/reviews/UI_AUDIT_2026-12-22.md` (lokaal). `tabular-nums` van `body` af (maakte het koppelteken 40%
  breder; zet het alleen op cijfers), `text-xs` 13 px en `text-meta` 12 px, `--color-line-input` in licht `#828a96`, exportmenu,
  één statuswoord en scorenotatie (gelijk aan het rapport), link "Naar inhoud".
- **Open uit de audit:** niets meer (A1 zit in 0.39.1, de rest in het redesign).

- **Wisselvallige test in CI:** `keeps the contract of GET /api/tenants/:id/runs/:runId/events` (`JorShell.Contract.Tests.ps1`)
  faalde bij 0.36.1 en 0.38.1 zonder wijziging in de servercode; lokaal niet na te bootsen. Oorzaak nog uitzoeken.

## UI 4.0: rust en interactie (0.38.0, 2026-12-20): af, niet gecommit

- Uit de audit `docs/reviews/UI_AUDIT_2026-12-20.md` (lokaal), zonder spec op verzoek van Jordy. Fase 1: geen gloed of
  verlopen (`--shadow-accent`, `page-head`, `canvas-glow` weg), kaartkoppen zonder IconTile, dubbele status weg op Start
  en in Tenantbeheer, Sparkline niet bij alleen nullen, `--color-risk-change-fill` (licht `#d97706`) voor balken en meters,
  `text-body` 14 px en `text-dense` 13 px voor tabellen en lijsten. Fase 2: `lib/toast.ts` + `Toaster` (ook `copyText`),
  `TooltipLayer` met `data-tip` (alle 73 `title`-tooltips omgezet), statussen en categorieën filteren de bevindingen op
  Start, categorietegels in Assessments filteren, klikbare rijen (`clickRow`), scoreverloop (laatste 12), lege staten met
  actie, snelle acties op tenantkaarten.
- **Getest:** kwaliteitscheck (821 Pester, PSScriptAnalyzer), lint, typecheck, Vitest (91), e2e (22; nieuw
  `interactions.spec.ts`). In de browser: alle hoofdschermen, donker en licht, 1440, 1024 en 768 breed, tabvolgorde.
- **Opstarttijd** (3×, mediaan, server / UI): koud 22,66 / 23,35 s, warm 22,26 / 23,14 s (gelijk aan 0.37.0).
- **Open:** tooltips op uitgeschakelde knoppen zijn niet met het toetsenbord te bereiken (was zo met `title`).

## Assessment verwijderen (0.37.3, 2026-12-20): af, uitgebracht

- `Remove-JorAssessment` (Core, audit `jorshell.assessment.delete`), `DELETE /api/tenants/:id/assessments/:assessmentId`
  (204/404/409/400) en de knop Verwijderen met bevestiging in het assessmentscherm. Assessment, rapporten en snapshot
  gaan weg. Het nieuwste volledige assessment blijft (409; de dialoog legt uit), dezelfde regel als het opruimen:
  gedeeld in `Get-JorKeptAssessmentId`.
- **Getest:** kwaliteitscheck (821 Pester, PSScriptAnalyzer), contracten bijgewerkt (65 routes), lint, typecheck, Vitest (84),
  e2e (17; het nieuwe pad met een nagebootst ouder assessment). In de browser: knop en uitlegdialoog bekeken.
- **Open:** de e2e-test "wijzigende actie" is wisselvallig (wacht 5 s op de auditregel); niet door deze wijziging.

## Snelkoppelingsicoon (0.37.2, 2026-12-20): af, uitgebracht

- De launcher (`install/JorShell.ps1`) zette het icoon alleen bij een start zonder `-Hidden`; de snelkoppeling start
  altijd met `-Hidden`, dus het nieuwe logo kwam nooit aan. Nu: na het laadscherm wordt het icoon van de huidige versie
  als `JorShell-<hash>.ico` naast de launcher gezet (nieuw pad, dus geen oude iconcache), krijgen alle JorShell-snelkoppelingen
  dat icoon en wordt Verkenner gevraagd te verversen (SHChangeNotify). Kost ~0,2 s, na het tonen van het laadscherm.
- **Getest:** `JorShell.Launcher.Tests.ps1` (3, met echte .lnk in TestDrive), update- en releasetests. **Niet getest:** een echte
  installatie met een oud icoon (bewust niet op deze pc: dat zou de echte Start-menusnelkoppeling aanpassen).

## Openingsanimatie (0.37.1, 2026-12-20): af, uitgebracht

- `components/Intro.tsx`: logo met groet (de groet van Start), het logo vliegt naar `[data-intro-logo]` in de zijbalk,
  daarna spelen de entree-animaties van de app die tot dan op pauze stonden (`intro-hold` in `index.css`). Eén keer per
  venster (`sessionStorage`), overslaan met klik of Esc/Enter/spatie, niet bij `prefers-reduced-motion`.
- e2e-aanmelding (`signIn`) slaat de opening over; `e2e/intro.spec.ts` test haar.
- **Getest:** lint, typecheck, Vitest (84), e2e (16); in de browser: fasen bekeken, het logo landt exact op het zijbalklogo.

## Toolbox levering 2.4 (0.37.0, 2026-12-20): af, gecommit en uitgebracht

- Op verzoek van Jordy vóór 2.3 en zonder spec. Vijf tools: Mijn publieke IP (`tool.network.publicip`, ipify),
  WHOIS / RDAP (`tool.dns.rdap`; IANA-bootstrap in `rdap.json`, WHOIS voor .eu/.be/.de/.io), Blacklistcheck
  (`tool.mail.blocklist`; 9 lijsten, Spamhaus en Barracuda alleen aan te zetten), Foutcode-opzoeker (`tool.util.errorcode`;
  Windows plus `errorcodes.json`, 106 codes met Learn-bron per familie) en Generators (alleen frontend, `lib/generators.ts`).
- Nieuwe helpers: `Get-JorHttpText`, `Invoke-JorWhois`, `Test-JorDnsBlocklist`. `network.destinations` mag nu
  `"target"` in een lijst bevatten (ADR 0004 aangevuld); daarbij een fout hersteld waardoor zo'n lijst als alleen
  "target" werd gelezen.
- RDAP-servers verversen: `build/Update-JorRdapBootstrap.ps1` (een test bewaakt manifest en `rdap.json`).
- **Getest:** `JorShell.Toolbox24.Tests.ps1` (44), bestaande Toolbox-tests, Vitest (82), e2e (13); alle online tools één
  keer tegen echte doelen (.nl, .com, .eu, .be, .de, .io, RIPE, ARIN, testadres 127.0.0.2 bij alle lijsten); scherm bekeken.
- **Kwaliteitscheck:** 812 Pester-tests en PSScriptAnalyzer groen (het commandocontract is aangevuld met de drie helpers).
- **Opstarttijd** (3×, mediaan, server / UI): koud 22,66 / 23,53 s, warm 22,40 / 23,37 s. Hoger dan 0.36.0 (19,84 s), maar
  de vier nieuwe manifests kosten samen ~150 ms bij het laden (RDAP ~100 ms door 388 hosts); de rest lijkt de machine
  van vandaag. Niet vergeleken met een meting van 0.36.3 op hetzelfde moment.
- **Niet getest/geverifieerd:** de gebruiksvoorwaarden per blacklist (alleen Spamhaus en Barracuda zijn nagelezen);
  de betekenis van Mailspike-codes 127.0.0.10–14; de foutcodetabel is met de hand samengesteld uit Microsoft Learn.

## Rapport-redesign (2026-12-20): af, niet gecommit, wacht op akkoord

- Alleen presentatie in `JorAssessmentReport.ps1`: model, score, checks en Excel-inhoud ongewijzigd. HTML en
  PDF delen één ontwerpsysteem (`Get-JorReportCss`, rem-maten; `Get-JorReportPrintCss` schaalt naar A4).
- Nieuw: omslag met kerncijfers, dashboard (meter, tegels, verdeling, categorieën, ernst, frameworks,
  verloop), actieplan als roadmap, vaste bevindingcomponent, hoofdstuk Verantwoording (methode, gewichten,
  tijden, beperkingen), navigatie in de browser. Inter (OFL) en het logo zitten als data-URI in het rapport.
- `reportVersion` 3: oude rapporten en hun PDF worden bij downloaden opnieuw gemaakt.
- **Getest:** rapporttests, assessmenttests, PSScriptAnalyzer; PDF's van de echte testtenant, een
  stressversie en de 0.26-fixture pagina voor pagina bekeken; HTML op desktop-, tablet- en telefoonbreedte.
- **Open:** de actieplan-groepen volgen het bestaande `effort` (snelle winst, korte termijn, project), geen
  middellange/lange termijn. PDF-fonts zijn Type 3 (Chromium met een variabel font).

## Nulmeting fase 1 (0.36.0): af, lokaal gecommit, wacht op akkoord voor de push

- Plan: [NULMETING_FASE_1_PLAN.md](NULMETING_FASE_1_PLAN.md). ADR 0008 (snapshot-opslag) en 0009 (statusmodel).
- Tien statussen; `coverage` in `assessment.json`, hoofdstuk "Dekking en beperkingen" (PDF/HTML), Excel-tab
  Dekking (7 tabbladen), dekkingsregel in het scherm; `evidence` voor ID-04, 11, 12, 13, 18, EXO-15, 16, CA-13;
  `snapshots/<id>/snapshot.json` met datasets (ruw alleen met `keepRawData`); bewaartermijn 12 maanden
  (`retention.assessmentMonths`, `retentionMonths` per tenant); ID-06-fix in `Get-AssessmentAdmin`.
- **Let op bij de release:** bij de eerste start verdwijnen assessments ouder dan 12 maanden (behalve het
  nieuwste volledige per tenant). Staat in de CHANGELOG.
- **Niet getest:** een echte tenant (alles tegen de nep-tenant van de tests). `Partial` en `Unsupported`
  worden nog nergens gezet (gereserveerd voor fase 2). Dataset-`count` telt objecten op het hoogste niveau.
- **Opstarttijd** (3×, mediaan, server / UI): koud 19,84 / 20,62 s, warm 19,30 / 20,03 s; binnen de spreiding van
  0.34.0 en 0.35.0. Collectors en rapporten laden niet bij het starten.
- **Getest:** 767 Pester-tests en PSScriptAnalyzer (`Invoke-JorQualityCheck.ps1`), lint, typecheck, Vitest, e2e (12),
  rollback naar 0.26; het scherm is met een 0.36-assessment bekeken in de browser.
- **Volgende:** fase 2 (collectorlaag, genormaliseerde datasets, hervatten).

## Toolbox levering 2.2 (0.35.0): af, lokaal gecommit

- Tools: ping (met grafiek), traceroute, MX lookup, SSL-certificaatcheck, lokale netwerkdiagnose, Wi-Fi-diagnose.
  Nieuwe helpers in `JorShell.Toolbox`: `Send-JorPing`, `Get-JorTlsCertificate`, `Get-JorLocalNetwork`, `Get-JorWifiStatus`
  (wlanapi, taalonafhankelijk).
- **Bewust niet gebouwd in 2.2:**
  - het WLAN-rapport via netsh en UAC (verhoging werkt alleen voor wijzigende uitvoeringen, niet voor een
    leestool);
  - ASN bij traceroute (optioneel in het plan);
  - een poort-25-test vanuit MX lookup (de MX-hosts zijn geen doel van de run; de tool verwijst naar de
    TCP-poortdiagnose).
- **Niet getest:** een verbonden Wi-Fi-adapter (de testcomputer zat op Ethernet). De tools zijn wel echt gedraaid
  tegen publieke doelen.
- **Opstarttijd** (3×, mediaan, koud): 0.35.0 21,94 s tegen 0.34.0 21,20 s, direct na elkaar gemeten. De machine was
  vandaag trager dan eerder (0.34.0 gaf toen 19,56 s); het verschil valt binnen de spreiding. De Toolbox laadt niet bij het starten.
- **Volgende:** levering 2.3 (e-mailauthenticatie, NDR-uitleg, mailheader-analyse, M365-connectiviteit, VoIP/SIP).

## Ochtendcheck (0.34.0, spec 002): af, lokaal gecommit

- Actie `monitor.morningcheck` (vijf signalen), gedeelde functies `Get-JorExpiringData`, `Test-JorExternalAddress`,
  `Get-JorSkuDisplayName`, `Get-JorFreeSku`, `Get-JorCheckErrorKind`; blok in Alle tenants (bij één tenant op Start).
- **Nog te doen door Jordy:** handmatige test op een tenant met app-registratie en een met eigen account.
- **Opstarttijd** (3×, mediaan, server / UI): 0.33.0 koud 18,79 / 19,35 s; 0.34.0 koud 19,56 / 20,27 s, warm 19,14 / 19,86 s.
  Binnen de spreiding van deze dag (0.30.0 gaf 19,66 s); de actie laadt niet bij het starten.

## Assessment 2.0 fase 3 (0.33.0): af, lokaal gecommit, wacht op Jordy

- Nieuw rapport: HTML (licht, in- en uitklappen), printversie en PDF via headless Edge (1,3 tot 1,5 s), Excel met
  zes tabbladen; oude rapporten worden bij downloaden opnieuw gemaakt (`reportVersion` 2); huisstijl via
  `report` in `config/jorshell.json`.
- **Voor de release:** Jordy bekijkt de PDF en de Excel één keer op een testtenant (spec, Oplevering fase 3).

## Assessment 2.0 fase 2 (0.32.0): af, lokaal gecommit, nog niet gepusht

- Uitzonderingen per tenant (Core `Get/Set/Remove-JorAssessmentException`, API onder
  `/api/tenants/:id/assessment-exceptions`, audit), score zonder geaccepteerde risico's, `frameworks`, `trend`,
  `accepted`/`acceptedByStatus`; scherm met trend, framework-blok en -filter, uitzonderingsdialoog en onderdeel
  Uitzonderingen; Start telt Geaccepteerd apart.
- **Opstarttijd** (3×, mediaan, server / UI met gegevens): warm 17,67 / 18,17 s; gelijk aan 0.31.1.

## Preview-garantie (0.31.1, spec 001): uitgebracht

- Sessietoken niet meer in de omgeving van server en runprocessen; preview gebonden aan tenant-GUID en
  aanmeldwijze; leeftijd opnieuw getoetst vlak voor de start; mislukt inplannen sluit de run af als `failed`.
- Nieuw: `Complete-JorRun` (Core) en `Start-JorRunTask` (Server). Spec en review blijven lokaal tot na de release
  (openbare repo).
- **Opstarttijd** (3×, mediaan, server / UI met gegevens): koud 18,24 / 18,94 s, warm 17,87 / 18,45 s. De meting start met een launcher-token: de sessie werkt na de wijziging in Start-JorShell.ps1.

## Assessment 2.0 fase 1 (0.31.0): uitgebracht

- Spec: `docs/specs/003-assessment-uitbreiding/` (lokaal). 30 nieuwe checks (CA-07 t/m 15, EXO-09 t/m 16,
  ID-11 t/m 19, INT-08 t/m 11); geen weggelaten. Elke niet-Info-check heeft `effort` en `impact`; 16 checks
  hebben een SCuBA-label, met bron in [../assessment-frameworks.md](../assessment-frameworks.md).
- Nieuw: licentie `DefenderO365`, drempel `caExclusionMax` (5), `version` in `summary.json`.
- **Opstarttijd** (3×, mediaan, server / UI met gegevens): 0.30.0 koud 19,66 / 20,29 s, warm 19,40 / 20,10 s;
  0.31.0 koud 19,32 / 19,99 s, warm 19,06 / 19,82 s. Geen verschil buiten de ruis; collectors laden niet bij het starten.
- **Volgende:** fase 2 (0.32.0): uitzonderingen, score, trend en frontend.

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

Jordy: de lokale commits 0.32.0 t/m 0.35.0 pushen (release). Daarna Toolbox-levering **2.3**, of de
configuratie-back-up afmaken.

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
