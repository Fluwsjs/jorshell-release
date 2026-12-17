# JorShell Platform: status

Laatst bijgewerkt: 2026-12-17 (sessie 2).

## Begin hier (elke nieuwe sessie)

1. Dit bestand.
2. [STARTPROMPT_JorShell_Platform.md](STARTPROMPT_JorShell_Platform.md): hoe er gewerkt wordt. Gaat
   vóór de master prompt.
3. [MASTER_PROMPT_JorShell_Platform.md](MASTER_PROMPT_JorShell_Platform.md): de opdracht.
4. Het plan van de huidige fase: [FASE_2_PLAN.md](FASE_2_PLAN.md). Eerder: [FASE_1_PLAN.md](FASE_1_PLAN.md). Fase 0: [FASE_0_PLAN.md](FASE_0_PLAN.md).

## Huidige fase

**Fase 1: Platform generaliseren, goedgekeurd en gemerged** (2026-12-17, "Akkoord, merge"). `main` @ `4e4075f` staat op origin; geen versie verhoogd. **Fase 2: plan ingediend** ([FASE_2_PLAN.md](FASE_2_PLAN.md), 5 vragen), wacht op akkoord. Alle branches staan op origin.

- **Branch:** `platform/fase-1-platform`, lokaal en niet gepusht. `main` (met fase 0) staat op
  origin; de CI daar is groen.
- **Gebouwd:**
  - manifest v2 (ADR 0004), met de 37 acties ongewijzigd;
  - doelvalidatie;
  - `New-JorCheckResult`;
  - tool-runs via pseudo-tenant `_local` en `/api/tools`;
  - verhoogde run via UAC met een pipe (ADR 0005);
  - auditketen met `Test-JorAuditChain` (ADR 0006);
  - `JorShell.Cases` met `/api/cases`;
  - de sectie Werkruimtes in de navigatie, lui geladen.
- **Flags:** `toolbox` en `cases` staan in beide kanalen uit.
- **Opslagadvies:** ADR 0007 is een voorstel en wacht op Jordy. Advies: JSON houden en `-Last`
  vanaf het einde laten lezen.
- **Verificatie:**
  - 617 Pester-tests en PSSA groen;
  - 15 Vitest-tests;
  - 7 Playwright-tests (de navigatie met flags uit is identiek aan 0.26);
  - lint, opmaak en typecheck groen;
  - 61 routes in het contract.
- **Opstarttijd na fase 1** (5×, mediaan): koud **17,21 s**, warm **16,56 s**. Geen toename.
- **Bundel:** 575,3 kB (+2,7 kB). Toolbox en Dossiers zijn eigen chunks.
- **Jordy test met de hand:**
  1. Een verhoogde fixture-run: UAC toestaan, weigeren en annuleren.
  2. De rooktest van fase 0 op een echte tenant.
- **Open:**
  - de stappen van workflow-events staan nog niet in het contract;
  - de 31 uitgestelde lintwaarschuwingen;
  - de toetsenbordbediening van de splitter;
  - het schrijven van een auditregel kost 5,7 ms (was 1,9 ms).

**Fase 0: Vangnet, goedgekeurd** door Jordy op 2026-12-17 ("goedgekeurd").

- **Lokaal naar `main` gemerged** (fast-forward naar `e3c9cae`). `main` is **nog niet gepusht**;
  dat is vraag 5 van het plan van fase 1. Pushen maakt geen release, want 0.26.0 bestaat al.
- **Branch `stable`** staat op origin, op `4099084` (`v0.26.0`). De workflow daar is die van 0.26:
  alleen tests, geen release. **De eerste hotfix op `stable` moet de ci-commit `8ba84f9`
  cherry-picken**, anders publiceert `stable` niets.
- **Configuratie-back-up (werk in uitvoering)** staat op een eigen branch,
  `feature/config-backup` (`21c9712`, vanaf `main`). Hij hoort niet bij dit traject.
- **Branch `ui-redesign`** is op 14-12 in deze map gemaakt, vanaf `1be4790` (een tussenstand van
  fase 0), met drie docs-commits (`docs/ui-redesign/`). Dat is een apart traject; de volgorde ten
  opzichte van fase 1 is vraag 4.
- **Geen versie verhoogd, niets uitgebracht.** De eerste bèta (0.27.0) brengt alleen Jordy uit,
  op zijn uitdrukkelijke opdracht. CHANGELOG heeft al een kopje `## 0.27.0`.

### Wat fase 0 opleverde

