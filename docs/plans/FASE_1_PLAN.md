# Fase 1: Platform generaliseren — plan

- **Status:** voorstel van 2026-12-17, wacht op akkoord van Jordy.
- **Branch:** `platform/fase-1-platform`, vanaf `main` @ `e3c9cae` (fase 0).
- **Bron:** master prompt §4, startprompt §3.

## Doel

Het platform klaarmaken voor de werkruimtes Toolbox, Troubleshooting en Dossiers, **zonder dat
iemand iets merkt**. Na fase 1 kan JorShell:

- een *tool* draaien zonder tenant, op deze computer (`local`) of naar een doel (`network`);
- zo'n run zo nodig verhoogd starten, via UAC, voor alleen die run;
- een diagnoseresultaat in gewone taal teruggeven;
- een dossier per ticket opslaan en runs eraan koppelen.

Alles wat nieuw en zichtbaar is, staat achter feature flags. In fase 1 staan die óók in bèta uit:
er is nog niets bruikbaars om te tonen. Alle tests van fase 0 blijven groen en de opstarttijd
stijgt niet.

## Uitgangspunten — *software-architect*

- **Alleen toevoegen.** Geen bestaand veld, geen route en geen commando krijgt een andere
  betekenis. Ontbreken de nieuwe velden, dan geldt het gedrag van nu.
- **Werkruimtecode komt niet in `JorShell.Core`.** Elke Pode-runspace importeert Core opnieuw
  (~1,3 s per thread, gemeten in fase 0). Core krijgt alleen het kleine, algemene deel:
  manifest-v2-velden, tool-runs, het resultaatmodel en de auditketen. Dossiers worden een eigen
  module, die pas laadt bij het eerste gebruik.
- **Nieuwe API onder eigen paden:** `/api/tools/…` en `/api/cases/…`.
- **Routes van een uitgezette werkruimte** zijn wel geregistreerd, maar geven `404` met code
  `feature-off`. Dat beantwoordt de open vraag uit ADR 0003. Het startpad blijft gelijk en de
  contracttest dekt het.
- Twee nieuwe flags: `toolbox` en `cases`, allebei uit in stabiel én bèta. Ze gaan in bèta aan
  zodra er in fase 2 en 5 iets te gebruiken is.

## A. Manifest v2 — *software-architect*

Nieuwe velden. Ze zijn allemaal optioneel, met als standaard het huidige gedrag:

| Veld | Waarden | Standaard |
|---|---|---|
| `target` | lijst uit `tenant`, `local`, `network`, `device` | `["tenant"]` |
| `kind` | `action`, `tool`, `check` | `action` |
| `network.destinations` | `"target"` (alleen het doel dat de gebruiker invult) of een lijst hostnamen | tenant-acties: Microsoft, zoals nu |
| `elevation` | `none`, `required` | `none` |
| `output.type` | `table` (nu) of `checks` (nieuw, zie D) | `table` |

**Regels in de loader:**

- Een manifest is **v2** zodra het een van de nieuwe velden heeft, anders **v1**. Het laadresultaat
  en `Get-JorAction` noemen de versie. Alle 37 acties blijven v1 en ongewijzigd geldig.
- **`kind: tool`:**
  - target zonder `tenant`, `services` leeg, product `Toolbox` (nieuw);
  - een categorie uit een vaste lijst: Netwerk, DNS & domein, Mail, Certificaten, VoIP,
    Hulpmiddelen;
  - `network.destinations` is verplicht bij target `network`.
- **`elevation: required`** mag alleen samen met target `local`. Zo'n tool heeft altijd risk
  `change` en gaat via preview.
- **`kind: check`** (voor runbooks, fase 3) wordt nu alleen gevalideerd. Er is nog niets dat hem
  draait.
- **Target `device`** wordt geaccepteerd. Een run ernaar weigert met "Komt in een latere fase"
  (fase 6).
