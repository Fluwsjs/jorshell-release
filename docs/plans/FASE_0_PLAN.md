# Fase 0 — Vangnet: plan

Status: **goedgekeurd 2026-12-13** ("Akkoord, volg je advies"). Branch: `platform/fase-0-vangnet`.

Antwoorden op de vragen (het advies is gevolgd):

1. Het Configuratie-werk staat op een eigen branch (`feature/config-backup`). Fase 0 gaat precies uit
   van `v0.26.0`.
2. Releasemodel zoals in A (ADR 0001).
3. `stable` wordt aan het eind van fase 0 gepusht. De eerste bèta-release (0.27.0) komt pas na een
   expliciete opdracht van Jordy.
4. Het migratiemechanisme wordt gebouwd met de eerste echte migratie (ADR 0002).
5. Werkt `typescript-eslint` niet met TypeScript 7, dan Oxlint.

## Doel

Een vangnet dat groen is op de huidige versie, vóórdat er iets aan het platform verandert:
karakteriseringstests (Pester + Playwright), frontend-lint/format/unit-tests, een bèta-kanaal in de
updater, feature flags en een migratiebeleid. Gebruikers van het stabiele kanaal merken niets.

**Nulpunt:** tag `v0.26.0` (commit `4099084`). Alle karakteriseringstests leggen het gedrag van die
versie vast. 

## Aanpak per onderdeel

### A. Releasekanalen en stable-branch — *release-engineer, security engineer*

Wat er nu is: een push naar `main` met een nieuwe `ModuleVersion` publiceert een gewone release.
De updater vraagt `GET /repos/{repo}/releases/latest`. GitHub geeft daar per definitie nooit een
pre-release terug, dus **alle bestaande installaties (≤ 0.26) zien bèta's nooit**. Daar bouw ik op.

Voorstel:

| | Branch | GitHub-release | Wie krijgt het |
|---|---|---|---|
| Bèta | `main` | pre-release | wie in JorShell kanaal *Bèta* kiest |
| Stabiel | promotie van een bèta | dezelfde release, vlag pre-release eraf | iedereen (standaard) |
| Hotfix stabiel | `stable` | gewone release | iedereen |

- `stable` maak ik van tag `v0.26.0`. Na een promotie spoel ik `stable` door naar die tag, zodat
  hotfixes uitgaan van wat stabiele gebruikers echt draaien.
- **Promoveren is een vlag, geen nieuwe build:** `gh release edit vX --prerelease=false --latest`.
  Stabiele gebruikers krijgen dan precies de bytes die de bètatesters gedraaid hebben. Er komt geen
  kanaalveld in het ondertekende manifest. De vlag kiest alleen *welke* ondertekende release; de
  handtekening en SHA-256 controleren de inhoud, en de updater installeert nooit een lagere versie.
- Versienummers blijven drie delen (`[version]` werkt overal door). De bètalijn loopt een minor
  voor op stabiel (stabiel 0.26.x, bèta 0.27.x).
- **Updater:** `updates.channel` in `config/jorshell.json` (`stable` | `beta`, standaard `stable`).
  - Stabiel gebruikt **exact het huidige codepad** (`/releases/latest`).
  - Bèta vraagt `/releases?per_page=30`, slaat drafts over, kiest de hoogste versie en doet daarna
    dezelfde controles op manifest, handtekening, grootte en SHA-256 als nu.
  - De cache `update-check.json` krijgt het kanaal als sleutel.
- **Terug van bèta naar stabiel:** geen downgrade. Je blijft op je bètaversie tot er een stabiele
  versie is die hoger is. Dat zegt de UI ook. `-Rollback` blijft zoals het is.
- **UI:** in het gebruikersmenu (waar nu "Controleren op updates" staat) een keuze *Stabiel / Bèta*
  met één regel uitleg. API: `GET /api/update` krijgt het veld `channel` erbij;
  `PUT /api/update/channel` slaat het op.
- **Workflow:** releasejob ook op `stable`. Op `main` met `--prerelease`, op `stable` zonder.
  Alle actions pin ik op een commit-SHA, want ik raak de workflow toch aan (auditpunt). Nieuwe jobs:
  frontend-lint/test en e2e.

Bestanden: `.github/workflows/release.yml`, `src/JorShell.Core/Private/JorUpdate.ps1`,
`Public/Get-JorUpdateStatus.ps1`, `Public/Install-JorUpdate.ps1`, `Public/Get-JorConfig.ps1`,
nieuw `Public/Set-JorUpdateChannel.ps1`, `JorShell.Core.psd1`, `Server/Private/JorUpdateApi.ps1`,
`Server/Public/Start-JorShellServer.ps1`, `frontend/src/components/TopBar.tsx`, `api.ts`, `types.ts`,
`tests/JorShell.Update.Tests.ps1`, README (sectie Ontwikkelen/Releasen).

