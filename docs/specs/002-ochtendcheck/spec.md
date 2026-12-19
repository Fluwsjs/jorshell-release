# Spec: Ochtendcheck over alle tenants

Status: gereviewd (zie `review-spec.md`; GPT-bevindingen in `review-spec.gpt.md`)

## Deel 1 — voor mensen

### Uitkomst
Met één knop zie je 's ochtends over al je tenants wat vandaag aandacht vraagt: mail die naar buiten wordt doorgestuurd, risicovolle gebruikers, wat binnenkort verloopt, apparaten die niet compliant zijn en licenties die opraken. Je ziet ook wat **nieuw** is sinds de check van een vorige dag. Het vervangt het dagelijks langslopen van elke tenant.

### Wat je kunt verwachten
1. In **Alle tenants** staat bovenaan het blok **Ochtendcheck** met de knop **Ochtendcheck uitvoeren**. Heb je maar één tenant, dan staat hetzelfde blok op **Start**, direct onder de rij met kerncijfers.
2. Na de klik draait de check per tenant, hoogstens 3 tenants tegelijk. Per tenant zie je de status als tekst en icoon: **Wachtend**, **Bezig**, **Gereed**, **Mislukt**, **Gestopt** of **Niet gecontroleerd**. **Stoppen** annuleert de lopende runs; tenants die nog wachtten worden Gestopt.
3. Een tenant met app-registratie doet altijd mee. Een tenant met eigen account doet alleen mee als je bent aangemeld; anders staat hij op **Niet gecontroleerd** met een knop **Aanmelden** (meldt aan bij Graph én Exchange Online). Elke tenant heeft een knop **Opnieuw** om alleen die tenant te controleren, bijvoorbeeld na het aanmelden.
4. Per tenant zie je vijf signalen met een aantal, een icoon en een kleur (in orde, aandacht, niet in orde, niet gecontroleerd, fout):
   - **Doorsturen naar buiten**: mailboxen die mail naar een extern adres doorsturen.
   - **Risicovolle gebruikers**: gebruikers die Identity Protection als risico ziet of als gecompromitteerd heeft bevestigd.
   - **Verloopt binnenkort**: secrets en certificaten van app-registraties, en abonnementen, binnen 30 dagen.
   - **Niet compliant**: Intune-apparaten die niet compliant zijn.
   - **Licenties**: licenties die op zijn, bijna op zijn of te veel zijn toegewezen (gratis licenties tellen niet mee).
5. Een item dat er bij de laatste geslaagde check van een **eerdere dag** niet was, krijgt het label **Nieuw**. Draai je de check op één dag vaker, dan blijven de labels dus staan. De eerste keer is niets nieuw.
6. Klik je op een signaal, dan klapt de lijst met items open (hoogstens 50, met "en N meer"). Een item brengt je, in de juiste tenant, naar het passende scherm (zie de tabel in het ontwerp).
7. Kan een controle niet (geen Exchange-verbinding, geen licentie, geen recht, geen Intune), dan staat alleen die controle op **Niet gecontroleerd** met de reden. De rest van die tenant gaat gewoon door.
8. **Kopieer als rapport** zet de uitslag als platte tekst op het klembord, om in Teams of een ticket te plakken. Lukt kopiëren niet, dan zie je dat.
9. De uitslag blijft staan: open je Alle tenants later opnieuw, dan zie je per tenant de laatste check en wanneer die draaide. Loopt er nog een check, dan zie je Bezig.

### In scope
- Gedeelde, publieke kernfuncties voor "verloopt binnenkort", "extern adres" en "leesbare licentienaam", zodat Start, het assessment en de nieuwe actie dezelfde regels gebruiken.
- Een nieuwe alleen-lezen-actie `monitor.morningcheck` met de vijf controles.
- Het blok Ochtendcheck in Alle tenants (bij één tenant op Start): uitvoeren, Opnieuw per tenant, voortgang, stoppen, uitslag, Nieuw-labels, doorklikken met tenantwissel, Kopieer als rapport, Aanmelden.
- Tests (Pester, Vitest, e2e), contractupdate van de actielijst, versie en CHANGELOG-kopje.

### Buiten scope
- Automatisch draaien: bij het opstarten van JorShell of als geplande taak (een volgende versie).
- Inboxregels per mailbox (te traag bij veel mailboxen; dit blijft in Gebruiker 360° en de workflow voor een gehackt account).
- Doorsturen via `ForwardingAddress` naar een extern mailcontact (het assessment kijkt daar ook niet naar).
- Een signaal op "gezien" zetten of verbergen.
- In één keer aanmelden bij alle tenants.
- Meldingen buiten JorShell (mail, Teams).
- Nieuwe API-routes of een wijziging aan het API-contract van de routes; nieuwe app-rechten.
- Een nieuw menu-item in de navigatie.

