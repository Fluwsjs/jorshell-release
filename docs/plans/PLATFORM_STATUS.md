# JorShell Platform: status

Laatst bijgewerkt: 2026-12-13 (sessie 1).

## Begin hier (elke nieuwe sessie)

1. Dit bestand.
2. [STARTPROMPT_JorShell_Platform.md](STARTPROMPT_JorShell_Platform.md): hoe er gewerkt wordt. Gaat
   vóór de master prompt.
3. [MASTER_PROMPT_JorShell_Platform.md](MASTER_PROMPT_JorShell_Platform.md): de opdracht.
4. Het plan van de huidige fase: [FASE_0_PLAN.md](FASE_0_PLAN.md).

## Huidige fase

**Fase 0: Vangnet.** Het plan is ingediend; **we wachten op akkoord van Jordy**.

- Branch: `platform/fase-0-vangnet`, lokaal aangemaakt van `main` @ `4099084` (= tag `v0.26.0`).
  Nog niet gepusht.
- Er is nog geen code gewijzigd. Alleen `docs/plans/` is nieuw, en de master prompt is van de root
  naar `docs/plans/` verplaatst. Er is nog niets gecommit.
- In de werkmap staat werk dat nog niet af is en niet bij dit traject hoort: de
  Configuratie-back-up. Dat zijn `actions/config.backup.run/`, `actions/_config/`,
  `tests/JorShell.ConfigBackup.Tests.ps1` en wijzigingen in `README.md`, `products.ts` en
  `JorActionManifest.ps1`. Wat ermee moet gebeuren is vraag 1.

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

**Methode:** het script in `tests/Measure-JorStartup.ps1` (komt in de eerste commit van fase 0; nu
nog in de scratchpad van sessie 1). Het meet het volgende:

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

Voorgesteld in het plan van fase 0; **nog niet goedgekeurd**. Na akkoord worden het ADR's in
`docs/adr/`.

| # | Besluit (voorstel) | Waarom | Rol |
|---|---|---|---|
| D-001 | `main` → bèta (GitHub pre-release), `stable` → hotfixes. Promoveren = de vlag pre-release eraf halen, dezelfde build. | Bestaande installaties zien geen pre-releases. Stabiel krijgt exact wat getest is. Geen kanaalveld in het ondertekende manifest nodig. | Release-engineer |
| D-002 | Updatekanaal in `jorshell.json` → `updates.channel`. Het stabiele codepad blijft ongewijzigd. Geen downgrade bij terug naar stabiel. | Minimaal risico voor stabiele gebruikers. | Release-engineer, security |
| D-003 | Feature flags volgen het *gekozen kanaal* (standaard per flag), met override in `jorshell.json` → `features`. | Promoveren met de vlag betekent dezelfde bytes in beide kanalen, dus de build kan het kanaal niet bepalen. | Architect |
| D-004 | Karakterisering met de **echte server en fixture-data**. Alleen tenant-afhankelijke responses worden gemockt, en die mocks worden met de contract-snapshots vergeleken. | Test het echte contract; mocks kunnen niet ongemerkt afwijken. | QA |
| D-005 | Playwright op de geïnstalleerde **Edge** (`channel: 'msedge'`). | Dezelfde engine als het JorShell-venster; er hoeft geen browser gedownload te worden. | QA, security |
| D-006 | Migratie liefst additief. Breekt een formaat, dan formaatversie, back-up vooraf, weigeren bij een onbekend nieuwer formaat, en terugzetten bij rollback via de launcher. Mechanisme pas bij de eerste echte migratie. | Geen raamwerk zonder echte migratie. De launcher met de rollback-code komt met die release mee. | Architect, release |

## Openstaand en vragen aan Jordy

**Vragen fase 0** (zie ook het antwoord in de chat):

1. Wat moet er gebeuren met het niet-gecommitte werk aan de Configuratie-back-up?
2. Akkoord met het releasemodel D-001 (main = bèta)?
3. Mag de branch `stable` naar origin, en wie publiceert de eerste bèta-release?
4. Het migratiemechanisme nu bouwen, of bij de eerste echte migratie (D-006)?
5. Als `typescript-eslint` niet met TypeScript 7 werkt: Oxlint, of ESLint met een losse
   TypeScript 5.9 alleen voor lint?

**Voor latere fases**, om vóór fase 1 te beslissen:

- **Naamconflict "dossiers":** on/offboarding gebruikt het woord al. Voorstel: de ticketdossiers
  heten in de UI anders (bijvoorbeeld *Meldingen* of *Tickets*), of on/offboarding wordt
  hernoemd. API blijft `/api/cases/…`.
- **Elevation per run:** een proces dat via UAC (`-Verb RunAs`) start, kan zijn stdout niet aan een
  niet-verhoogde ouder doorgeven. Het runner-protocol heeft daarvoor een named pipe of een
  bestandskanaal nodig. Dat is een ontwerppunt voor fase 1.
- **SQLite:** PowerShell heeft geen ingebouwde SQLite. Het vraagt `Microsoft.Data.Sqlite` met een
  native DLL (supply chain, ondertekening, grootte). Voor de advies-stap in fase 1 meeweg ik ook
  JSONL met een index als alternatief.
- **Wi-Fi via `netsh wlan`:** de uitvoer is per taal anders (Nederlandse Windows). Beter is de
  Native Wifi API (`wlanapi.dll`). Te beslissen in fase 2.
- **LICENSE:** de repo is openbaar zonder licentie (dus "alle rechten voorbehouden"). Dat is jouw
  keuze; het valt buiten dit traject.
- **Startsnelheid:** de winst zit in minder runspaces of minder modulecode per runspace. Dat kan als
  losse verbetering.

## Volgende sessie: eerst doen

- **Nog geen akkoord:** de antwoorden op de vragen hierboven verwerken in `FASE_0_PLAN.md` en
  opnieuw voorleggen.
- **Akkoord gegeven:**
  1. Op `platform/fase-0-vangnet` beginnen met commit 1 uit het plan: docs, ADR's en het meetscript
     `tests/Measure-JorStartup.ps1`. Het script staat in de scratchpad van sessie 1; als het weg is,
     opnieuw schrijven volgens de methode hierboven.
  2. Daarna de volgorde van commits in het plan aanhouden. Eerst de tests, dan de wijzigingen.