| Onderdeel | Waar |
|---|---|
| Testserver als gedeelde helper | `tests/support/JorTestServer.ps1` |
| API-contract van alle 47 routes, plus geheimen-zoektest | `tests/JorShell.Contract.Tests.ps1`, `tests/contracts/api.json` |
| Contract van alle consolecommando's | `tests/contracts/console-commands.json` |
| Protocol met het runproces | `tests/JorShell.Runner.Tests.ps1`, `tests/contracts/runner.json` |
| Gouden bestanden van 0.26 en een leestest | `tests/fixtures/0.26`, `tests/JorShell.Formats.Tests.ps1` |
| Extra test previewbinding (andere tenant) | `tests/JorShell.Actions.Tests.ps1` |
| Oxlint, Prettier, Vitest (15 tests) | `frontend/.oxlintrc.json`, `.prettierrc.json`, `src/**/*.test.ts` |
| Playwright, 5 kernflows in Edge | `frontend/e2e`, `tests/support/Start-JorE2EServer.ps1` |
| Feature flags (ADR 0003) | `Private/JorFeature.ps1`, `Test-JorFeature`, `/api/session` → `features`, `useFeature` |
| Bètakanaal (ADR 0001) | `Get-JorLatestRelease -Channel`, `Set-JorUpdateChannel`, `PUT /api/update/channel`, gebruikersmenu |
| CI: kanalen per branch, gepinde actions, frontend- en e2e-stappen | `.github/workflows/release.yml` |

**Bestaand gedrag dat veranderde** (vooraf gemeld in het plan):

- `/api/session` en `GET /api/update` hebben nieuwe velden. Dat is additief.
- Een push naar `main` met een nieuwe versie wordt een bèta (prerelease), geen stabiele release
  meer. Dit staat in de README.
- `jorshell.json` mag `updates.channel` en `features` bevatten. Een ongeldige waarde geeft bij het
  starten een duidelijke fout; een config van 0.26 werkt ongewijzigd (getest).
- De testseed gebruikt nu de echte assessment van 0.26. Zo legt `api.json` de volledige
  assessmentvorm vast.

### Wat Jordy zelf moet testen

Dit kan ik niet zelf testen, want het vraagt een echte tenant of een geïnstalleerde release:

1. **Echte tenant aanmelden:** in JorShell vanuit de repository een eigen tenant kiezen en
   aanmelden met je beheerdersaccount. De pil rechtsboven wordt *Verbonden*.
2. **Leesactie en export:** *Alle acties* → *Gebruikers* (`entra.users.list`) → Uitvoeren. Daarna
   de export als CSV en als Excel. Beide bestanden openen.
3. **Wijzigende actie op een testtenant:** bijvoorbeeld *Groepsleden toevoegen* met een testgroep.
   Preview, controleren, uitvoeren. Daarna in het *Auditlog* één preview- en één uitvoerregel.
4. **Assessment openen** van een echte tenant: score, top 10, een bevinding openen.
5. **Onboarding-preview** met een functieprofiel: de geplande stappen kloppen met het profiel.
6. **Na de eerste bèta (0.27.0)**, op de geïnstalleerde 0.25/0.26: die moet **geen** update zien.
   Zet je in 0.27 het kanaal op Bèta, dan staat `updates.channel` in
   `%LOCALAPPDATA%\JorShell\config\jorshell.json`, met een `.bak` ernaast.

## Uitgangssituatie (gecontroleerd 2026-12-13)

| Punt uit de audit | Gecontroleerd |
|---|---|
| Versie 0.26 | ✓ 0.26.0. Tag `v0.26.0` bestaat al op origin (gemaakt door de release-pipeline). |
| ~100 / ~21 / ~51 bestanden (Core / Server / frontend) | ✓ precies 100 / 21 / 51 |
| 37 acties | ✓ 37 gecommit. Met de niet-gecommitte `config.backup.run` erbij 38. |
| 8 collectors | ✓ |
| 46 API-routes | ✓ 44 onder `/api`, plus `/auth` en `/` |
| PSScriptAnalyzer schoon, 425 tests groen | ✓ schoon. **429** tests groen in de werkmap, inclusief de tests van de niet-gecommitte Configuratie-back-up. Duur 140 s. |
| Typecheck strict groen | ✓ (TypeScript 7.0.2, native, 1,2 s) |
| Geen ESLint/Prettier/Vitest/Playwright | ✓ |
| Eén JS-bundel van 563 kB | Nu **571 kB** (`dist` van 13-12, inclusief Configuratie-wijzigingen); geen lazy loading |
| Venster = Edge/Chrome in app-modus, één runner-script | ✓ |
| Repo openbaar, geen LICENSE, `docs/` leeg, actions op tag gepind | ✓ (`@v4`) |
| `review/professioneel/` | Bestaat niet. Alleen `REVIEW_PROMPT_JorShell.md` in de root, zonder uitkomst. |