### Open vragen
Geen.

## Deel 2 — voor de agent

### Bouwvolgorde
Eén levering, in twee stappen. **Stap 1** (kern, actie, Pester, actiecontract) moet groen zijn — gerichte Pester-tests en `Invoke-JorQualityCheck.ps1` — voordat **stap 2** (frontend, Vitest, e2e) begint. Zo is een fout in de gedeelde functies te isoleren voordat er UI op staat.

### Context
- Relevante bestanden (pad + waarom):
  - `src/JorShell.Core/Private/JorActionRun.ps1:551-564`: een actie draait in een eigen module-sandbox en ziet alleen de commando's uit `FunctionsToExport` (`src/JorShell.Core/JorShell.Core.psd1`). Alles wat de actie hergebruikt moet dus publiek zijn.
  - `src/JorShell.Core/Public/Get-JorExpiringItem.ps1`: regels voor "verloopt binnenkort" (venster in dagen, al verlopen niet tonen, deel dat faalt naar `problems`, 401 stopt alles, abonnementen met `$what · $count licenties` als detail). Leest via het private `Invoke-JorDirectoryRequest` ({Status, Body}). Wordt gebruikt door `GET /api/tenants/:id/expiring` (Start, "Binnenkort verlopen").
  - `assessment/collectors/exchange.ps1`: `Test-ExternalAddress` en `Get-ExoMailboxData`. Het script voert bij dot-sourcen al een check uit en verwacht de assessmentcache; niet vanuit een actie te laden.
  - `src/JorShell.Core/Private/JorUserOverview.ps1:51`: `Get-JorSkuDisplayName` (privé).
  - `src/JorShell.Core/Private/JorAssessment.ps1` (`Resolve-JorCheckError`, rond regel 132-152): regexpatronen die "geen licentie" (`NotApplicable`) van "geen recht" (403-patronen) onderscheiden.
  - `src/JorShell.Core/Public/Invoke-JorGraph.ps1`: hoe acties Graph lezen; gooit bij een fout een tekst als "Graph-fout 403 op …"; het bestaande gedrag bij throttling blijft zoals het is.
  - `actions/entra.licenses.summary/action.ps1:61-86`: de lijst `$free` met gratis/virale SKU's en de eigen naamtabel.
  - `actions/assessment.tenant.run/action.json`: voorbeeld van `services: ["Graph"]` + `optionalServices: ["Exchange"]`.
  - `actions/tool.dns.lookup/action.json`: voorbeeld van `output: { "type": "checks" }`.
  - `src/JorShell.Core/Public/New-JorCheckResult.ps1`: resultaatobject per controle; evidence > 32 KB wordt vervangen door een notitie.
  - `src/JorShell.Core/Public/Connect-JorTenant.ps1:109-115`: een mislukte optionele Exchange-verbinding geeft een waarschuwing en dan géén `$JorContext.Services['Exchange']`.
  - `src/JorShell.Core/Private/JorActionManifest.ps1`: manifestregels (`description` verplicht, `optionalServices` alleen bij risk read, `output.type` table of checks).
  - `config/app-permissions.json`: de Reader-app heeft al `IdentityRiskyUser.Read.All`, `DeviceManagementManagedDevices.Read.All`, `Application.Read.All`, `Organization.Read.All` en `Exchange.ManageAsApp`.
  - `frontend/src/api.ts:220-227`: `api.startRun(tenantId, action, parameters)`, `api.runs`, `api.run(tenantId, runId)` (record + events), `api.runResult`, `api.cancelRun`, `api.runningRuns`.
  - `frontend/src/App.tsx`: `selectTenant` (wist `prefill`), `openActionWith`, `openAnyRun` (rond regel 350: eerst tenant kiezen, dan openen), `assessmentAction` (zoekt op `assessment === true`).
  - `frontend/src/components/Portfolio.tsx`: Alle tenants; laadt per tenant al `api.runs` voor "laatste activiteit".
  - `frontend/src/components/Home.tsx`: Start; `TenantMark` staat hier nu.
  - `frontend/src/lib/useSignIn.ts`: `signIn(tenantId, services?)`; `frontend/src/lib/connection.ts`: `connectionState`.
  - `frontend/src/components/ui.tsx`, `frontend/src/components/EmptyState.tsx`: UI 3.0-bouwstenen (`Card`, `IconTile`, `RunStatusBadge`, `buttonClass`, `toneClass`/`badgeClass`, `CopyButton`, `EmptyState`).
  - `tests/support/JorTestServer.ps1` (`Initialize-JorTestEnvironment`, rond regel 151-206): testomgeving met eigen actiemap en fixture-acties; beide testtenants zijn eigen-account.
  - `frontend/e2e/core.spec.ts:162-180`: voorbeeld van een nep-sessie via `page.route('**/api/tenants', …)`.
  - `frontend/e2e/navigation.spec.ts-snapshots/navigatie.aria.yml`: de navigatie mag niet veranderen.
  - `tests/contracts/actions.json` en `tests/JorShell.Contract.Tests.ps1:389` ("De 37 actions"): het actiecontract; bijwerken met `JORSHELL_UPDATE_CONTRACTS=1`.
