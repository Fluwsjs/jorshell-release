# Spec: Assessment 2.0 — meer checks, frameworks, uitzonderingen en professionele rapporten

Status: gereviewd (zie `review-spec.md`; GPT-bevindingen in `review-spec.gpt.md`)

## Deel 1 — voor mensen

### Uitkomst
Het tenant-assessment controleert ongeveer 75 punten in plaats van 45, laat zien hoe een tenant scoort op
CISA SCuBA, en houdt rekening met bewust geaccepteerde risico's per tenant. Het rapport is een stuk dat je
zo aan een klant geeft: een PDF met voorblad, managementsamenvatting, actieplan en technische bevindingen,
en een opgemaakte Excel-werkmap. CIS-labels komen later, als de CIS-benchmarktekst beschikbaar is.

### Levering in drie fasen
Elke fase is een eigen release en werkt zelfstandig (alle datavelden zijn additief).

| Fase | Versie | Inhoud |
|---|---|---|
| 1 | 0.31.0 | ~30 nieuwe checks; per check framework-labels, inspanning en impact (ook voor de 45 bestaande) |
| 2 | 0.32.0 | Uitzonderingen per tenant (Core, API, audit, UI), score, framework-score, trend, frontend |
| 3 | 0.33.0 | Nieuw HTML-rapport, printversie, PDF via Edge, Excel-werkmap, oude rapporten opnieuw maken |

### Wat je kunt verwachten
1. *(fase 1)* Je start het assessment zoals nu (actie **Tenant-assessment**). Er zijn ongeveer 30 nieuwe
   checks bij, in de bestaande categorieën: Conditional Access, Exchange (nu ook Defender for Office),
   Identiteit en Intune. Er is geen nieuwe aanmelding of nieuw recht nodig.
2. *(fase 1 labels, fase 2 weergave)* Een check heeft, waar dat goed onderbouwd is, een label
   **CISA SCuBA**. In het overzicht zie je per framework: "CISA SCuBA: 21 van 30 gecontroleerde punten in
   orde". Er staat altijd bij dat dit geen volledige audit is. In de bevindingenlijst kun je filteren op
   framework.