Risico's en afdekking:
- *Een bèta komt per ongeluk bij stabiele gebruikers.* Het kanaal volgt de branch in de workflow,
  het stabiele codepad blijft ongewijzigd, en er zijn Pester-tests met een nagebootste GitHub-lijst
  (pre-release en release door elkaar, drafts, ongeldige tags, hogere en lagere versies).
- *Bestaand gedrag:* een push naar `main` met een nieuwe versie wordt een **bèta** in plaats van
  een stabiele release. Dat is bewust; het komt in de README en in ADR 0001.
- *JorShell schrijft voor het eerst `jorshell.json`.* Dat gaat met lezen, wijzigen en schrijven:
  andere sleutels (poort, retentie) blijven staan, schrijven is atomair (tijdelijk bestand en dan
  hernoemen), vooraf komt er een `jorshell.json.bak`. Dat is getest. De opmaak van het bestand kan
  veranderen.

### B. Feature flags — *software-architect*

- Een register in code: per flag een standaardwaarde voor stabiel en voor bèta. Een
  ontwikkelcheckout telt als bèta.
- Uitzetten of aanzetten per flag kan in `config/jorshell.json` → `features` (`true`/`false`).
- De flag volgt het **gekozen kanaal**, niet de build. Zo werkt promoveren met de vlag (zelfde
  bytes, flags uit voor stabiel).
- Onbekende flags in de config geven een waarschuwing in het log, geen fout. Zo breekt een config
  van een nieuwere versie een oudere versie niet.
- Beschikbaar als `(Get-JorConfig).Features` en `Test-JorFeature`. In `/api/session` komt het veld
  `features` erbij (additief); in de frontend `useFeature(name)`.
- In fase 0 staat er nog geen echte werkruimte in het register; de tests gebruiken een testflag.
  Fase 1 bepaalt of routes van een uitgezette werkruimte 404 geven of niet geregistreerd worden.

Bestanden: `Get-JorConfig.ps1`, nieuw `Public/Test-JorFeature.ps1`, `Start-JorShellServer.ps1`
(`/api/session`), `frontend/src/lib/features.ts`, `types.ts`, `tests/JorShell.Core.Tests.ps1`.
Risico: alleen additieve velden; oude versies negeren onbekende sleutels in `jorshell.json`
(gecontroleerd: `Get-JorConfig` valideert alleen poort en retentie).

### C. Karakteriseringstests in Pester — *QA-engineer, PowerShell-engineer*

Er is al veel: manifests, veiligheidsflow (preview-binding), runs in een eigen proces, audit, en een
integratietest die een echte server start met fixture-acties. Daar bouw ik op in plaats van
opnieuw te beginnen.

1. **Testserver als gedeelde helper:** het `BeforeAll` van de integratietest gaat naar
   `tests/support/JorTestServer.ps1` (tijdelijke config/data/acties, twee fixture-tenants,
   leesactie `test.demo.rows`, destructieve actie `test.files.wipe`, een fixture-assessment).
   Pester-contracttests en Playwright gebruiken hem allebei. Dit is verplaatsen, geen wijziging:
   het aantal tests en de asserts blijven gelijk.
2. **API-contracttests voor alle 46 routes:** per route een voorbeeldrequest zoals de frontend die
   stuurt, en de *vorm* van de response (veldnamen en JSON-typen, recursief) als snapshot in
   `tests/contracts/*.json`. Waarden zoals id's en tijden vergelijk ik niet.
   - Bijwerken kan alleen bewust (`-UpdateSnapshots`), en de wijziging is zichtbaar in de diff.
   - Een **inventaristest** leest alle `Add-PodeRoute`-regels en faalt als een route geen contract
     heeft.
   - Routes die een echte tenant, een bestandsdialoog of een herstart nodig hebben
     (aanmelden, `packages/pick`, `restart`, `update` POST) leg ik vast op het foutpad (de server
     weigert netjes) én op handlerniveau met mocks voor het succespad.
3. **Consolecommando's:** een snapshot van alle geëxporteerde `Jor*`-commando's met
   parameternamen, typen en of ze verplicht zijn (`tests/contracts/console-commands.json`).
   Verdwijnt of verandert er een, dan faalt de test.