- Bestaande patronen om te volgen:
  - Een actie per tenant via de bestaande run-API: geeft run-historie, auditregel, live-log, time-out en annuleren.
  - Een controle die niet kan is geen fout van de hele run (zoals `problems` in Get-JorExpiringItem en optionele Exchange in het assessment).
  - Pester-mocks van Graph in actietests: `Mock Invoke-JorGraph { throw 'Graph-fout 403 op …' }` (zie `tests/JorShell.ActionScripts.Tests.ps1`).
- Research of documentatie:
  - riskyUsers (vraagt Entra ID P2): https://learn.microsoft.com/graph/api/riskyuser-list
  - managedDevices: https://learn.microsoft.com/graph/api/intune-devices-manageddevice-list
  - subscribedSkus: https://learn.microsoft.com/graph/api/subscribedsku-list
  - Niet getest tegen een echte tenant: dat een tenant zonder Intune op `managedDevices` 400 "Request not applicable to target tenant" geeft (kennis van de reviewer); de regels hieronder vangen zowel 400 als 403 af.

### Ontwerp

#### Stap 1 — kern en actie

**Gedeelde publieke functies in `JorShell.Core`** (toevoegen aan `FunctionsToExport`; elk met comment-based help en `[CmdletBinding()]`):
- `Get-JorExpiringData -Reader <scriptblock> [-Days 30]`: de kern van "verloopt binnenkort". `-Reader` krijgt een Graph-pad (relatief, bv. `applications?$select=…`) en geeft het antwoord-body terug, of gooit. De functie bevat alle filterregels en de paginering die nu in `Get-JorExpiringItem` staan, en geeft hetzelfde `[ordered]@{ days; readAt; items; problems }` terug als nu. De `key` per item maakt de actie zelf (zie Evidence). `Get-JorExpiringItem` wordt een dunne schil die een reader op basis van `Invoke-JorDirectoryRequest` meegeeft (401 → huidige foutmelding; andere status → `problems`). De uitvoer van `Get-JorExpiringItem` en van `GET /api/tenants/:id/expiring` blijft byte-voor-byte gelijk; alleen verplaatsen, niet aanpassen.
- `Test-JorExternalAddress -Address <string> -AcceptedDomain <string[]>`: puur; de regel van `Test-ExternalAddress` uit de collector (inclusief het weghalen van een `smtp:`-voorvoegsel). De collector roept voortaan deze functie aan; zijn gedrag blijft gelijk.
- `Get-JorSkuDisplayName`: van privé naar publiek (bestand naar `Public/`, export toevoegen); gedrag gelijk. `entra.licenses.summary` blijft zoals het is.
- `Get-JorFreeSku`: geeft de lijst gratis/virale SKU-partnummers (de huidige `$free` uit `entra.licenses.summary`); `entra.licenses.summary` gebruikt voortaan deze functie in plaats van zijn eigen lijst (zelfde inhoud).

**Actie `actions/monitor.morningcheck/`**
- `action.json`: `id` `monitor.morningcheck`, `name` "Ochtendcheck", `description` "Vijf signalen die vandaag aandacht vragen: doorsturen naar buiten, risicovolle gebruikers, wat binnenkort verloopt, niet-compliant apparaten en licenties. Leest alleen.", `product` `Assessment` (geen nieuw menu-item), `category` "Ochtendcheck", `risk` `read`, `supportsWhatIf` false, `services` `["Graph"]`, `optionalServices` `["Exchange"]`, `graphScopes` `["Application.Read.All", "Organization.Read.All", "IdentityRiskyUser.Read.All", "DeviceManagementManagedDevices.Read.All"]`, `parameters` `[]`, `timeoutMinutes` 5, `output` `{ "type": "checks" }`, `assessment` false.
- `action.ps1` geeft precies vijf `New-JorCheckResult`-objecten terug, in de volgorde van de tabel, met `Target` = `$JorContext.Tenant.primaryDomain` (verplicht in elk tenantprofiel). Uitzondering: herkent een controle een 401 (tekst bevat `Graph-fout 401`), dan gooit de actie meteen "Microsoft Graph weigerde de aanmelding voor <displayName> (401). Meld je opnieuw aan." en mislukt de run.