- Geen los JSON Schema-bestand: de validatie in de loader blijft de bron, zoals nu. Wil je
  editorhulp, dan kan het schema er later bij.

**Catalogus:** `/api/actions` en `Get-JorAction` geven, zoals nu, alleen `kind: action` terug.
Tools komen via `Get-JorAction -Kind tool` en `/api/tools`.

**Bestanden:** `Private/JorActionManifest.ps1`, `Public/Get-JorAction.ps1` en de bijbehorende tests.

## B. Runs voor `local` en `network` — *backend-engineer, security*

- **Runner:** een nieuwe bewerking `Invoke-JorToolCore` (Tool, Target, Parameters, Preview,
  ApprovedChange) op de whitelist van de runner. De runner weigert een aanmeldsessie voor deze
  bewerking. Een tool-run krijgt dus nooit tokens.
- **JorContext voor tools:** geen tenant, `Role = 'Local'`, geen services, plus het gevalideerde
  doel. De bestaande tenant-context verandert niet.
- **Doel valideren** (in Core, met strikte regels). Nieuwe parametertypes, zodat de UI en de
  console dezelfde regels gebruiken:
  - `host`: hostnaam volgens RFC 1123, IDN via punycode;
  - `ip`: IPv4 en IPv6;
  - `cidr`;
  - `url`: alleen http en https;
  - `port`: 1–65535.

  Tests gebruiken ook injectiestrings, zoals `a.nl; calc`, `$(calc)` en tekens met een andere
  richting.
- **Opslag:** runrecords in `data/_local/runs/<runId>`. Een tenant-id kan niet met `_` beginnen,
  dus een botsing is uitgesloten.
  - Het record krijgt de velden `kind` en `target`. Dat is additief; het schema blijft 1.
  - Opruimen, het herstel na een onderbroken run en de geheimenzoektest nemen `_local` mee.
  - Audit onder tenant `-`, zoals updates nu.
- **API:** `/api/tools/runs` en `…/:runId` met `events`, `result`, `export` en `cancel`. Deze
  routes hergebruiken de bestaande run-handlers met een andere opslagplek, zonder kopie. Ze staan
  achter flag `toolbox`.
- **Netwerkbestemmingen:** PowerShell kan netwerkverkeer niet in een sandbox zetten. Daarom zijn
  er twee drempels:
  - helpers die het doel controleren tegen het manifest, voor HTTP, TCP en DNS;
  - een statische controle in de loader die in tool-scripts `Invoke-WebRequest`,
    `Invoke-RestMethod`, `Start-Process`, `Invoke-Expression` en `cmd /c` weigert.

  Dit is een vangrail, geen sandbox. Dat staat zo in de ADR.
- **Lui laden:** de tools zelf komen in fase 2 in een module `JorShell.Toolbox`. Die wordt alleen
  in het runproces geïmporteerd, nooit in de Pode-runspaces.

## C. Verhoogde run via UAC — *security, backend-engineer*

**Het probleem:** een proces dat via UAC verhoogd start, kan zijn uitvoer niet via de normale
weg (stdout) teruggeven aan de gewone server. Een gewoon proces mag een verhoogd proces bovendien
niet afsluiten.

**Ontwerp:**

- **Alleen** voor `kind: tool` met target `local` en `elevation: required`. Nooit voor
  tenant-acties en nooit met tokens: er is dus niets te lekken.
- **Starten:** de server start `pwsh -File JorShell.Runner.ps1 -Pipe <naam>` met
  `Start-Process -Verb RunAs`. Windows vraagt dan toestemming voor deze ene run. De app zelf blijft
  gewoon draaien.
- **Kanaal:** een *named pipe* met:
  - een willekeurige naam (128 bit);
  - één verbinding;
  - toegang voor de huidige gebruiker en Administrators. Bij UAC met een ander beheerdersaccount
    draait de run als dat account.