4. **Bestandsformaten van 0.26:** gouden bestanden in `tests/fixtures/0.26/` (`jorshell.json`,
   `tenants.json`, `roletemplates.json`, een run met resultaat, auditregels, een assessment, een
   on/offboarding-dossier, `update-check.json`), geanonimiseerd. De test controleert dat de huidige
   code ze leest. Dit is de basis van het migratiebeleid (E).
5. **Kernpaden:** eerst een gat-analyse van de bestaande tests voor manifest-loader,
   runner-protocol, preview-binding en audit. Daarna alleen aanvullen wat ontbreekt. Voor het
   runner-protocol leg ik minimaal vast welke berichten de runner naar de server stuurt
   (een opgenomen run).

Geheimen: de contracttests zoeken in alle responses, logs en exports van de fixture-runs naar de
fixture-geheimen (token, certificaatwachtwoord, run-secret). Vinden ze er een, dan faalt de test.

### D. Frontend: ESLint, Prettier, Vitest, Playwright — *frontend-engineer, QA-engineer*

- **ESLint** (flat config) met `typescript-eslint`, `react-hooks` en `jsx-a11y` (helpt bij WCAG).
  Lint moet groen zijn zonder blanco uitzonderingen.
  - Bevindingen los ik op in kleine commits.
  - Wijzigingen die gedrag kunnen raken, zoals `exhaustive-deps`, voer ik **niet** automatisch door.
    Die bekijk ik apart, en pas nadat de e2e-tests staan.
  - **Risico, te verifiëren:** het project gebruikt TypeScript **7.0.2** (de native versie). Die
    heeft geen klassieke JS-API meer (alleen `typescript/unstable/*`), en `typescript-eslint` leunt
    daarop. Werkt dat niet, dan zie vraag 5.
- **Prettier** krijgt instellingen die de huidige stijl volgen (enkele quotes, puntkomma's,
  regelbreedte zoals nu), zodat de herformattering klein blijft.
  - Eén losse commit `style:` die alleen formatteert, plus `.git-blame-ignore-revs`.
  - Vóór die commit meld ik hoeveel regels er veranderen.
  - `eslint-config-prettier` voorkomt dat de twee elkaar tegenspreken.
- **Vitest** alleen voor logica (`src/lib/*`, foutafhandeling in `api.ts`, `isView` en dergelijke),
  in een node-omgeving. Geen componenttests in fase 0.
- **Playwright e2e** (`frontend/e2e/`):
  - **Browser:** `channel: 'msedge'`. Dat is de Edge die op de machine staat, precies wat het
    JorShell-venster gebruikt. Er wordt dus geen browser gedownload, en op `windows-latest` in CI
    staat Edge er al.
  - **Backend:** de **echte Pode-server** met de testserver-helper uit C1, die de gebouwde `dist`
    serveert (zoals in productie). Aanmelden gaat via `/auth?token=…`.
  - **Gemockt in de browser** (`page.route`) wordt alleen wat een echte tenant nodig heeft:
    aanmeldstatus, en voor de onboarding-preview de run-start, de SSE-stroom en het resultaat.
    De mock-bestanden worden in de test vergeleken met de contract-snapshots uit C2, zodat een mock
    niet ongemerkt afwijkt van de echte API.
  - **Flows:**
    1. Tenant kiezen: wisselen, Start toont de tenant, de keuze blijft na herladen.
    2. Leesactie en export: run starten, live log, tabel met 3 rijen, CSV-download met de juiste
       inhoud.
    3. Wijzigende actie: preview, tenantnaam typen, uitvoeren. Daarna staan de bestanden in de
       fixturemap en heeft het auditlog een preview- en een uitvoerregel.
    4. Assessment openen: score, belangrijkste bevindingen, een bevinding openen.
    5. Onboarding-preview: formulier invullen, preview starten, de gemockte stappen en uitkomst
       zien.
- npm-scripts: `lint`, `format`, `format:check`, `test`, `e2e`. Alleen devDependencies, met exacte
  versies en `package-lock.json`. Er komt niets in de bundel.

### E. Migratiebeleid voor config en data — *software-architect, release-engineer*

Wat er nu is: geen enkel config- of databestand heeft een formaatversie. Rollback wisselt alleen
`current.txt`/`previous.txt`. Config en data worden gedeeld door de twee geïnstalleerde versies.

Beleid (ADR 0002):

1. **Liefst additief.** Nieuwe velden zijn optioneel en hebben een standaardwaarde, en lezers
   negeren onbekende velden. Dan is er geen migratie nodig en leest de vorige versie na
   `-Rollback` alles gewoon.