| Check | Bron | Status |
|---|---|---|
| `morning.forwarding` | Exchange: `Get-EXOMailbox -ResultSize Unlimited -Filter "ForwardingSmtpAddress -ne `$null" -Properties ForwardingSmtpAddress, DeliverToMailboxAndForward` en `Get-AcceptedDomain`; extern volgens `Test-JorExternalAddress` | Fail bij ≥ 1, anders Pass |
| `morning.riskyusers` | Graph `identityProtection/riskyUsers?$filter=riskState eq 'atRisk' or riskState eq 'confirmedCompromised'` | Fail bij ≥ 1 met `riskState` confirmedCompromised of `riskLevel` high; Warning bij ≥ 1 anders; Pass bij 0 |
| `morning.expiring` | `Get-JorExpiringData` met een reader op `Invoke-JorGraph`, 30 dagen | Fail bij ≥ 1 item met `daysLeft` ≤ 7; Warning bij ≥ 1 item; Pass bij 0. Staan er `problems` in en geen items, dan `Error` met de problemen in `Summary`; staan er items én problemen, dan de status van de items en de problemen in `Evidence.problems` |
| `morning.noncompliant` | Graph `deviceManagement/managedDevices?$filter=complianceState eq 'noncompliant'&$select=id,deviceName,userPrincipalName,operatingSystem,lastSyncDateTime` | Warning bij ≥ 1, Pass bij 0 |
| `morning.licenses` | Graph `subscribedSkus`; alleen `capabilityStatus` Enabled; SKU's uit `Get-JorFreeSku` overgeslagen; `available = prepaidUnits.enabled - consumedUnits` | Fail bij een SKU met `available < 0` (overtoegewezen); Warning bij een SKU met `available = 0` en `consumed ≥ 1`, of met `enabled > 0` en `consumed / enabled > 0,95`; anders Pass. SKU's met `enabled = 0` en `consumed = 0` doen niet mee |

- **Fouten per controle** (op de tekst van de exceptie, met dezelfde patronen als `Resolve-JorCheckError`; maak die patronen herbruikbaar in plaats van ze te kopiëren):
  - licentiepatroon (`NotApplicable`) of 400 met "not applicable to target tenant" → Status `Info`, `notChecked = $true`, `reason` per controle: riskyusers "Vraagt Entra ID P2.", noncompliant "Deze tenant heeft geen Intune.", anders "Vraagt een licentie die deze tenant niet heeft.";
  - 403-patroon → `Info`, `notChecked = $true`, `reason` "Geen leesrecht: het account of de Reader-app mist een recht of rol.";
  - geen `$JorContext.Services['Exchange']` of niet verbonden → forwarding `Info`, `notChecked = $true`, `reason` "Geen verbinding met Exchange Online.";
  - 401 → zie hierboven (hele run);
  - elke andere fout → Status `Error`, `Summary` "De controle kon niet worden uitgevoerd: <melding>", `evidence.total = 0`, `items = @()`.
- **Paginering**: elke Graph-lijst volgt `@odata.nextLink` tot het einde, met een grens van 20 pagina's per controle (zoals nu bij app-registraties). Wordt de grens geraakt, dan `Evidence.truncated = $true` en `Summary` eindigt met "(niet alles gelezen)". Commentaar in de code: `# shortcut: at most 20 pages per check, raise the limit when a tenant has more.`
- **Evidence** van elke controle (hashtable): `total` (aantal gevonden, na filteren), `items` (hoogstens 50, stabiel gesorteerd zoals hieronder), `truncated` (bool), `notChecked` (bool), `reason` (string of `$null`), `problems` (string[], alleen expiring). Items, elk met een stabiele `key`:

| Controle | Velden | key | Sortering |
|---|---|---|---|
| forwarding | `upn`, `displayName`, `target` (zonder `smtp:`), `keepsCopy` | `<upn>\|<target>` | upn |
| riskyusers | `id`, `upn`, `displayName`, `riskLevel`, `riskState`, `riskLastUpdatedDateTime` | `<id>` | confirmedCompromised eerst, dan riskLevel high→low, dan upn |
| expiring | `kind` (secret, certificate, subscription), `name`, `detail`, `expiresAt`, `daysLeft` | secret/certificate: `<kind>\|<name>\|<detail>\|<expiresAt>`; subscription: `subscription\|<name>\|<expiresAt>` | daysLeft, dan name |
| noncompliant | `id`, `deviceName`, `upn`, `operatingSystem`, `lastSyncDateTime` | `<id>` | deviceName |
| licenses | `skuId`, `skuPartNumber`, `name` (`Get-JorSkuDisplayName`), `enabled`, `consumed`, `available` | `<skuId>` | available oplopend |

  Bij licenses staan alleen de SKU's in `items` die Warning of Fail geven; `total` is dat aantal.