Wat verder opviel en meetelt voor het plan:

- **Updater:** vraagt `/releases/latest`. GitHub geeft daar nooit een pre-release terug, dus
  installaties ≤ 0.26 zien bèta's nooit. De geïnstalleerde kopie op deze machine is 0.25.0.
- **Config/data:** geen enkel bestand heeft een formaatversie. `Get-JorConfig` negeert onbekende
  sleutels in `jorshell.json` (valideert alleen poort en retentie). Nieuwe sleutels zijn dus
  achterwaarts compatibel.
- **Naamconflict:** "dossiers" bestaat al. Dat zijn on- en offboardingdossiers:
  `/api/tenants/:id/dossiers`, `JorDossier.ps1`, de tegel "Open dossiers" op Start. De master prompt
  gebruikt "Dossiers" voor tickets. Dat moet vóór fase 1 opgelost zijn (zie Openstaand).
- **TypeScript 7.0.2** heeft geen klassieke JS-API meer (alleen `typescript/unstable/*`). Dat is
  een risico voor `typescript-eslint` (vraag 5).
- **Frontend-navigatie:** zonder router. De weergave staat in `useLocalStorage('jorshell.view')`.

## Opstarttijden

**Methode:** `.\tests\Measure-JorStartup.ps1 -Runs 3`. Het meet het volgende:

- Het start `pwsh -NoProfile -File Start-JorShell.ps1 -NoBrowser -SkipBuild` op een **kopie** van
  `config/` en `data/` (zonder `data/browser`), via `JORSHELL_CONFIG_PATH` en `JORSHELL_DATA_PATH`.
- *Server:* de tijd vanaf de processtart tot `/api/health` 200 geeft.
- *UI-data:* daarna ook `index.html`, de JS-bundel, `/api/actions` en `/api/tenants`.
- *Koud* = een nieuwe PowerShell module-analysecache per run (`PSModuleAnalysisCachePath`).
  *Warm* = een gedeelde cache die al gevuld is. De bestandscache van Windows kan zonder herstart
  niet geleegd worden. "Koud" is dus PowerShell-koud, niet koud na een herstart.
- Het venster (Edge) zit niet in de meting.

| Fase | Datum | Koud server / UI-data (mediaan) | Warm server / UI-data (mediaan) | Opmerking |
|---|---|---|---|---|
| Nulmeting (0.26.0 + werkmap) | 2026-12-13 | **18,99 s / 19,83 s** | **18,49 s / 19,19 s** | 3× elk; ruw: koud 19,66/18,99/18,65 s, warm 18,49/18,62/18,45 s (server) |
| Na fase 0 | 2026-12-17 | **18,07 s / 18,49 s** | **18,44 s / 18,85 s** | 3× elk; ruw: koud 18,00/18,07/18,38 s, warm 18,44/18,16/18,51 s (server). Geen toename. |

De JS-bundel is na fase 0 572,6 kB (was 571 kB), door de keuze van het updatekanaal.

**Waar de tijd zit** (losse meting, zelfde machine):

- Modulecontrole 0,2 s, Core importeren 0,7 s, Server importeren 1,5 s, acties laden 0,8 s,
  opruimen van runs 0,35 s.
- De rest (~14 s) zit in `Start-PodeServer`: elke Pode-runspace importeert Core en Server opnieuw.
- Met 1 thread is de server na 13,0 s klaar, met 4 threads (standaard) na 16,9 s. Dat is ~1,3 s per
  extra thread.
- **Gevolg voor het ontwerp:** nieuwe werkruimtes mogen **niet** in `JorShell.Core` komen, anders
  stijgt de opstarttijd met elke runspace. Ze worden losse modules die pas bij het eerste gebruik
  laden.
- Hier zit ook duidelijke winst voor later. Dat valt buiten fase 0.

## Besluiten

Goedgekeurd op 2026-12-13. D-001 t/m D-003 en D-006 staan als ADR in `docs/adr/`.