- **De server controleert** of het proces aan de andere kant (`GetNamedPipeClientProcessId`) het
  proces is dat hij zelf startte. Pas dan stuurt hij het verzoek.
- **Protocol:** dezelfde `##JOR:`-regels als nu, alleen over de pipe. Gewone runs blijven stdout
  gebruiken, ongewijzigd.
- **Preview** zonder verhoging (die plant alleen). **Uitvoeren** verhoogd, met dezelfde preview-
  en auditflow als wijzigende acties.
- **Annuleren:**
  - via een bericht over de pipe;
  - de run bewaakt zijn eigen tijdslimiet;
  - breekt de pipe, dan stopt de run zelf.
- **UAC geweigerd:** de run eindigt als *Geannuleerd* met "Geen toestemming gegeven".
- **Testen:** het pipe-kanaal wordt automatisch getest zonder verhoging (dezelfde code, zonder
  `-Verb RunAs`), inclusief annuleren, tijdslimiet en een vreemd proces dat verbinding zoekt. UAC
  zelf test jij met de hand, met een fixture-tool.

## D. Diagnoseresultaat — *software-architect*

- **`New-JorCheckResult`** (geëxporteerd, voor tool-scripts) maakt:
  `{ check, target, status, summary, evidence, durationMs }`.
  - `status` is Pass, Warning, Fail, Error of Info.
  - `summary` is verplicht, in gewone taal.
  - `evidence` gaat door de bestaande geheimenfilter en heeft een maximale grootte.
- **`output.type: checks`:**
  - `result.json` krijgt `checks` naast `columns` en `rows`;
  - de rijen (Check, Status, Samenvatting) worden afgeleid, zodat de tabel, de CSV- en
    Excel-export en de historie zonder frontendwijziging werken;
  - de echte weergave van checks komt in fase 2.
- Assessmentbevindingen blijven zoals ze zijn. De ADR legt vast hoe ze op het model passen; ze
  worden niet gemigreerd.

## E. Dossiers: het datamodel — *software-architect*

- **Codenaam `case`,** zodat het niet botst met de bestaande on/offboarding-`dossier`. De naam in
  de UI is vraag 1.
- **Opslag:** `data/_cases/<id>.json`, met `schema: 1` vanaf het begin (ADR 0002). Velden:

  | Veld | Inhoud |
  |---|---|
  | `id`, `title`, `ticket` | |
  | `tenant`, `user`, `device` | optioneel |
  | `status` | `open` of `closed` |
  | `notes[]` | tekst, tijd, door wie |
  | `links[]` | soort (run, tool-run, assessment, on/offboarding), tenant, id, gekoppeld op |
  | `createdAt`, `createdBy`, `updatedAt` | |

- **Koppelen gebeurt in het dossier.** Runrecords blijven onveranderd; er is geen migratie.
- **Module `JorShell.Cases`**, klein. De API-handler importeert hem bij het eerste gebruik in een
  runspace, zodat het starten niets kost.
  - Console: `New-JorCase`, `Get-JorCase`, `Set-JorCase`, `Add-JorCaseNote`, `Add-JorCaseLink`.
  - Wijzigingen worden geaudit (`jorshell.case.*`).
- **API `/api/cases`** achter flag `cases`. Er komt nog geen UI; die volgt in fase 5.

## F. Opslag en auditketen — *software-architect, security*

- **Opslagadvies (alleen advies):** ADR 0007 als voorstel, met:
  - metingen van lees- en zoektijden;
  - de opties: JSON met index, SQLite (`Microsoft.Data.Sqlite` met een native DLL) en LiteDB;
  - de gevolgen voor rollback, het migratiebeleid, de supply chain en de opstarttijd;
  - een migratieplan.

  Mijn voorlopige advies: geen SQLite in fase 1 en 2. Opnieuw bekijken in fase 5, als zoeken over
  dossiers en de kennisbank echt nodig wordt. Pas na jouw akkoord wordt er iets gebouwd.