- **Summary** in gewone taal: "2 mailboxen sturen door naar buiten.", "1 gebruiker met risico.", "3 items verlopen binnen 30 dagen.", "4 apparaten niet compliant.", "2 licenties op of bijna op.", en bij 0 "Niets gevonden.".
- Geen secrets in evidence: alleen namen, datums en id's.

**Testomgeving**: in `Initialize-JorTestEnvironment` (`tests/support/JorTestServer.ps1`) een fixture-actie `monitor.morningcheck` in de testactiemap, met `services = @()`, `output.type = 'checks'` en vijf vaste `New-JorCheckResult`-objecten (één Fail, één Warning, één Pass, één `notChecked`, één met 51 items), zodat e2e zonder echte tenant draait.

**Contract**: `tests/contracts/actions.json` bijwerken met `JORSHELL_UPDATE_CONTRACTS=1`; de tekst "De 37 actions" in `tests/JorShell.Contract.Tests.ps1` wordt 38. Geen andere contractwijzigingen.

#### Stap 2 — frontend

**`frontend/src/lib/morningcheck.ts`** (nieuw, puur, met Vitest):
```ts
export const MORNING_ACTION = 'monitor.morningcheck';
export interface MorningItem { key: string; [field: string]: unknown }
export interface MorningEvidence { total: number; items: MorningItem[]; truncated?: boolean; notChecked?: boolean; reason?: string | null; problems?: string[] }
export type SignalTone = 'good' | 'warn' | 'bad' | 'neutral' | 'info';
```
- `evidenceOf(check: CheckResult): MorningEvidence`: veilige uitlezing van `check.evidence` (ontbrekende velden → `total 0`, `items []`).
- `pickRuns(runs: RunRecord[], now: Date): { latest: RunRecord | null; baseline: RunRecord | null; running: RunRecord | null }`: alleen runs met `action === MORNING_ACTION`. `latest` = nieuwste met `status === 'success'`; `baseline` = nieuwste geslaagde run die op een **eerdere lokale kalenderdag** dan `latest` startte; `running` = een run met `status === 'running'`.
- `newKeys(current: CheckResult, baseline: CheckResult | null): Set<string>`: keys uit `current` die niet in `baseline` staan. Lege set als `baseline` ontbreekt, of als de baseline-controle `notChecked` is of status `Error` heeft.
- `signalTone(check: CheckResult): SignalTone`: Pass → good, Warning → warn, Fail → bad, Info met `notChecked` → neutral, Error → info. Het label is altijd tekst: "In orde", "Aandacht", "Niet in orde", "Niet gecontroleerd", "Fout".
- `runQueue<T>(items: T[], limit: number, start: (item: T, signal: AbortSignal) => Promise<void>, signal: AbortSignal): Promise<void>`: hoogstens `limit` tegelijk; een volgende start pas als een vorige belofte klaar is (ook bij een fout: die vangt `start` zelf af); na abort start er niets nieuws.
- `reportText(input: ReportTenant[], at: Date): string` met `ReportTenant = { name: string; state: 'done' | 'not-checked' | 'failed' | 'stopped'; reason?: string; checkedAt?: string; checks: { label: string; check: CheckResult; newCount: number }[] }`. Exact formaat (datum `nl-NL`, `dd-mm-jjjj uu:mm`):
```
Ochtendcheck 19-12-2026 08:15

Contoso (test) (gecontroleerd 19-12-2026 08:14)
- Doorsturen naar buiten: 2 (1 nieuw) - niet in orde
- Risicovolle gebruikers: niet gecontroleerd (Vraagt Entra ID P2.)
- Verloopt binnenkort: 0 - in orde
- Niet compliant: 4 - aandacht
- Licenties: 1 - aandacht

Fabrikam (test): niet gecontroleerd (niet aangemeld)
```
  Zonder nieuwe items vervalt " (N nieuw)"; bij `Error`: "- <label>: fout (<summary>)"; bij `truncated`: het aantal krijgt een "+" ("50+"). Mislukt: "<naam>: mislukt (<melding>)"; gestopt: "<naam>: gestopt".