| # | Besluit | Waar | Rol |
|---|---|---|---|
| D-001 | `main` → bèta (GitHub-prerelease), `stable` → stabiel en hotfixes. Promoveren = de vlag prerelease eraf halen, dezelfde build. | [ADR 0001](../adr/0001-releasekanalen.md) | Release-engineer |
| D-002 | Updatekanaal in `jorshell.json` → `updates.channel`, standaard stable. Het stabiele codepad blijft ongewijzigd. Geen downgrade bij terug naar stabiel. | [ADR 0001](../adr/0001-releasekanalen.md) | Release-engineer, security |
| D-003 | Feature flags volgen het gekozen kanaal (een ontwikkelcheckout telt als bèta), met een override in `jorshell.json` → `features`. | [ADR 0003](../adr/0003-feature-flags.md) | Architect |
| D-004 | Karakterisering met de echte server en fixture-data. Alleen tenant-afhankelijke responses worden gemockt, en elke mock wordt met `api.json` vergeleken. | `frontend/e2e/support.ts` | QA |
| D-005 | Playwright op de geïnstalleerde Edge (`channel: 'msedge'`). | `frontend/playwright.config.ts` | QA, security |
| D-006 | Migratie liefst additief. Het mechanisme komt pas met de eerste echte migratie. | [ADR 0002](../adr/0002-migratiebeleid.md) | Architect, release |
| D-007 | **Oxlint** in plaats van ESLint: `typescript-eslint` 8.75 ondersteunt TypeScript 7 niet (peer `<6.1.0`). Regels: correctness, React-hooks, jsx-a11y. | `frontend/.oxlintrc.json` | Frontend-engineer |
| D-008 | Actions in CI gepind op de SHA van hun nieuwste **v4**-release, geen sprong naar v7/v8. Een majorupdate is een losse wijziging. | `.github/workflows/release.yml` | Release-engineer, security |

## Openstaand en vragen aan Jordy

**Uit fase 0:**

- **Lintwaarschuwingen die gedrag raken (31):** React-compilerregels (`set-state-in-effect` e.d.)
  en 4× `exhaustive-deps`. Ze staan bewust als waarschuwing, zoals in het plan. Nu de e2e-tests
  staan, kunnen ze per soort opgelost worden; daarna gaan ze naar `error` en krijgt
  `npm run lint` de optie `--deny-warnings`.
- **Splitter niet met het toetsenbord te bedienen** (WCAG 2.5.7, slepen). Staat als uitzondering
  met reden in `Splitter.tsx`. Hoort bij de UI-fase.
- **Workflowstappen in het contract:** de `step`-gegevens van workflow-events staan nog niet in
  `api.json`, want geen fixture-actie stuurt ze. De onboarding-mock gebruikt daarom de stappen uit
  de resultaatrijen. Een fixture-workflow met stappen erbij is een kleine aanvulling.
- **Eén keer een wisselvallige Pester-test gezien:** 1 van 4 volledige runs had 1 mislukte test.
  Hij kwam niet terug en ik weet niet welke het was. Komt hij terug, dan de naam noteren en
  oplossen.
- **Twee trajecten op één map:** `ui-redesign` en het platformtraject delen `C:\web\shell`. Eén
  worktree per traject voorkomt dat het ene het andere van branch wisselt.

**Voor fase 1**, vóór de start te beslissen:

- **Naamconflict "dossiers":** on/offboarding gebruikt het woord al. Voorstel: de ticketdossiers
  heten in de UI anders (bijvoorbeeld *Meldingen* of *Tickets*), of on/offboarding wordt
  hernoemd. API blijft `/api/cases/…`.
- **Elevation per run:** een proces dat via UAC (`-Verb RunAs`) start, kan zijn stdout niet aan een
  niet-verhoogde ouder doorgeven. Het runner-protocol (nu vastgelegd in `runner.json`) heeft
  daarvoor een named pipe of een bestandskanaal nodig.
- **SQLite:** PowerShell heeft geen ingebouwde SQLite. Het vraagt `Microsoft.Data.Sqlite` met een
  native DLL (supply chain, ondertekening, grootte). JSONL met een index is het alternatief.
- **Routes van een uitgezette werkruimte:** niet registreren of 404 geven (ADR 0003).
- **Wi-Fi via `netsh wlan`:** de uitvoer is per taal anders. Beter is de Native Wifi API
  (`wlanapi.dll`). Te beslissen in fase 2.
- **LICENSE:** de repo is openbaar zonder licentie. Dat is jouw keuze; het valt buiten dit traject.
- **Startsnelheid:** de winst zit in minder runspaces of minder modulecode per runspace. Dat kan als
  losse verbetering.

## Volgende sessie: eerst doen

- **Controleer eerst de branch** (`git branch --show-current`). Het redesign-traject deelt deze
  map.
- **Nog geen akkoord op het plan van fase 1:** de antwoorden verwerken in `FASE_1_PLAN.md` en het
  plan opnieuw voorleggen.
- **Akkoord gegeven:**
  1. Op `platform/fase-1-platform` beginnen met commit 1 uit het plan: de snapshot van de
     manifests en de rollbacktest met 0.26.
  2. Daarna de volgorde van commits in het plan aanhouden. Opstarttijd meten na B, E en aan het
     eind.