- **Auditketen (wel bouwen):**
  - elke nieuwe regel krijgt `prevHash` en `hash`, onder de bestaande mutex `JorShell.Audit`;
  - de keten loopt door over de maandbestanden heen;
  - regels van 0.26 blijven zoals ze zijn; de keten begint bij de eerste nieuwe regel;
  - `Test-JorAuditChain` meldt een gewijzigde, verwijderde of verplaatste regel;
  - de grenzen van de keten zijn vraag 3.

## G. Navigatie — *frontend-engineer, UX*

- De zijbalk krijgt een indeling in werkruimtes. Staan de flags uit, dan is de zijbalk **exact**
  zoals nu. Dat bewijst een Playwright-test met een snapshot van de toegankelijkheidsboom van de
  navigatie (geen screenshot: dat is te wankel tussen machines).
- Met flags aan verschijnen Toolbox en Dossiers, voorlopig met een lege staat ("Komt in een
  volgende versie").
- Nieuwe schermen worden lui geladen (`React.lazy`), zodat de hoofdbundel niet groeit. Ik meet de
  bundel voor en na.
- `Start-JorE2EServer.ps1` krijgt `-Features`, voor de e2e-test met flags aan.

## Bestaand gedrag dat geraakt kan worden, en de afdekking

| Risico | Afdekking |
|---|---|
| Bestaande manifests worden anders gelezen | Commit 1 legt de genormaliseerde vorm van alle 37 manifests vast vóór de wijziging. Die snapshot moet daarna gelijk blijven. |
| `/api/actions` verandert | Tools worden eruit gefilterd. De contracttest bewaakt de rest. |
| Opstarttijd stijgt | Geen nieuwe imports bij het starten; `JorShell.Cases` en `JorShell.Toolbox` laden pas bij gebruik. Meten na B, E en aan het eind. |
| Opruimen of herstel raakt `data/_local` of `data/_cases` verkeerd | Tests voor opruimen, herstel na onderbreking en het tenantoverzicht met die mappen erbij. |
| Auditketen bij gelijktijdig schrijven (server en console) | Bestaande named mutex. Test met parallelle schrijvers, een maandwissel en het gouden 0.26-bestand. |
| Terug naar 0.26 (rollback) | **Nieuwe rollbacktest:** haalt de Core van `v0.26.0` uit git (`git archive`) en leest daarmee data die de nieuwe code schreef: audit met keten, runs, `jorshell.json` met nieuwe sleutels, `_local`, `_cases`. |
| Verhoogde run misbruikt of hangt | Alleen `local`, geen tokens, pipe met ACL en procescontrole, eigen tijdslimiet. Handmatige UAC-test. |
| Naamconflict dossiers | Codenaam `case`; de UI-naam volgt uit vraag 1. |

## Testaanpak — *QA-engineer*

**Pester:**

- manifest-v2-regels, geldig en ongeldig, en de v1-snapshot;
- een tool-run van begin tot eind via het runproces, met een fixture-tool;
- doelvalidatie met injectiestrings;
- het pipe-kanaal: verbinden, vreemd proces, annuleren, tijdslimiet;
- `New-JorCheckResult`: geheimen en maximale grootte;
- het dossieropslag;
- de auditketen: manipulatie, parallel schrijven, maandwissel;
- `feature-off` op de nieuwe routes;
- de rollbacktest met 0.26.

**Contract:** de nieuwe routes worden vastgelegd. De bestaande veranderen niet, of alleen
additief.

**Geheimen:** de zoektest loopt ook over tool-runs, dossiers en de auditketen.

**Playwright:** de 5 bestaande flows, plus de navigatie met flags uit (identiek) en met flags aan.

**Opstarttijd** meten met `Measure-JorStartup.ps1`.

**Met de hand (jij):**

- een verhoogde fixture-run met UAC: toestaan, weigeren en annuleren;
- de rooktest van fase 0 op een echte tenant.

## Commitvolgorde

1. `test:` snapshot van de genormaliseerde manifests, plus de rollbacktest met 0.26.
2. `feat(core):` manifest v2: velden, regels en versie in het laadresultaat.
3. `feat(core):` doelvalidatie en de parametertypes host, ip, cidr, url en port.
4. `feat(core):` diagnoseresultaat (`New-JorCheckResult`, `output.type: checks`).
5. `feat:` tool-runs voor local en network (runner, `data/_local`, `/api/tools` achter flag).
6. `feat:` verhoogde run via UAC met een pipe-kanaal.
7. `feat(audit):` hash-keten en `Test-JorAuditChain`.
8. `feat:` datamodel dossiers (`JorShell.Cases`, `/api/cases` achter flag).
9. `feat(frontend):` werkruimtes in de navigatie achter flags, lui geladen.
10. `docs:` ADR 0004 (manifest v2), 0005 (elevation), 0006 (auditketen), 0007 (opslagadvies,
    voorstel), CHANGELOG, README en status.

## Buiten fase 1

- De tools zelf (fase 2).
- De runbook-engine (fase 3).
- De UI voor dossiers (fase 5).
- Runs op `device` (fase 6).
- Een overstap naar SQLite: alleen advies.
- Een versie uitbrengen.

## Klaar als

- Alle tests van fase 0 en de nieuwe tests zijn groen. De contracten veranderen alleen additief.
- De snapshot van de 37 manifests is ongewijzigd.
- Met flags uit is de UI identiek (navigatiesnapshot).
- De opstarttijd is niet gestegen.
- Met flag aan werkt een tool-run op `local` en `network` vanuit de console en de API.
- De verhoogde run is door jou met de hand getest.
- `Test-JorAuditChain` is groen op echte data.
- Dossiers werken via de console en de API.
- Het opslagadvies ligt bij jou.

## Vragen aan Jordy (max 5)

1. **Naam in de UI voor de ticketdossiers.** De zijbalk zegt al "On- en offboarding"; alleen de
   tegel "Open dossiers" op Start gebruikt het woord.

   *Advies:* de nieuwe werkruimte heet **Dossiers**, zoals in de master prompt. De tegel wordt
   "Open on- en offboarding", maar pas zodra flag `cases` aan staat. Tot die tijd verandert er
   niets.
2. **Akkoord met het ontwerp voor verhoogde runs** (C)? Dat is: alleen lokale tools, nooit
   tokens, één UAC-vraag per uitvoering, preview zonder verhoging en annuleren via het kanaal.
3. **Auditketen:** een gewone SHA-256-keten of een HMAC met een DPAPI-sleutel?

   | | SHA-256-keten | HMAC met DPAPI-sleutel |
   |---|---|---|
   | Wat het ziet | Een gewijzigde, verwijderde of verplaatste regel | Ook een volledig herschreven log, door een ander account |
   | Wat het mist | Iemand die het hele bestand herschrijft | — |
   | Nadeel | — | Controleren kan alleen op deze computer met jouw account. Na een herinstallatie is de keten "niet te controleren", niet "gemanipuleerd". |

   *Advies:* SHA-256, met de grens eerlijk beschreven.
4. **Volgorde met de UI-redesign** (branch `ui-redesign`). Die raakt dezelfde `Sidebar.tsx` en
   `App.tsx` als onderdeel G.

   *Advies:* fase 1 eerst. G is klein en vooral structuur; de redesign bouwt daarop voort. Of
   andersom: dan zet ik G bovenop de redesign.
5. **Mag `main` naar origin?** Fase 0 staat lokaal op `main`. Pushen maakt geen release, want
   0.26.0 bestaat al. Wel draait de nieuwe workflow, met de e2e-tests, voor het eerst op GitHub.