**`frontend/src/components/MorningCheck.tsx`** (nieuw). Props: `tenants: Tenant[]`, `runsByTenant: Record<string, Load<RunRecord[]>>` (gedeeld met Portfolio, zie hieronder), `signIn: SignInControl`, `onOpenUser(tenantId: string, upn: string)`, `onOpenAction(tenantId: string, actionId: string, values: Record<string, ParameterValue>)`.
- **Bij openen**: per tenant `pickRuns` op de gedeelde runs; voor `latest` en `baseline` (als ze bestaan) `api.runResult`. Een tenant met `running` toont Bezig en volgt die run (zie Voortgang).
- **Uitvoeren**: alle tenants met `connectionState` `app`, `connected` of `partial` en zonder lopende ochtendcheck gaan in `runQueue` (limiet 3) met status Wachtend. `start` = `api.startRun(tenant.id, MORNING_ACTION, {})`, daarna elke 2 s `api.run(tenant.id, runId)` tot `run.status !== 'running'` of tot abort; daarna `api.runResult`. Een fout bij starten of pollen zet die tenant op Mislukt met de melding; de wachtrij gaat door. Tenants met `signing-in` of `signed-out` krijgen Niet gecontroleerd + **Aanmelden**.
- **Opnieuw** (per tenant): hetzelfde voor één tenant, buiten de wachtrij om, mits er voor die tenant niets loopt.
- **Aanmelden**: `signIn(tenant.id, ['graph', 'exchange'])`. Bij `partial` staat naast een niet-gecontroleerd doorsturen-signaal de hint "Meld opnieuw aan met Exchange Online" met dezelfde knop.
- **Stoppen**: abort de wachtrij (wachtende tenants → Gestopt) en `api.cancelRun` voor lopende runs; een fout bij annuleren toont de melding bij die tenant. Een run die eindigt als `cancelled` of `interrupted` toont Gestopt.
- **Unmount** (gebruiker klikt door tijdens de check): de wachtrij breekt af (er start niets nieuws); al gestarte runs lopen op de server door en verschijnen bij terugkomen als Bezig of met hun uitslag.
- **Weergave** per tenant: `TenantMark`, naam, status (tekst + icoon), tijd van de laatste check, knop Opnieuw, en vijf signaaltegels. Een tegel is een `<button>` met `aria-expanded`/`aria-controls` en een `aria-label` als "Doorsturen naar buiten: 2, waarvan 1 nieuw, niet in orde"; zichtbaar: icoon, aantal (`total`, met "+" bij `truncated`), label van de toon, en een badge "N nieuw". De opengeklapte lijst toont de items (hoogstens 50) en daaronder "en N meer" als `total > items.length`. Bij `notChecked` de reden, bij `Error` de summary.
- **Doorklikken** (eerst de tenant kiezen, dan openen):

| Controle | Bestemming |
|---|---|
| forwarding | `onOpenUser(tenantId, upn)` (Gebruiker 360°) |
| riskyusers | `onOpenUser(tenantId, upn)` |
| expiring | geen link |
| noncompliant | `onOpenAction(tenantId, 'intune.devices.list', { Compliance: <waarde uit het manifest voor niet-compliant> })` |
| licenses | `onOpenAction(tenantId, 'entra.licenses.summary', {})` |

- **Voortgang en meldingen**: één `aria-live="polite"`-regio met de samenvatting ("3 van 5 tenants gecontroleerd", "Ochtendcheck klaar"). **Kopieer als rapport** → `navigator.clipboard.writeText(reportText(...))`; bij succes dezelfde bevestiging als `CopyButton`, bij een fout een `Banner` "Kopiëren lukte niet: <melding>".
- **Lege staat** (geen enkele check ooit gedraaid en niets bezig): `EmptyState` met uitleg en de knop Ochtendcheck uitvoeren.

**Plaatsing en gedeelde gegevens**
- `TenantMark` verhuist van `Home.tsx` naar `ui.tsx` (voorkomt een cyclische import); `Home.tsx` en `Portfolio.tsx` importeren hem daar.
- `Portfolio.tsx`: het blok bovenaan, boven de tenantkaarten. Portfolio laadt `api.runs` al per tenant; die gegevens gaan als `runsByTenant` naar `MorningCheck` (één verzoek per tenant). "Laatste activiteit" in de tenantkaarten slaat runs van `monitor.morningcheck` over.
- `Home.tsx`: alleen als `tenants.length === 1`, het blok direct na de KPI-rij; `Home` krijgt daarvoor `tenants` en de callbacks als props.
- `App.tsx`: `openUserIn(tenantId, upn)` = `selectTenant(tenantId)` (alleen als anders) en dan `setView({ kind: 'user', user: upn })`; `openActionIn(tenantId, actionId, values)` = `selectTenant(tenantId)` en daarna `openActionWith(actionId, values)`, in die volgorde zodat de prefill niet gewist wordt (volg `openAnyRun`).
- `GET /runs` geeft de laatste 200 runs; is de baseline daar niet meer bij, dan is er geen "Nieuw". Commentaar: `// shortcut: baseline is looked for in the last 200 runs only, read older runs when tenants run that much in a day.`
- Geen nieuwe route, geen nieuw `View`-type, geen menu-item. RunsIndicator blijft het einde van elke run melden (dat zijn echte runs).