3. *(fase 2)* Bij een bevinding met status **Niet in orde** of **Waarschuwing** kies je **Uitzondering**.
   Daar kun je:
   - de **ernst aanpassen** voor deze tenant (bijvoorbeeld gasten van Laag naar Hoog), met een reden;
   - het risico **accepteren**, met een reden en een einddatum (hoogstens 12 maanden vooruit).
   Een uitzondering geldt **vanaf het volgende assessment**; dat staat in het venster. Een geaccepteerde
   check telt niet mee in de score, telt op het Start-dashboard apart als **Geaccepteerd** (niet als "Niet
   in orde") en staat in het rapport apart onder **Geaccepteerde risico's**. Is de einddatum verstreken, dan
   telt hij weer mee en staat hij gemarkeerd als **verlopen**. Alle uitzonderingen van een tenant zie en
   verwijder je in het onderdeel **Uitzonderingen** van het assessmentscherm. Elke wijziging komt in het
   auditlog.
4. *(fase 2)* Het assessmentscherm toont een **trendlijn** met de score van de laatste 6 volledige
   assessments.
5. *(fase 3)* Je downloadt het rapport als **PDF**, **HTML**, **Excel** of **JSON**. De PDF (A4, staand)
   bevat:
   - voorblad: klantnaam, primair domein, datum, "Opgesteld door <bedrijfsnaam>" (als ingesteld);
   - managementsamenvatting (1 pagina): score met trend, score per categorie, framework-dekking, en de
     5 belangrijkste risico's in gewone taal ("Waarom dit ertoe doet");
   - actieplan: open bevindingen gegroepeerd als **Snelle winst**, **Korte termijn** en **Project**;
   - bevindingen per categorie, met status, ernst, detail, advies en link;
   - geaccepteerde risico's, vergelijking met het vorige assessment, en een bijlage met getroffen objecten
     (hoogstens 25 per check, met "volledige lijst in de Excel");
   - paginanummers en een kop-/voettekst met klantnaam en datum.
6. *(fase 3)* Het HTML-rapport heeft dezelfde opbouw, in het licht, en is interactief (bevindingen in- en
   uitklappen).
7. *(fase 3)* De Excel-werkmap heeft altijd zes opgemaakte tabbladen: Samenvatting (met grafieken),
   Actieplan, Bevindingen, Getroffen objecten, Vergelijking en Uitzonderingen. Alles staat klaar om af te
   drukken.
8. *(fase 3)* Download je een rapport van een assessment van vóór fase 3, dan maakt JorShell het rapport
   opnieuw in de nieuwe stijl, in elk formaat. Wat een oud assessment niet heeft (labels, inspanning) blijft
   weg. Lukt de PDF niet (bijvoorbeeld geen Edge), dan krijg je een duidelijke melding en werken HTML en Excel
   gewoon.

### In scope
- ~30 nieuwe checks (lijst in Deel 2), alleen via Microsoft Graph en Exchange Online.
- Per check: framework-labels (voorlopig alleen SCuBA), inspanning en een zin in gewone taal over de impact;
  ook voor de 45 bestaande.
- Uitzonderingen per tenant (ernst aanpassen, risico accepteren) met UI, API en audit.
- Trend, framework-score en het aantal geaccepteerde risico's in het assessment en op het Start-dashboard.
- Nieuw HTML-rapport, printversie, PDF via Microsoft Edge (headless), nieuwe Excel-werkmap.
- Bedrijfsnaam en accentkleur voor het rapport via `config/jorshell.json`.
- Opnieuw maken van rapporten van oude assessments bij downloaden.

### Buiten scope
- CIS-labels (later, zodra Jordy de CIS M365 v7.0.0-benchmark heeft; het tagpatroon staat ze al toe).
- Teams, Purview/DLP en andere diensten die een nieuwe verbinding vragen.
- Maester als bijlage of engine.
- Geplande assessments, e-mail of meldingen.
- Logo in het rapport; een scherm om de huisstijl in te stellen.
- Teksten van checks per tenant aanpassen; checks per tenant helemaal uitzetten (accepteren is de weg).
- Rapporten in een andere taal dan Nederlands.
- Vergelijking tussen tenants.

### Open vragen
Geen.

## Deel 2 — voor de agent

### Context
- Relevante bestanden (pad + waarom):
  - `src/JorShell.Core/Public/Invoke-JorCheck.ps1` — definieert één check; krijgt `-Tags`, `-Effort`, `-Impact`.
  - `src/JorShell.Core/Public/New-JorFinding.ps1` — `Invoke-JorCheck` splat zijn finding hierheen; krijgt
    dezelfde drie parameters (optioneel, zodat de collector-foutfinding `XX-00` uit
    `Invoke-JorAssessment.ps1` blijft werken).
  - `src/JorShell.Core/Private/JorAssessment.ps1` — categorieën, licentie-features, score
    (`Measure-JorAssessmentScore`), vergelijking (`Compare-JorAssessmentFinding`), opslag
    (`Save-JorAssessment`), samenvatting (`ConvertTo-JorAssessmentSummary`).
  - `src/JorShell.Core/Private/JorAssessmentReport.ps1` — huidige HTML (`ConvertTo-JorAssessmentHtml`) en
    Excel (`ConvertTo-JorAssessmentExcel`); wordt in fase 3 herschreven.
  - `src/JorShell.Core/Private/JorExport.ps1` — `ConvertTo-JorExcelContent`: cellen één voor één via EPPlus,
    tekst nooit als formule. Volg dit patroon in de nieuwe Excel.
  - `src/JorShell.Core/Public/Invoke-JorAssessment.ps1`, `Get-JorAssessment.ps1` — run en kopieën naar een map.
  - `src/JorShell.Core/Public/Set-JorRoleTemplate.ps1` — patroon voor een Core-cmdlet die valideert, atomair
    schrijft (`Write-JorJsonFile`, `JorRunRecord.ps1`) en audit schrijft.
  - `src/JorShell.Core/Public/Get-JorConfig.ps1` — leest `config/jorshell.json`; gooit bij ongeldige waarden.
  - `assessment/collectors/*.ps1` + `_shared.ps1` — de checks en gedeelde, gecachete helpers
    (`Get-AssessmentUser`, `Get-AssessmentRole`, `Get-AssessmentAdmin`, `Get-AssessmentCaPolicy`,
    `Test-AssessmentCaRequiresMfa`, `Get-AssessmentRegistration` …) en in `conditional-access.ps1`
    `Test-CaEveryUser` / `Test-CaEveryApp`.
  - `src/JorShell.Server/Private/JorAssessmentApi.ps1` — rapportformaten en handlers;
    routes in `src/JorShell.Server/Public/Start-JorShellServer.ps1` (rond regel 279).
  - `src/JorShell.Server/Private/JorWorkflowApi.ps1` (rond 196–239) — patroon voor een 400 met
    `{ error, problems: [{ field, message }] }`.
  - `config/app-permissions.json` — de Reader-rechten; die gelden zowel voor app-registraties als voor de
    gedelegeerde aanmelding (`JorSignIn.ps1`). Nieuwe checks gebruiken **alleen** rechten uit deze lijst.
  - `frontend/src/components/AssessmentView.tsx`, `frontend/src/components/Home.tsx` (Start-dashboard,
    tellingen), `frontend/src/components/ui.tsx` (`Dialog` met focus-trap en Escape, `Sparkline`),
    `frontend/src/types.ts` (`Assessment`, `Finding`, `AssessmentSummary`, `AssessmentReportFormat`).
  - `tests/JorShell.Assessment.Tests.ps1` — patroon voor gemockte Graph (`Mock Invoke-JorGraph -ModuleName JorShell.Core`).
  - `tests/JorShell.Rollback.Tests.ps1` — leest data met JorShell `v0.26.0` uit git.
  - `tests/contracts/api.json` — API-contract; `tests/fixtures/0.26/.../assessments/*/assessment.json` — oud formaat.
  - `docs/adr/0002-migratiebeleid.md` — wijzigingen aan data liefst additief.
- Bestaande patronen om te volgen:
  - Collectors roepen `Invoke-JorCheck` aan met een scriptblock dat `@{ Status; Detail; AffectedObjects }`
    teruggeeft. Licenties via `-Requires`, Exchange via `-Service Exchange`.
  - Een licentie die in het scriptblock meetelt: `$Assessment.Features['<naam>'] -ne $false` (onbekend telt
    als aanwezig), zoals `identity.ps1` en `_shared.ps1`.
  - Intune-beleid via `deviceManagement/configurationPolicies` (beta) en `templateReference.templateFamily`,
    zoals INT-05 en INT-06.
  - Schrijven is atomair (tijdelijk bestand, dan vervangen, zoals `Write-JorJsonFile`); audit via `Write-JorAudit`.
  - Alle gebruikersteksten Nederlands; code en commentaar Engels.
- Research of documentatie:
  - CISA SCuBA-baselines (publiek, ID's als `MS.AAD.3.1v1`): <https://github.com/cisagov/ScubaGear> (map
    `baselines`). Dit is de enige bron voor framework-tags in deze spec.
  - Maester-tests (MIT) bevatten SCuBA-koppelingen per test en zijn een bruikbare controle:
    <https://github.com/maester365/maester> (map `tests`). Leidend is de baselinetekst van ScubaGear.
  - Chromium ondersteunt `@page`-margeboxen met `counter(page)` en `counter(pages)` sinds versie 131:
    <https://developer.chrome.com/blog/print-margins>. Edge is Chromium; headless `--print-to-pdf` gebruikt
    dezelfde printpipeline (dit is niet apart bevestigd: zie Risico's).

### Ontwerp

#### 1. Checkdefinitie (`Invoke-JorCheck`, `New-JorFinding`) — fase 1
Nieuwe parameters op `Invoke-JorCheck`:
- `-Tags [string[]]`, optioneel. Elk element voldoet aan `^(CIS|SCuBA):[A-Za-z0-9.]+$`. In deze spec
  alleen `SCuBA:`-tags, bijvoorbeeld `SCuBA:MS.AAD.3.1v1`. Alleen een tag als die herleidbaar is naar een
  SCuBA-baseline **en** het Pass-criterium van de check overeenkomt met die baseline; anders of bij twijfel
  weglaten. Elke tag staat met zijn bron in `docs/assessment-frameworks.md` (tabel: check-ID, tag, bron).
- `-Effort`, `ValidateSet('QuickWin', 'ShortTerm', 'Project')`. Verplicht als `-Severity` niet `Info` is.
- `-Impact [string]`: één zin in gewone taal waarom dit ertoe doet, voor een niet-technische lezer
  (max. 200 tekens). Verplicht als `-Severity` niet `Info` is.
- Ontbreekt `-Effort` of `-Impact` bij een niet-Info-check, dan gooit `Invoke-JorCheck` een fout (dit is een
  programmeerfout, geen bevinding).
- `New-JorFinding` krijgt `-Tags`, `-Effort`, `-Impact`, alle optioneel (zonder de verplichtingsregel).
  De finding krijgt `tags` (lege array als er geen zijn), `effort` (of `$null`) en `impact` (of `$null`).

Weergave van `Effort` in het Nederlands: `QuickWin` = "Snelle winst", `ShortTerm` = "Korte termijn",
`Project` = "Project". Leg dat vast op één plek in PowerShell en één plek in de frontend.

Nieuwe licentie-feature in `$script:JorAssessmentFeatures`:
`DefenderO365 = @{ Label = 'Microsoft Defender for Office 365'; Plans = @('ATP_ENTERPRISE', 'THREAT_INTELLIGENCE') }`,
en `'DefenderO365'` erbij in de `ValidateSet` van `-Requires`.

In `summary.json` komt (additief) `version`: de JorShell-versie van het assessment, nodig voor de
opmerking over nieuwe controles (§5).

#### 2. Nieuwe checks — fase 1
Elke check: één Pass- en één Fail-test (zie Testplan). Endpoint en eigenschap vóór het bouwen controleren in
Microsoft Learn. Bestaat een endpoint alleen in beta, gebruik dan `-ApiVersion beta` (zoals INT-05). Werkt een
check niet betrouwbaar met de beschikbare API, laat hem dan weg en noteer dat in `docs/assessment-frameworks.md`
onder "Niet gebouwd", met de reden (welk endpoint of welke eigenschap faalt). Jordy beoordeelt die lijst in
`/review-code`. Drempels gaan naar `Get-JorAssessmentSetting` als ze instelbaar moeten zijn.

Gemeenschappelijke definities:
- "Actief" CA-beleid = `state -eq 'enabled'`.
- "Eist MFA" = `Test-AssessmentCaRequiresMfa` (MFA of authenticatiesterkte), zoals CA-02.
- "Alle gebruikers" = `Test-CaEveryUser`; "alle apps" = `Test-CaEveryApp`.
- "Bevoorrecht account" = `Get-AssessmentAdmin`, dezelfde lijst als ID-02.

**Conditional Access** (`conditional-access.ps1`, alle `-Requires EntraP1`, bron `Get-AssessmentCaPolicy`):

| Id | Titel | Ernst | Inspanning | Fail / Warning |
|---|---|---|---|---|
| CA-07 | Actief beleid dat niemand raakt | Low | QuickWin | Warning als een actief beleid geen gebruikers, groepen, rollen of gasten insluit |
| CA-08 | Brede uitsluitingen | Medium | ShortTerm | Warning als een actief beleid meer dan `caExclusionMax` (nieuw, standaard 5) gebruikers+groepen uitsluit, of een directoryrol uitsluit |
| CA-09 | Uitgesloten accounts buiten break-glass | High | QuickWin | Fail als een actief beleid dat MFA eist voor alle gebruikers gebruikers uitsluit die niet aan `breakGlassPattern` voldoen; die zijn de getroffen objecten |
| CA-10 | Apparaat vereist (compliant of hybride join) | Medium | Project | Fail als geen actief beleid `compliantDevice` of `domainJoinedDevice` eist. Ook `-Requires Intune` |
| CA-11 | MFA voor gasten | Medium | QuickWin | Fail als geen actief beleid gasten/externe gebruikers insluit en MFA eist (of alle gebruikers insluit met MFA zonder gasten uit te sluiten) |
| CA-12 | Aanmeldfrequentie voor beheerders | Low | QuickWin | Warning als geen actief beleid op beheerrollen een `signInFrequency` heeft |
| CA-13 | Device code flow blokkeren | Medium | QuickWin | Fail als geen actief beleid `authenticationFlows.transferMethods` met `deviceCodeFlow` blokkeert |
| CA-14 | MFA voor Azure-beheer | High | QuickWin | Fail als geen actief beleid MFA eist voor de app Windows Azure Service Management API (`797f4846-ba00-4fd7-ba43-dac1f8f63013`) of voor alle apps en alle gebruikers |
| CA-15 | Registratie van beveiligingsgegevens beschermen | Medium | QuickWin | Fail als geen actief beleid de gebruikersactie `urn:user:registersecurityinfo` afdekt |

**Exchange / Defender for Office** (`exchange.ps1`, alle `-Service Exchange`):

| Id | Titel | Ernst | Inspanning | Bron en Fail |
|---|---|---|---|---|
| EXO-09 | Voorgedefinieerd beveiligingsbeleid | Medium | QuickWin | `Get-EOPProtectionPolicyRule`; het ATP-deel (`Get-ATPProtectionPolicyRule`) alleen als `Features['DefenderO365'] -ne $false` én `Get-Command Get-ATPProtectionPolicyRule` bestaat, anders alleen EOP beoordelen. Warning als Standard noch Strict actief is |
| EXO-10 | Anti-phishing: spoof- en imitatiebeveiliging | Medium | QuickWin | `Get-AntiPhishPolicy`: Fail als spoof intelligence uit staat; als `Features['DefenderO365'] -ne $false` ook Warning als imitatiebeveiliging (gebruikers of domeinen) nergens aan staat |
| EXO-11 | Safe Links | Medium | QuickWin | `Get-SafeLinksPolicy` + regels: Fail als geen actief beleid. `-Requires DefenderO365` |
| EXO-12 | Safe Attachments | Medium | QuickWin | `Get-SafeAttachmentPolicy` + regels: Fail als geen actief beleid met blokkeren. `-Requires DefenderO365` |
| EXO-13 | Filter voor gevaarlijke bijlagen | Medium | QuickWin | `Get-MalwareFilterPolicy`: Fail als `EnableFileFilter` in het standaardbeleid uit staat |
| EXO-14 | Externe afzenders markeren | Low | QuickWin | `Get-ExternalInOutlook`: Warning als niet ingeschakeld |
| EXO-15 | Unified audit log | High | QuickWin | `Get-AdminAuditLogConfig`: Fail als `UnifiedAuditLogIngestionEnabled` false is |
| EXO-16 | SMTP AUTH uit op organisatieniveau | Medium | ShortTerm | `Get-TransportConfig`: Fail als `SmtpClientAuthenticationDisabled` false is |

**Identiteit** (`identity.ps1`):

| Id | Titel | Ernst | Inspanning | Bron en Fail |
|---|---|---|---|---|
| ID-11 | Gebruikers mogen tenants maken | Low | QuickWin | `policies/authorizationPolicy`: Fail als `defaultUserRolePermissions.allowedToCreateTenants` true is |
| ID-12 | Wie gasten mag uitnodigen | Medium | QuickWin | idem: Fail als `allowInvitesFrom` `everyone` is; Warning bij `adminsGuestInvitersAndAllMembers` |
| ID-13 | Rechten van gasten in de directory | Medium | QuickWin | idem: Warning als `guestUserRoleId` niet de beperkte gastrol (`2af84b1e-32c8-42b7-82bc-daa82404023b`) is |
| ID-14 | Selfservice wachtwoordherstel | Low | ShortTerm | `Get-AssessmentRegistration` (`isSsprRegistered`) onder ingeschakelde leden (`accountEnabled`, `userType` Member): Warning onder 90%, Fail onder 50%; Error als de registratiedata `$null` is. `-Requires EntraP1` |
| ID-15 | Zwakke aanmeldmethoden toegestaan | Medium | ShortTerm | `policies/authenticationMethodsPolicy`: Warning als `Sms`, `Voice` of `Email` op `enabled` staat (getroffen objecten = die methoden) |
| ID-16 | Passkeys (FIDO2) beschikbaar | Low | ShortTerm | idem: Warning als `Fido2` niet `enabled` is |
| ID-17 | Aangepaste lijst verboden wachtwoorden | Low | QuickWin | `groupSettings` (sjabloon "Password Rule Settings"): Warning als `EnableBannedPasswordCheck` niet true is of de lijst leeg is. `-Requires EntraP1` |
| ID-18 | Wachtwoorden verlopen periodiek | Low | QuickWin | `domains` (`passwordValidityPeriodInDays`): Warning als een geverifieerd beheerd domein een verloopperiode heeft (niet `2147483647`; `$null` geldt als niet-verlopend) |
| ID-19 | Beheerders gesynchroniseerd vanuit on-prem | High | ShortTerm | `Get-AssessmentAdmin` + gebruikers: Fail als een bevoorrecht account `onPremisesSyncEnabled` true heeft |

**Intune** (`intune.ps1`, alle `-Requires Intune`):

| Id | Titel | Ernst | Inspanning | Bron en Fail |
|---|---|---|---|---|
| INT-08 | Windows LAPS | High | ShortTerm | `configurationPolicies` met `templateFamily` `endpointSecurityAccountProtection` en het LAPS-sjabloon (sjabloon-ID uit Microsoft Learn, met bron genoteerd in `docs/assessment-frameworks.md`): Fail als er geen toegewezen beleid is |
| INT-09 | App-beveiliging op iOS en Android | Medium | ShortTerm | `deviceAppManagement/iosManagedAppProtections` en `androidManagedAppProtections`: Warning als één platform geen toegewezen beleid heeft, Fail als beide ontbreken |
| INT-10 | Apparaten zonder compliancebeleid | Medium | QuickWin | `deviceManagement` (`settings.secureByDefault`): Fail als false (apparaten zonder beleid tellen dan als compliant) |
| INT-11 | Persoonlijke Windows-apparaten inschrijven | Low | QuickWin | `deviceManagement/deviceEnrollmentConfigurations` (platformbeperkingen): Warning als persoonlijke Windows-inschrijving niet is geblokkeerd |

Elke nieuwe check krijgt ook een eigen `-Recommendation` en `-Reference` (Microsoft Learn), zoals de bestaande.

#### 3. Uitzonderingen per tenant — fase 2
Bestand `data/<tenant>/assessment-exceptions.json` (via `Get-JorTenantDataPath`), atomair geschreven:

```json
{
  "exceptions": {
    "ID-08": { "severity": "High", "reason": "Klant werkt veel met externen", "updatedAt": "2026-12-19T10:00:00Z", "updatedBy": "CONTOSO\\jordy" },
    "CA-03": { "accepted": true, "until": "2027-06-30", "reason": "Oude scanner, vervanging in Q2", "updatedAt": "…", "updatedBy": "…" }
  }
}
```

Core-functies (patroon `Set-JorRoleTemplate`; de server-handlers zijn dun en roepen deze aan):
- `Get-JorAssessmentException -Tenant` (publiek): alle items; gooit bij een kapot bestand.
- `Set-JorAssessmentException -Tenant -CheckId [-Severity] [-Accepted] [-Until] -Reason` (publiek):
  valideert, vervangt het item volledig, schrijft atomair, audit.
- `Remove-JorAssessmentException -Tenant -CheckId` (publiek): verwijdert, schrijft atomair, audit; gooit
  een herkenbare "niet gevonden"-fout.
- `Read-JorAssessmentException` (privé) voor de run: geeft bij een ontbrekend, leeg of kapot bestand een
  lege set; bij kapot logt hij een waarschuwing.

Geldige vormen van een item (`reason` altijd verplicht):
- alleen `severity` (ernst aangepast);
- `accepted: true` + `until` (geaccepteerd);
- `severity` + `accepted: true` + `until` (beide).
`until` zonder `accepted: true` is ongeldig. `accepted: false` of weglaten betekent niet geaccepteerd; dan
moet `severity` er zijn. Een PUT **vervangt** het hele item: velden die je weglaat, vervallen.

Validatie (in `Set-JorAssessmentException`, dus server-side):
- check-ID volgens `^[A-Z]{2,4}-\d{2,3}$`; een onbekend check-ID is toegestaan (de lijst van checks
  verandert per versie);
- `severity` in de vijf ernsten; `accepted` een boolean;
- `reason` 3–500 tekens na trimmen;
- `until` een datum `yyyy-MM-dd` (geen tijd), vanaf morgen tot en met dezelfde dag 12 maanden na vandaag,
  op de **lokale datum** van de computer (`[datetime]::Today`);
- onbekende velden in de body: 400.
- `updatedAt` = nu in UTC (ISO 8601); `updatedBy` = `(Get-JorIdentity).User`, zoals de audit.

Kapot bestand (geen geldige JSON):
- run: het assessment faalt niet; waarschuwing in het log, draait zonder uitzonderingen;
- API: GET, PUT en DELETE geven een 500 met een duidelijke Nederlandse melding; PUT en DELETE schrijven
  **niets** (het bestand blijft zoals het is).
Ontbreekt het bestand of is het leeg, dan zijn er geen uitzonderingen.

**Toepassen tijdens de run** (een momentopname in het assessment). De rundatum is de lokale datum van
`startedAt`; "tot en met" betekent dat de uitzondering op de dag van `until` nog geldt.
- `severity`: de finding krijgt de nieuwe `severity` en `defaultSeverity` = de oorspronkelijke. Geldt bij
  elke status.
- `accepted` geldt **alleen als de status Fail of Warning is**; bij Pass, NotApplicable en Error wordt de
  acceptatie genegeerd (geen `exception` op de finding).
  - `until` ≥ rundatum: de finding krijgt `exception = @{ reason; until; expired = $false }` en telt niet
    mee in score en categoriescores.
  - `until` < rundatum: `exception = @{ reason; until; expired = $true }`; telt gewoon mee.
- `status` verandert nooit door een uitzondering.

#### 4. Score, framework-score, trend (in `JorAssessment.ps1`) — fase 2
- "Volledig assessment" = `partial` is false (bestaand veld). Checks met Error of NotApplicable maken een
  assessment niet gedeeltelijk.
- `Measure-JorAssessmentScore` slaat findings met een niet-verlopen `exception` over. De samenvatting krijgt
  `accepted` (aantal findings met een niet-verlopen `exception`). `counts` blijft per status zoals nu.
- Start-dashboard (`Home.tsx`) en tellingen in `AssessmentView`: "Niet in orde"/"Waarschuwing" tonen
  `counts` min de geaccepteerde van die status, en daarnaast **Geaccepteerd: n** (alleen als n > 0). Zet
  daarvoor in de samenvatting `acceptedByStatus = @{ Fail; Warning }`.
- Vergelijking (`Compare-JorAssessmentFinding`) blijft per status; een geaccepteerde finding krijgt daar
  de badge **Geaccepteerd** (veld `accepted` per vergelijkingsregel).
- `frameworks`: per framework (`CIS`, `SCuBA`) `{ key; label; passed; total }`, waarbij `total` = findings
  met minstens één tag van dat framework en status Pass, Warning of Fail (geaccepteerde niet), en
  `passed` = die met status Pass. Labels: `CIS Microsoft 365 v7.0.0` en `CISA SCuBA`. Een framework zonder
  getelde findings laat je weg (in deze spec dus alleen SCuBA).
- `trend`: maximaal 6 items `{ id; startedAt; score }`, oud naar nieuw: de vorige volledige assessments van
  de tenant plus het huidige als dat volledig is. Bij een gedeeltelijk assessment: `[]`.
- Nieuwe velden in `assessment.json` (allemaal additief): per finding `tags`, `effort`, `impact`,
  `defaultSeverity`, `exception`; op recordniveau `frameworks`, `trend` en (fase 3) `reportVersion`; in
  `summary` `accepted` en `acceptedByStatus`. Lezers gaan uit van `[]`/`$null` als een veld ontbreekt.

#### 5. Rapporten — fase 3
Alles in `JorAssessmentReport.ps1` (mag opgesplitst worden in meerdere `Private`-bestanden). Gedeelde bouwstenen:
- `ConvertTo-JorAssessmentHtml -Record [-Print]`: één zelfstandig HTML-bestand, geen externe bronnen, geen
  JavaScript in de printversie. Een `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; script-src 'unsafe-inline'">`
  (zonder `script-src` in de printversie). Alle tekst via `ConvertTo-JorHtmlText`.
- Grafieken als inline SVG uit PowerShell: scoreboog, staven per categorie, trendlijn, framework-balken.
- Lettertype `Segoe UI`, met `system-ui` als terugval. Licht thema. Accentkleur uit de config, anders `#2563EB`.
  Ernstkleuren vast (Critical/High/Medium/Low/Info) en met tekstlabel, nooit alleen kleur.
- Printversie: `@page { size: A4; margin: 18mm 16mm 20mm }`, margeboxen met klantnaam + datum (boven) en
  `"Pagina " counter(page) " van " counter(pages)` (onder). Voorblad zonder kop-/voettekst (`@page :first`).
  `break-before: page` per hoofdstuk; `break-inside: avoid` per bevinding.
- Volgorde van hoofdstukken: zie Deel 1 punt 5. Top-5 risico's = open findings (Fail, dan Warning), niet
  geaccepteerd, gesorteerd op ernst en dan `Get-JorFindingRank`; toon titel, ernst en `impact`
  (terugval: `detail`). Actieplan = dezelfde open findings, gegroepeerd op `effort` (zonder effort: groep
  "Overig"), binnen een groep op ernst.
- Geaccepteerde risico's en het Excel-tabblad Uitzonderingen tonen de **momentopname** uit het assessment
  (`defaultSeverity`/`exception` per finding), niet het actuele uitzonderingenbestand.
- Vergelijking: heeft het vorige assessment een lagere `version` (uit zijn `summary.json`, vergeleken als
  `[version]`; ontbreekt die, dan geldt hij als lager), zet er dan bij: "Deze versie bevat nieuwe
  controles; nieuwe bevindingen kunnen daardoor komen."
- Gedeeltelijk assessment: op voorblad en samenvatting "Gedeeltelijk assessment: alleen <categorieën>",
  zonder trend.
- Niet-gecontroleerde checks (NotApplicable, Error) staan per categorie onderaan met hun reden; ze tellen
  niet mee.

PDF (`ConvertTo-JorAssessmentPdf -Record -Path`):
- Zoek Edge via `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe` (standaardwaarde),
  daarna `${env:ProgramFiles(x86)}` en `$env:ProgramFiles` + `\Microsoft\Edge\Application\msedge.exe`.
- Schrijf de printversie naar een tijdelijk bestand in een eigen tijdelijke map; maak daarnaast een lege
  tijdelijke `--user-data-dir` (raak het Edge-profiel van de gebruiker niet aan).
- Start Edge met `Start-Process -PassThru -ArgumentList` (array) en deze argumenten:
  `--headless`, `--disable-gpu`, `--no-first-run`, `--disable-extensions`, `--no-pdf-header-footer`,
  `--user-data-dir="<tmp>"`, `--print-to-pdf="<pad>"`, `"<URI>"`. Zet elk pad- en URI-argument zelf tussen
  dubbele aanhalingstekens (PowerShell 7 doet dat niet bij spaties). De URI is `([uri]$htmlPath).AbsoluteUri`.
- Tijdslimiet **25 s** (onder de standaard Pode-request-timeout van 30 s): `WaitForExit(25000)`; lukt dat
  niet, dan `Kill($true)` (de hele procesboom). Geslaagd als het bestand bestaat en met `%PDF` begint.
- Ruim de tijdelijke map altijd op (`finally`); mislukt het opruimen, dan alleen een waarschuwing in het log.
- Een fout wordt een duidelijke Nederlandse exceptie ("PDF maken lukte niet: Microsoft Edge niet gevonden" /
  "… binnen 25 seconden" / "… Edge gaf geen PDF"). Geen paden of tokens in de melding buiten de JorShell-map.

Excel (`ConvertTo-JorAssessmentExcel -Record`), via EPPlus zoals `ConvertTo-JorExcelContent` (tekst nooit
als formule). Altijd deze zes tabbladen, in deze volgorde:
- **Samenvatting**: klant, datum, score, aantallen per status, geaccepteerd; tabel per categorie met score en
  een staafdiagram (EPPlus-chart); framework-tabel; trendtabel met lijndiagram (als er ≥ 2 punten zijn).
- **Actieplan**: Groep, Id, Titel, Ernst, Status, Impact, Advies.
- **Bevindingen**: Id, Categorie, Titel, Ernst, Oorspronkelijke ernst, Status, Inspanning, CIS, SCuBA,
  Detail, Advies, Link, Aantal getroffen.
- **Getroffen objecten**: Id, Titel, Object (één rij per object; alle opgeslagen objecten).
- **Vergelijking**: kolommen zoals nu, plus Geaccepteerd.
- **Uitzonderingen**: Id, Titel, Soort (Ernst aangepast / Geaccepteerd / Verlopen), Reden, Tot en met.
- Een tabblad zonder rijen krijgt de kopregel en één regel tekst ("Geen vorig assessment",
  "Geen uitzonderingen", "Geen getroffen objecten", "Geen open bevindingen").
- Tabbladen met rijen (alle behalve Samenvatting): kopregel in de accentkleur met witte tekst, bevroren, als
  Excel-tabel met filters, voorwaardelijke opmaak op Ernst en Status. Samenvatting: wel kopopmaak, geen
  Excel-tabel. Elk tabblad: kolombreedtes passend (max. 60, tekstterugloop), afdrukken A4 liggend, passend op
  paginabreedte, kop-/voettekst met klantnaam, datum en paginanummer.

Opslag (`Save-JorAssessment`): schrijft zoals nu `assessment.json`, `summary.json`, `rapport.html`,
`rapport.xlsx`, en nu ook `rapport.pdf`; **elk bestand atomair** (tijdelijk bestand, dan vervangen; de laatste
schrijver wint). `assessment.json` krijgt `reportVersion = 2`. Mislukt de PDF, dan logt de run een
waarschuwing en gaat hij door; het assessment slaagt. `Invoke-JorAssessment -OutputPath` en `Copy`-functies
nemen `rapport.pdf` mee als die bestaat.

Huisstijl in `config/jorshell.json`, optioneel:
```json
"report": { "companyName": "Voorbeeld IT", "accentColor": "#2563EB" }
```
`Get-JorConfig` geeft `report` ongewijzigd door en valideert het **niet** (een tikfout mag de app niet
blokkeren). De rapportcode valideert één keer per rapport: `companyName` max. 80 tekens; `accentColor`
volgens `^#[0-9A-Fa-f]{6}$`. Ongeldige waarde: waarschuwing in het log en de standaard gebruiken.

#### 6. API
Fase 2:
- `GET /api/tenants/:id/assessment-exceptions` → `{ "exceptions": [ { "checkId", "severity"|null, "accepted", "until"|null, "reason", "updatedAt", "updatedBy" } ] }`.
- `PUT /api/tenants/:id/assessment-exceptions/:checkId`, body `{ "severity"?: string, "accepted"?: boolean, "until"?: string, "reason": string }`
  → 200 met het item. 400 bij ongeldige invoer in het bestaande formaat `{ error, problems: [{ field, message }] }`
  (Nederlandse melding per veld).
- `DELETE /api/tenants/:id/assessment-exceptions/:checkId` → 204; 404 als het niet bestaat.
- 500 met Nederlandse melding bij een kapot bestand (zie §3); er wordt dan niets geschreven.
- Audit (in de Core-functies): `Write-JorAudit -Action 'jorshell.assessment.exception.set'` /
  `…exception.delete` met check-ID, soort en einddatum (de reden mag in de audit).
- Zelfde beveiliging als de andere wijzigende routes (sessietoken, Host/Origin-controle); tenant-ID valideren
  zoals de bestaande assessment-routes. Alles toevoegen aan `tests/contracts/api.json`.

Fase 3:
- `GET /api/tenants/:id/assessments/:assessmentId/report?format=pdf` — nieuw formaat in
  `$script:JorAssessmentReportFormats` (`rapport.pdf`, `application/pdf`).
- Opnieuw maken, per aanvraag van een rapport (elk formaat behalve `json`):
  1. Ontbreekt `reportVersion` in `assessment.json` of is die lager dan 2: maak `rapport.html` en
     `rapport.xlsx` opnieuw uit `assessment.json` (atomair) en zet `reportVersion = 2` in `assessment.json`.
  2. Bij `format=pdf` en geen `rapport.pdf`: maak de PDF. Mislukt dat, dan 500 met de Nederlandse melding;
     stap 1 is dan al gebeurd, dus HTML en Excel worden niet nog eens opnieuw gemaakt en blijven downloadbaar.
  - Voor het opnieuw maken wordt de trend berekend uit de `summary.json` van eerdere volledige assessments
    (startedAt vóór dit assessment).
  - Audit zoals de bestaande export.

#### 7. Frontend (`AssessmentView.tsx`, `Home.tsx`, `types.ts`)
Fase 2:
- `types.ts`: `Finding` krijgt de optionele velden `tags?: string[]`, `effort?: 'QuickWin'|'ShortTerm'|'Project'|null`,
  `impact?: string|null`, `defaultSeverity?: FindingSeverity|null`,
  `exception?: { reason: string; until: string; expired: boolean } | null` (oude data heeft ze niet; lees
  met `?? []` / `?? null`). `Assessment` krijgt `frameworks?` en `trend?`; `AssessmentScore` krijgt
  `accepted?` en `acceptedByStatus?`.
- Trend: `Sparkline` uit `ui.tsx` naast de score, met de waarden als schermlezertekst. Verborgen bij minder
  dan 2 punten.
- Framework-blok met "x van y gecontroleerde punten in orde" en de zin "Geen volledige audit: alleen de
  punten die JorShell controleert." Verborgen als `frameworks` leeg is.
- Filter op framework (Alle / CIS / CISA SCuBA, alleen frameworks die in het assessment voorkomen) naast de
  bestaande filters.
- Per bevinding labels voor tags en inspanning; badge **Geaccepteerd tot <datum>** of **Uitzondering verlopen**;
  bij aangepaste ernst "(was <ernst>)".
- Knop **Uitzondering** alleen bij bevindingen met status Fail of Warning. Opent een `Dialog` (uit `ui.tsx`):
  ernst kiezen (optioneel), "Risico accepteren" (vinkje + datum, standaard vandaag + 6 maanden, max. 12
  maanden), reden (verplicht), en de tekst "Geldt vanaf het volgende assessment." Bestaat er al een
  uitzondering voor deze check, dan staat die ingevuld (PUT vervangt hem). Validatie in de client voor directe
  feedback, de server is leidend; serverfouten per veld tonen bij dat veld.
- Onderdeel **Uitzonderingen**: een segmentkeuze "Assessments | Uitzonderingen" bovenaan `AssessmentView`
  (standaard Assessments; deep links met `initialFinding`/`initialStatus` openen Assessments). Toont een
  tabel met alle uitzonderingen van de tenant, met verwijderen (bevestigen).
- Start-dashboard en tellingen: zie §4.
- Toegankelijk: labels bij alle velden, status niet alleen via kleur.
- Gebruik de bestaande componenten (`ui.tsx`, `Badges.tsx`, `Table.tsx`) en stijl.

Fase 3:
- `AssessmentReportFormat` krijgt `'pdf'`. Downloadknoppen: **PDF** eerst (primair), daarna HTML, Excel,
  JSON. Tijdens het maken een laadstatus; bij een fout de melding van de server.

### Codevoorbeelden

```powershell
Invoke-JorCheck -Assessment $Assessment -Id 'CA-13' -Title 'Device code flow blokkeren' -Severity Medium `
    -Requires EntraP1 -Effort QuickWin -Tags 'SCuBA:MS.AAD.3.9v1' `
    -Impact 'Aanvallers misbruiken de apparaatcode-aanmelding om via phishing toegang te krijgen.' `
    -Recommendation 'Blokkeer de device code flow met Conditional Access, met uitzondering van bekende vergaderapparaten.' `
    -Reference 'https://learn.microsoft.com/entra/identity/conditional-access/policy-block-authentication-flows' `
    -ScriptBlock {
        $policies = @(Get-AssessmentCaPolicy | Where-Object { $_.state -eq 'enabled' })
        $blocking = @($policies | Where-Object {
            @($_.conditions.authenticationFlows.transferMethods -split ',') -contains 'deviceCodeFlow' -and
            @($_.grantControls.builtInControls) -contains 'block'
        })
        if ($blocking.Count -gt 0) { @{ Status = 'Pass'; Detail = "Geblokkeerd door: $($blocking.displayName -join ', ')." } }
        else { @{ Status = 'Fail'; Detail = 'Geen actief beleid blokkeert de device code flow.' } }
    }
```
(Het SCuBA-nummer hierboven is een voorbeeld; controleer elk nummer tegen de baseline.)

```powershell
# Score: geaccepteerde risico's tellen niet mee.
$counted = @($Findings | Where-Object { -not ($_.exception -and -not $_.exception.expired) })
```

### Acceptatiecriteria

**Fase 1 (0.31.0)**
- [x] Een volledig assessment (gemockt) bevat de 45 bestaande en de nieuwe checks (minus de in
      `docs/assessment-frameworks.md` met reden als "Niet gebouwd" genoteerde); elk ID is uniek en volgt het patroon.
- [x] Elke niet-Info-check heeft `effort` en `impact`; elke tag volgt het patroon, is een `SCuBA:`-tag en
      staat met bron in `docs/assessment-frameworks.md` (test leest de collectors met mocks en vergelijkt).
- [x] `Invoke-JorCheck` gooit bij een niet-Info-check zonder `-Effort` of `-Impact`; `New-JorFinding` zonder
      deze parameters (zoals `XX-00`) werkt nog.
- [x] Elke nieuwe check heeft een test voor Pass en voor Fail (of Warning), met gemockte Graph/Exchange.
- [x] Checks met `-Requires DefenderO365` worden NotApplicable zonder die licentie; Exchange-checks zonder
      Exchange-verbinding NotApplicable met de bestaande melding. EXO-09 zonder Defender-licentie (en zonder
      het ATP-cmdlet) geeft een uitslag op basis van EOP, geen Error.
- [x] ID-14 geeft Error als de registratiedata ontbreekt; ID-18 behandelt `$null` als niet-verlopend.
- [x] `summary.json` bevat `version`.

**Fase 2 (0.32.0)**
- [x] Een geaccepteerde, niet-verlopen uitzondering op een Fail/Warning haalt de check uit score en
      categoriescore; een verlopen niet; een acceptatie op een Pass wordt genegeerd; `summary.accepted` en
      `acceptedByStatus` kloppen; `status` blijft gelijk.
- [x] Een ernstaanpassing zet `severity` en `defaultSeverity` en verandert de score volgens het nieuwe gewicht.
- [x] Een uitzondering met `until` gelijk aan de rundatum geldt nog; de dag erna is hij verlopen.
- [x] Een kapot uitzonderingenbestand laat het assessment slagen met een waarschuwing in het log; GET, PUT en
      DELETE geven dan 500 en het bestand is na PUT/DELETE byte-voor-byte ongewijzigd.
- [x] `frameworks` en `trend` worden berekend zoals in het ontwerp; een gedeeltelijk assessment heeft `trend = []`.
- [x] De API weigert met 400 (formaat `problems`): onbekend ernstniveau, reden < 3 of > 500 tekens, `until`
      vandaag of eerder, `until` > 12 maanden, `accepted: true` zonder `until`, `until` zonder
      `accepted: true`, geen `severity` en geen `accepted: true`, ongeldig check-ID, onbekend veld.
      Een tweede PUT vervangt het item volledig. Geslaagde wijzigingen staan in het auditlog met
      `updatedBy` = de Windows-gebruiker. DELETE van een onbekend item geeft 404.
- [x] De bestaande rollbacktest (`v0.26.0`) leest een `assessment.json` uit deze versie en laat een
      `assessment-exceptions.json` met rust zonder fouten.
- [x] Frontend: trend, framework-blok en -filter, uitzonderingsdialoog (alleen bij Fail/Warning),
      onderdeel Uitzonderingen en de aparte telling Geaccepteerd op het Start-dashboard werken (Vitest + e2e).

**Fase 3 (0.33.0)**
- [x] Het HTML-rapport bevat de hoofdstukken uit Deel 1 punt 5 in die volgorde, de CSP-meta, en
      HTML-escaped bedrijfs- en klantnamen (test met `<script>` in de naam).
- [x] De printversie bevat geen `<script>`.
- [x] Waar Edge aanwezig is: `rapport.pdf` begint met `%PDF` en heeft meer dan 1 pagina, ook als het
      tijdelijke pad een spatie bevat; anders wordt de test overgeslagen met reden. Ontbreekt Edge (gemockt),
      dan slaagt het assessment en ontbreekt alleen de PDF. Bij een time-out (gemockt) wordt de procesboom
      gestopt en volgt de melding "… binnen 25 seconden".
- [x] De Excel heeft altijd precies de tabbladen Samenvatting, Actieplan, Bevindingen, Getroffen objecten,
      Vergelijking, Uitzonderingen (ook zonder vorig assessment of uitzonderingen); een waarde die met `=`
      begint staat als tekst; Samenvatting heeft minstens één grafiek.
- [x] Een ongeldige `report.accentColor` in de config geeft een waarschuwing en de standaardkleur; de app
      start gewoon.
- [x] Het 0.26-fixture-assessment levert via de report-route een PDF/HTML/Excel op zonder fouten; daarna
      heeft het `reportVersion = 2`.
- [x] Mislukt de PDF via de route (Edge gemockt weg), dan 500 met de Nederlandse melding; HTML en Excel van
      hetzelfde assessment geven daarna 200 in de nieuwe stijl.
- [x] Frontend: PDF-knop eerst, laadstatus en foutmelding (Vitest + e2e).

**Elke fase**
- [ ] `npm run lint`, `typecheck`, `test` (en `e2e` als schermen of API-vormen veranderen) en
      `.\tests\Invoke-JorTests.ps1` op de geraakte testbestanden met `-Analyzer` slagen; aan het eind
      `Invoke-JorQualityCheck.ps1`.

### Oplevering (per fase)
- `ModuleVersion` volgens de tabel in Deel 1, met een CHANGELOG-kopje.
- `docs/plans/PLATFORM_STATUS.md` bijgewerkt.
- Opstarttijd één keer gemeten (`tests\Measure-JorStartup.ps1 -Runs 3`) en vergeleken met de vorige versie.
- Alleen fase 3: Jordy bekijkt het rapport (PDF en Excel) één keer op een testtenant en geeft akkoord vóór
  de release.

### Testplan
- **Pester** (`tests/JorShell.Assessment.Tests.ps1`, eventueel een nieuw `tests/JorShell.AssessmentException.Tests.ps1`
  en `tests/JorShell.AssessmentReport.Tests.ps1`):
  - fase 1: per nieuwe check Pass en Fail/Warning met `Mock Invoke-JorGraph -ModuleName JorShell.Core -ParameterFilter { $Uri -like '…' }`
    en gemockte Exchange-cmdlets; `Invoke-JorCheck`/`New-JorFinding`: nieuwe parameters en validatie;
    EXO-09 zonder licentie;
  - fase 2: uitzonderingen: validatie, vervangen, toepassen, verlopen (grens op `until`), acceptatie op Pass,
    kapot bestand (run en schrijven); score, framework-score, trend, `acceptedByStatus`;
  - fase 3: HTML-structuur en escaping, printversie zonder script, Excel-tabbladen (ook leeg) en tekstcellen,
    PDF met echte Edge (overslaan als niet gevonden, pad met spatie) en met gemockte niet-gevonden/time-out;
    huisstijlvalidatie; opnieuw maken voor het 0.26-fixture.
- **Server** (`tests/JorShell.Server.Tests.ps1`, `tests/JorShell.Contract.Tests.ps1`): fase 2 exceptions-routes,
  validatie, 500 bij kapot bestand, audit; fase 3 pdf-format en opnieuw maken met mislukte PDF; contract bijgewerkt.
- **Rollback** (`tests/JorShell.Rollback.Tests.ps1`, fase 2): nieuw assessment en uitzonderingenbestand leesbaar voor 0.26.
- **Vitest**: fase 2 uitzonderingsformulier (validatie datum en reden, bestaande uitzondering ingevuld),
  trendcomponent (0, 1, 6 punten), framework-filter, telling Geaccepteerd; fase 3 downloadknoppen.
- **Playwright** (`frontend/e2e/workspaces.spec.ts` of een nieuw bestand): fase 2 uitzondering toevoegen en
  weer verwijderen; fase 3 assessment openen, PDF-knop zichtbaar.

### Risico's
- **Bestaande gebruikers en data:** alle nieuwe velden zijn additief (ADR 0002); oudere versies negeren ze.
  Het uitzonderingenbestand en `rapport.pdf` zijn nieuwe bestanden. Oude `rapport.html`/`.xlsx` worden bij een
  download overschreven met de nieuwe stijl; dat is bedoeld.
- **Score verandert:** door ~30 extra checks daalt of stijgt de score van een tenant zonder dat er iets in
  de tenant veranderde. In de vergelijking komen dan veel "nieuwe" bevindingen; zie de opmerking in §5.
- **Edge headless:** gedrag kan per Edge-versie verschillen; `@page`-margeboxen in headless zijn niet apart
  bevestigd. Valt de paginanummering weg, dan is de PDF nog bruikbaar; meld dit in de review. Een
  bedrijfsbeleid kan headless Edge blokkeren: dan geeft de PDF een duidelijke fout en werken HTML en Excel.
  Een groot rapport kan dicht bij de 25 s komen; meet de duur bij de test met echte Edge en noteer hem.
- **API-endpoints van checks:** sommige (bijv. `groupSettings`, `deviceEnrollmentConfigurations`, beta-API's)
  kunnen per tenant of licentie een fout geven. Die vallen via `Resolve-JorCheckError` op NotApplicable of
  Error en laten het assessment niet falen.
- **Framework-nummers:** een verkeerd nummer is gênant in een klantrapport. Daarom alleen SCuBA-tags met
  bron en een overeenkomend Pass-criterium; bij twijfel geen tag. CIS volgt later.
- **Looptijd:** extra Graph- en Exchange-aanroepen verlengen het assessment. Hergebruik de gecachete
  helpers in `_shared.ps1`; haal elk beleidstype één keer op.
- **Opstarttijd:** Core dot-sourcet alle `Private/*.ps1`, dus de nieuwe rapport- en uitzonderingscode laadt
  ook bij de serverstart. Houd die bestanden zonder werk op het hoogste niveau (alleen functiedefinities) en
  meet de opstarttijd per fase tegen de vorige versie.

## Afwijkingen

Fase 1 (0.31.0):
- **INT-08 (LAPS):** Microsoft Learn noemt het profiel, maar geen sjabloon-ID. De check herkent het beleid
  aan de familie `endpointSecurityAccountProtection` met de LAPS-sjabloon-ID die Intune gebruikt, of aan
  "LAPS" in `templateDisplayName`. De bron staat in `docs/assessment-frameworks.md`. De uitslag gaat via
  `Get-BaselineResult`, zoals bij INT-05: zonder Windows-apparaten NotApplicable, en bij beleid dat bestaat
  maar niet is toegewezen een Warning in plaats van een Fail.
- **CA-09:** zonder actief MFA-beleid voor alle gebruikers is de check NotApplicable (dat meldt CA-02 al).
  De spec noemde alleen Fail.
- **EXO-09:** wordt het ATP-deel ook beoordeeld, dan moet zowel EOP als Defender for Office 365 Standard of
  Strict aan hebben voor een Pass.
- **EXO-11/12:** "actief beleid" is het ingebouwde beschermingsbeleid (`IsBuiltInProtection`) of een beleid
  met een ingeschakelde regel. Voor Safe Attachments telt de actie Block of DynamicDelivery als blokkeren.
- **EXO-13:** zonder standaard antimalwarebeleid geeft de check Error (dat hoort niet voor te komen).
- **INT-11:** alleen de standaardbeperking voor apparaattypen (`deviceEnrollmentPlatformRestrictionsConfiguration`)
  wordt beoordeeld, niet de beperkingen per groep.
- **ID-19:** `$expand=principal` geeft `onPremisesSyncEnabled` niet terug. De check leest het daarom uit de
  gebruikerslijst (`Get-AssessmentUser`).
- **Labels:** EXO-15 krijgt `SCuBA:MS.SECURITYSUITE.5.1v1`. In ScubaGear staat de auditlog nu in
  `securitysuite.md`; een `defender.md` bestaat niet meer. Welke checks bewust geen label kregen en
  waarom, staat in `docs/assessment-frameworks.md`.

Fase 2 (0.32.0):
- **API-validatie in twee lagen:** de handler controleert eerst de vorm van de body (onbekende velden,
  `accepted` als boolean, tekstvelden als tekst). Daarna valideert `Set-JorAssessmentException` de inhoud.
  Bevat een body onbekende velden, dan meldt de 400 alleen die vormfouten.
- **Knoptekst:** heeft een check al een uitzondering, dan heet de knop **Uitzondering wijzigen**.
- **Vitest zonder componenttests:** het project heeft geen Testing Library. De logica achter het scherm staat
  daarom in `frontend/src/lib/assessment.ts` en is met Vitest getest: validatie van datum en reden, het invullen
  van een bestaande uitzondering, de trend bij 0, 1 en 6 punten, het framework-filter en de telling Geaccepteerd.
  De e2e-test voegt een uitzondering toe en verwijdert hem weer. Trend en framework-blok zitten niet in de e2e:
  het testassessment (0.26) heeft die velden niet.

Fase 3 (0.33.0):
- **Edge geeft het werk door:** `msedge.exe` geeft het werk door aan een ander Edge-proces en stopt direct
  (gemeten: 0,06 s). Daarom wacht `ConvertTo-JorAssessmentPdf` binnen dezelfde 25 seconden ook tot
  `rapport.pdf` er is en niet meer groeit. Bij een time-out stopt `Kill($true)` alleen de eigen procesboom;
  een doorgegeven headless Edge-proces kan dan blijven lopen.
- **Geen JavaScript in het HTML-rapport:** in- en uitklappen gaat met `<details>`. De CSP is zoals in de spec,
  met `script-src` alleen in de schermversie.
- **Ernst aangepast zonder reden:** de momentopname van een alleen aangepaste ernst bevat geen reden. In de
  Uitzonderingen van het rapport en de Excel blijft de reden daarom leeg.
- **Opnieuw maken vanuit de server:** de server kan geen privéfuncties van Core aanroepen. Daarom is er de
  publieke Core-functie `Initialize-JorAssessmentReport -Tenant -Id -Format`.
- **Contractscenario:** `404 ontbreekt` voor de Excel van het 0.26-assessment is `200 opnieuw gemaakt` geworden,
  zoals bedoeld. Daarnaast is er een scenario `400 onbekend formaat`.
- **Gemeten:** een PDF met echte Edge duurde 1,3 tot 1,5 s (16 pagina's voor het 0.26-assessment). De kop- en
  voettekst met paginanummer werken in headless Edge.