2. **Breekt een formaat toch, dan:**
   - krijgt de opslag een formaatversie in `data/format.json` en/of `configVersion`;
   - draait de migratie bij het starten, vóór de server;
   - komt er eerst een back-up in `data/backups/migrations/<van>-naar-<naar>-<tijd>/` met een
     beschrijving;
   - schrijft de migratie atomair, mag hij vaker draaien zonder schade (idempotent), en komt hij in
     log en audit.
3. **Nieuwer formaat dan bekend:** JorShell start niet en legt uit wat er aan de hand is. Het
   overschrijft niets.
4. **Rollback:** de launcher (`JorShell.ps1 -Rollback`, die met elke release meekomt) zet na
   bevestiging de back-up van die migratie terug. De gemigreerde data bewaart hij ook als back-up.
5. **Per migratie** een test met gouden bestanden van het oude formaat (C4). De test controleert het
   verwachte resultaat en of terugzetten werkt.
6. Migratieback-ups blijven bewaard zolang de vorige versie er nog staat. Daarna ruimt JorShell ze
   op.

Wanneer bouwen: **advies om het mechanisme (punt 2 t/m 4) pas te bouwen bij de eerste echte
migratie** (waarschijnlijk fase 1). In fase 0 komen het beleid, de gouden bestanden en de leestests.
De reden: de launcher die de rollback regelt, komt met dezelfde release als die eerste migratie
mee. Er gaat dus niets verloren, en we bouwen geen raamwerk zonder één echte migratie om het mee te
testen. Zie vraag 4.

### F. Documentatie en meten — *technisch schrijver*

- `docs/plans/PLATFORM_STATUS.md`, de startprompt en de master prompt staan in `docs/plans/` (al
  gedaan).
- ADR's na akkoord: `docs/adr/0001-releasekanalen.md`, `0002-migratiebeleid.md`,
  `0003-feature-flags.md`.
- `tests/Measure-JorStartup.ps1`: de meting uit deze sessie, herhaalbaar na elke fase (zie
  PLATFORM_STATUS).
- README: sectie Ontwikkelen aangevuld met kanalen, releasen en tests draaien. CHANGELOG bijgewerkt.

## Volgorde van commits

Eerst het vangnet, dan pas de wijzigingen die erdoor gedekt worden.

1. `docs:` plannen, status, ADR's · `chore:` meetscript
2. `refactor(test):` testserver als gedeelde helper (asserts ongewijzigd)
3. `test:` API-contracten en inventaristest · 4. `test:` consolecommando's
5. `test:` gouden bestanden 0.26 · 6. `test:` aanvullingen kernpaden
7. `chore(frontend):` ESLint- en Prettier-config · 8. `fix(frontend):` lintbevindingen (klein, per
   soort)
9. `style(frontend):` Prettier-formattering (los) en `.git-blame-ignore-revs`
10. `test(frontend):` Vitest · 11. `test(e2e):` Playwright met 5 flows
12. `feat:` feature flags · 13. `feat(update):` bèta-kanaal met UI
14. `ci:` kanalen per branch, SHA-pinning, lint-, test- en e2e-jobs
15. `docs:` CHANGELOG, README, status
16. Branch `stable` van `v0.26.0`: lokaal aanmaken, pushen alleen na jouw akkoord (vraag 3)

## Verificatie

- `.\tests\Invoke-JorQualityCheck.ps1`; `npm run lint`, `format:check`, `typecheck`, `test`,
  `build`; `npm run e2e`: alles groen.
- Opstarttijd gemeten met `tests/Measure-JorStartup.ps1` (koud en warm, 3×, mediaan). Fase 0 voegt
  niets toe aan het opstartpad, behalve het lezen van twee extra sleutels uit `jorshell.json`.
- Zelf getest met de fixtureserver: de 5 flows. **Door jou te testen** (echte tenant):
  - aanmelden;
  - een Graph-leesactie met export;
  - een wijzigende actie op een testtenant van preview tot uitvoeren;
  - de onboarding-preview;
  - het updatekanaal wisselen in een geïnstalleerde kopie, na de eerste bèta-release.

## Wat ik in fase 0 bewust niet doe

- Startsnelheid verbeteren: de meting laat zien waar de winst zit (zie PLATFORM_STATUS), maar dat is
  een eigen wijziging.
- Componenttests en een toegankelijkheidsscan (axe) in de e2e-suite.
- Dependabot, een LICENSE, een installer die zelf het bèta-kanaal kiest.

## Klaar als

- Alle bestaande checks en de nieuwe tests zijn groen op de huidige versie.
- De e2e-suite is groen.
- De updater kiest per kanaal de juiste release (Pester, met nagebootste GitHub).
- De eerste echte bèta-release is gelukt, als je daar akkoord voor geeft.