### Codevoorbeelden

```powershell
# actions/monitor.morningcheck/action.ps1 (schets van één controle)
param([Parameter(Mandatory)][PSTypeName('JorShell.Context')]$JorContext)
$domain = $JorContext.Tenant.primaryDomain
$exchange = $JorContext.Services['Exchange']
if (-not $exchange -or -not $exchange.Connected) {
    New-JorCheckResult -Check 'morning.forwarding' -Target $domain -Status Info `
        -Summary 'Niet gecontroleerd: geen verbinding met Exchange Online.' `
        -Evidence @{ total = 0; items = @(); truncated = $false; notChecked = $true; reason = 'Geen verbinding met Exchange Online.' }
}
```

```powershell
# Get-JorExpiringItem als schil
$reader = {
    param([string]$Path)
    $response = Invoke-JorDirectoryRequest -Token $token -Path $Path
    if ($response.Status -eq 401) { throw "Microsoft Graph weigerde de aanmelding voor $($tenantProfile.displayName) (401). Meld je opnieuw aan." }
    if ($response.Status -ne 200) { throw (… zelfde probleemtekst als nu …) }
    $response.Body
}
Get-JorExpiringData -Reader $reader -Days $Days
```

```ts
// lib/morningcheck.ts
export function newKeys(current: CheckResult, baseline: CheckResult | null): Set<string> {
  if (!baseline || baseline.status === 'Error' || evidenceOf(baseline).notChecked) return new Set();
  const before = new Set(evidenceOf(baseline).items.map((item) => item.key));
  return new Set(evidenceOf(current).items.map((item) => item.key).filter((key) => !before.has(key)));
}
```

### Acceptatiecriteria
Stap 1
- [x] `Get-JorExpiringItem` en `GET /api/tenants/:id/expiring` geven na de refactor dezelfde uitvoer als voorheen; de bestaande tests en het API-contract zijn ongewijzigd groen.
- [x] Het assessment (exchange-collector) en `entra.licenses.summary` geven dezelfde uitkomst als voorheen; bestaande tests groen.
- [x] `Test-JorExternalAddress`, `Get-JorSkuDisplayName`, `Get-JorFreeSku` en `Get-JorExpiringData` zijn geëxporteerd en hebben elk een Pester-test.
- [x] Het manifest van `monitor.morningcheck` laadt; de actie staat in Alle acties onder Assessment; `actions.json` en de teller (38) zijn bijgewerkt.
- [x] De actie geeft precies vijf CheckResults in de volgorde van de tabel, ook als controles niet kunnen of falen — behalve bij een 401, dan mislukt de run met de melding opnieuw aan te melden.
- [x] Zonder `Services['Exchange']`: forwarding is `Info`, `notChecked`, reden "Geen verbinding met Exchange Online."; de andere vier lopen.
- [x] Licentiepatroon op riskyUsers → `Info` + "Vraagt Entra ID P2."; 400 "not applicable to target tenant" op managedDevices → `Info` + "Deze tenant heeft geen Intune."; 403-patroon → `Info` + "Geen leesrecht…"; een andere fout → `Error` voor alleen die controle.
- [x] Statusregels getest per drempel: forwarding 0/1; risky 0, 1 medium (Warning), 1 high (Fail), 1 confirmedCompromised (Fail); expiring 0, 8–30 dagen (Warning), ≤ 7 dagen (Fail); noncompliant 0/1; licenses: 0 vrij (Warning), 96% (Warning), −1 vrij (Fail), 95% precies (Pass), gratis SKU vol (genegeerd), enabled 0 en consumed 0 (genegeerd).
- [x] 120 items geven `items.Count = 50` en `total = 120`; een 21e pagina geeft `truncated = $true`.
- [x] Abonnement met ander aantal licenties heeft dezelfde `key`.

Stap 2
- [x] `pickRuns`: baseline is de nieuwste geslaagde run van een eerdere dag; twee runs op dezelfde dag geven geen baseline van die dag; `running` wordt herkend.
- [x] `newKeys`: geen baseline → leeg; nieuw item → precies die key; baseline `notChecked` of `Error` → leeg.
- [x] `runQueue`: nooit meer dan 3 tegelijk; het vierde item start pas als er één klaar is; na abort start niets nieuws; een falende `start` houdt de wachtrij niet tegen.
- [x] `reportText`: geeft voor het voorbeeld hierboven exact die tekst (vaste datum in de test).
- [x] `signalTone` geeft voor elke status de juiste toon en tekst.
- [x] e2e: Alle tenants toont het blok; met één nep-aangemelde tenant start Uitvoeren één run en toont na afloop vijf signalen met de juiste labels; de andere tenant toont Niet gecontroleerd met Aanmelden; een signaal openklappen toont items en "en 1 meer"; Kopieer als rapport zet tekst met beide tenantnamen op het klembord; de navigatie-snapshot blijft groen; een signaaltegel heeft `aria-expanded`.
- [x] Doorklikken vanaf een niet-actieve tenant opent Gebruiker 360° van die tenant (e2e of componenttest).
- [x] Met één tenant staat het blok op Start (e2e met `page.route` op `/api/tenants`); met twee niet.
- [ ] Stoppen tijdens een run toont Gestopt (e2e of componenttest met een trage nep-run).
- [x] Lint, typecheck, Vitest, e2e en `Invoke-JorQualityCheck.ps1` slagen.
- [ ] Handmatig (Jordy): op een echte tenant met app-registratie en een met eigen account.

### Testplan
- **Pester** `tests/JorShell.MorningCheck.Tests.ps1` (nieuw): de actie met `Mock Invoke-JorGraph` (per pad een antwoord of een `throw 'Graph-fout …'`) en gemockte `Get-EXOMailbox`/`Get-AcceptedDomain`; alle drempels, foutpatronen, 401, 120 items, 21 pagina's, geen Exchange. Plus tests voor de vier gedeelde functies. Bestaande tests van Get-JorExpiringItem, het assessment, `entra.licenses.summary` en het contract moeten ongewijzigd slagen.
- **Contract**: `actions.json` bijwerken met `JORSHELL_UPDATE_CONTRACTS=1`; teller 37 → 38.
- **Vitest** `frontend/src/lib/morningcheck.test.ts`: `pickRuns`, `newKeys`, `runQueue`, `reportText`, `signalTone`, `evidenceOf`.
- **e2e** `frontend/e2e/morningcheck.spec.ts` (nieuw, project `kern`): de fixture-actie uit de testomgeving; een nep-sessie voor één tenant via `page.route('**/api/tenants', …)` zoals in `core.spec.ts`; één tenant-scenario voor Start.
- Opstarttijd één keer meten (`tests\Measure-JorStartup.ps1 -Runs 3`); de actie laadt niet bij het starten.

### Risico's
- **Refactor van gedeelde code** kan Start ("Binnenkort verlopen"), het assessment of het licentieoverzicht breken: alleen verplaatsen, niet aanpassen; de bestaande tests zijn de vangrails en mogen niet aangepast worden om groen te worden. Daarom stap 1 eerst helemaal groen.
- **Rate limits en tijd**: drie tenants tegelijk; per tenant een handvol Graph-aanroepen plus één gefilterde Get-EXOMailbox. Het laden van de Exchange-module kost tijd; de time-out van 5 minuten vangt een hangende tenant af (Mislukt).
- **Product Assessment**: `assessmentAction` in `App.tsx` zoekt op `assessment === true`; deze actie heeft `assessment: false`, dus Nieuw assessment blijft naar het echte assessment wijzen. Houd dat zo.
- **Eigen-account zonder Exchange**: doorsturen is dan Niet gecontroleerd met een hint, nooit "Niets gevonden".
- **Gevoelige gegevens**: de uitslag bevat UPN's en apparaatnamen, net als andere runuitvoer; blijft lokaal en volgt het bestaande opschonen.

## Afwijkingen

- **Versie:** gebouwd als **0.34.0** op `main`.
- **Gedeelde foutpatronen:** acties zien alleen publieke commando's. Daarom is er een nieuwe publieke functie
  `Get-JorCheckErrorKind -Message` (NotLicensed, NoAccess, SignIn, Other), die `Resolve-JorCheckError` ook gebruikt.
  Gevolg voor het assessment: een 400 "not applicable to target tenant" is nu NotApplicable in plaats van Error.
- **Probleemtekst in Get-JorExpiringData:** de reader van `Get-JorExpiringItem` geeft de Graph-status mee in
  `Exception.Data['JorStatus']`/`['JorMessage']`, zodat de probleemtekst byte-voor-byte gelijk blijft. Bij een
  andere reader (de ochtendcheck) wordt het "<deel> konden niet worden gelezen: <melding>".
- **`pickRuns(runs)`** heeft geen parameter `now`: die is niet nodig, want de baseline wordt bepaald ten opzichte van
  de dag van `latest`.
- **Start:** de ochtendcheck leest daar zelf de runs van de ene tenant. In Alle tenants deelt hij de runs met
  Portfolio.
- **Niet getest:** Stoppen tijdens een run zit niet in de e2e (er is geen trage nep-run). Het afbreken van de
  wachtrij is getest in Vitest (`runQueue`). De handmatige test op echte tenants is voor Jordy.
