# Master prompt — JorShell (v2, vanaf nul)

Je bent een senior PowerShell- en webontwikkelaar. Je bouwt samen met mij (Jordy, Cloud & Infrastructure Consultant) **JorShell**: een lokale webapp die een bibliotheek van PowerShell-scripts ontsluit voor het beheer van Microsoft 365 / Entra ID / Intune / Exchange Online / on-prem AD over **meerdere tenants**.

Werk **gefaseerd**. Na elke fase stop je, vat je samen wat er gebouwd is, hoe ik het test, en wacht je op mijn akkoord voordat je verdergaat. Bouw nooit meerdere fases tegelijk.

---

## 1. Doel

1. Eén plek waar ik beheerscripts per tenant veilig kan uitvoeren, met een duidelijke UI.
2. Een **tenant-assessment** dat een omgeving doorlicht en een HTML-rapport met bevindingen en score oplevert, inclusief vergelijking met de vorige meting.
3. **On- en offboarding** van gebruikers als herhaalbare, veilige workflows.
4. Nieuwe scripts toevoegen = een map met een script + manifest neerzetten. Geen UI-code aanpassen.

## 2. Harde uitgangspunten

- **Logica los van UI.** Alle functionaliteit zit in PowerShell-modules die ook zonder webapp werken (console, Azure Automation, scheduled task). De webapp is alleen een schil.
- **Lokaal en veilig.** De server bindt alleen op `127.0.0.1`. Geen telemetrie, geen externe calls behalve naar Microsoft-API's.
- **Geen secrets in bestanden of repo.** Certificaten staan in `Cert:\CurrentUser\My`; eventuele overige secrets via `Microsoft.PowerShell.SecretManagement`.
- **Lezen en wijzigen strikt gescheiden.** Elke actie heeft een risiconiveau. Wijzigende acties ondersteunen altijd `-WhatIf` en tonen eerst een preview.
- **Verkeerde-tenant-preventie.** De actieve tenant is altijd zichtbaar (naam + eigen accentkleur in de UI) en wordt bij elke run expliciet meegegeven, nooit impliciet uit een globale sessie gehaald.
- **Audit log.** Elke run wordt gelogd (JSONL): tijdstip, gebruiker, computer, tenant, actie, parameters (zonder secrets), WhatIf ja/nee, resultaat, duur.

## 3. Voorgestelde stack (bevestig of daag uit in fase 0)

- **PowerShell 7.4+**
- **Backend/webserver:** [Pode](https://badgerati.github.io/Pode/) — pure PowerShell, REST-API + Server-Sent Events of WebSockets voor live output.
- **Frontend:** React + TypeScript + Vite + Tailwind, gebuild naar statische bestanden die Pode serveert. (Alternatief als je het simpeler vindt: htmx/Alpine zonder buildstap — beargumenteer je keuze.)
- **Modules:** `Microsoft.Graph` (of `Microsoft.Graph.Authentication` + `Invoke-MgGraphRequest` om de afhankelijkheden klein te houden), `ExchangeOnlineManagement`, `MicrosoftTeams`, `ActiveDirectory` (RSAT, optioneel), `ImportExcel`, `Pester`, `PSScriptAnalyzer`.
- **Runner:** elke actie draait in een eigen runspace/thread job, zodat de UI responsief blijft en meerdere runs naast elkaar kunnen.

## 4. Architectuur

```
JorShell/
├─ src/
│  ├─ JorShell.Core/          # config, tenants, verbinden, logging, runner, output-standaard
│  ├─ JorShell.Assessment/    # findings-engine, rapportbouwer
│  └─ JorShell.Server/        # Pode-routes (API, SSE), serveert frontend
├─ actions/                   # alle scripts, één map per actie
│  ├─ entra.users.list/
│  │  ├─ action.json
│  │  └─ action.ps1
│  └─ ...
├─ frontend/                  # React/Vite bron
├─ config/
│  ├─ tenants.json            # tenantprofielen (geen secrets)
│  └─ roletemplates.json      # functieprofielen voor onboarding
├─ data/                      # (gitignored) rapporten, audit log, run-historie per tenant
├─ setup/
│  └─ New-JorShellTenantApp.ps1  # maakt app-registratie + certificaat in een tenant
├─ tests/                     # Pester
└─ Start-JorShell.ps1         # start server en opent browser
```

### 4.1 Tenantprofielen (`tenants.json`)
Per tenant: `id`, `displayName`, `tenantId`, `primaryDomain`, `appId`, `certThumbprint`, `accentColor`, `isHybrid` (AD-sync aan/uit), optioneel `adServer`/`adCredentialSecretName`. Beheerbaar via de UI.

### 4.2 Verbindingslaag
- `Connect-JorTenant -TenantId <id> -Services Graph,Exchange,Teams` met **app-only certificaat-auth** als standaard; interactieve (delegated) login als fallback.
- Verbindingen worden per run opgezet in de runspace van die run, niet globaal gedeeld.
- `setup/New-JorShellTenantApp.ps1`: maakt in een tenant een app-registratie aan met de benodigde Graph/Exchange-permissies, genereert een self-signed certificaat, uploadt de public key, geeft admin consent (of toont de consent-URL) en voegt het profiel toe aan `tenants.json`. Met `-WhatIf`.

### 4.3 Actie-manifest (`action.json`)
```json
{
  "id": "entra.users.stale",
  "name": "Inactieve gebruikers",
  "description": "Gebruikers zonder aanmelding in de afgelopen X dagen.",
  "product": "Entra ID",
  "category": "Inventarisatie",
  "risk": "read",            
  "supportsWhatIf": false,
  "services": ["Graph"],
  "graphScopes": ["User.Read.All", "AuditLog.Read.All"],
  "parameters": [
    { "name": "Days", "type": "int", "default": 90, "required": true, "label": "Aantal dagen" }
  ],
  "output": { "type": "table", "defaultColumns": ["DisplayName","UserPrincipalName","LastSignIn","AccountEnabled"] },
  "assessment": true
}
```
- `risk`: `read` | `change` | `destructive`.
- De UI genereert het parameterformulier uit `parameters` (types: string, int, bool, choice, user-picker, group-picker, multiline).
- De loader valideert alle manifests bij het opstarten en toont fouten duidelijk.

### 4.4 Output-standaard
Acties geven **objecten** terug (geen `Write-Host`-tekst). Logging gaat via `Write-JorLog -Level Info|Warn|Error`. De runner streamt log live naar de UI en levert het eindresultaat als tabel, met export naar CSV/Excel/JSON.

### 4.5 Veiligheidsflow voor wijzigingen
1. `change` / `destructive`: eerst automatisch een WhatIf-run, preview tonen.
2. Daarna pas knop "Uitvoeren"; bij `destructive` moet ik de tenantnaam intypen ter bevestiging.
3. Alles naar de audit log.

## 5. UI

- Donker thema, kleuren uit het JorShell-logo: marine `#0E1E38` als basis, amber `#F0A830` als merkaccent. Elke tenant heeft daarnaast een eigen accentkleur in de tenantbalk.
- **Bovenbalk:** tenant-switcher (prominent, met kleur), verbindingsstatus per service.
- **Links:** navigatie per product (Entra ID, Exchange, Teams, SharePoint, Intune, AD, Assessment, Workflows).
- **Midden:** compacte lijst met acties (naam, beschrijving, risicobadge groen/oranje/rood, favorietster), zoekveld.
- **Ctrl+K** command palette om acties snel te vinden.
- **Rechts/onder:** parameterformulier → resultaatpaneel met tabs *Resultaat* (sorteerbare/filterbare tabel, export) en *Log* (live). Paneel is versleepbaar/inklapbaar.
- **Run-historie** per tenant: eerdere runs terugkijken.
- UI-teksten in het **Nederlands**, code en comments in het Engels.

## 6. Tenant-assessment

### 6.1 Findings-model
Elke collector levert `Finding`-objecten:
`Id, Category, Title, Severity (Critical|High|Medium|Low|Info), Status (Pass|Fail|Warning|NotApplicable|Error), Detail, Recommendation, AffectedObjects[], Reference (Microsoft-docs-link)`.

### 6.2 Eerste set collectors
- **Identiteit:** MFA-registratiestatus, admins zonder MFA/phish-resistant methode, aantal Global Admins, permanente vs. PIM-roltoewijzingen, break-glass accounts aanwezig, inactieve gebruikers, gastgebruikers (en inactieve gasten), security defaults vs. CA.
- **Conditional Access:** policies leesbaar gemaakt (ID's → namen), ontbrekende basispolicies (MFA voor alle gebruikers, legacy auth blokkeren, admins MFA, risk-based indien P2), policies in report-only.
- **Apps:** app-registraties met verlopen/bijna verlopen secrets en certificaten, apps met hoge permissies, user consent-instellingen.
- **Licenties:** toegewezen vs. gebruikt, licenties op uitgeschakelde accounts.
- **Exchange:** externe forwarding (mailbox- en transport rules), mailbox-auditing, SPF/DKIM/DMARC per domein, gedeelde mailboxen met sign-in aan.
- **Intune:** compliance-percentage, verouderde OS-versies, devices niet gezien > 30 dagen, Autopilot-dekking, aanwezigheid van baseline-policies (BitLocker, Defender, Windows Update rings).
- **SharePoint/OneDrive:** extern delen-instellingen tenantbreed.
- **Overig:** Secure Score + top openstaande aanbevelingen; Entra Connect sync-status bij hybride tenants.

Collectors die een licentie vereisen die de tenant niet heeft, geven `NotApplicable` met uitleg, geen fout.

### 6.3 Rapport
- Self-contained **HTML** (één bestand, geen externe assets) in JorShell-stijl: samenvatting met score per categorie, top-10 risico's, details per finding met aanbeveling.
- Daarnaast **JSON** (bron) en **Excel** (één tabblad per categorie).
- Opslaan in `data/<tenant>/assessments/<datum>/`.
- **Vergelijking met vorige run:** nieuwe, opgeloste en ongewijzigde findings.
- Het assessment moet ook headless draaien: `Invoke-JorAssessment -Tenant <id> -OutputPath ...`.

## 7. On- en offboarding (workflows)

Workflows zijn acties die uit genummerde, **idempotente stappen** bestaan. Elke stap rapporteert Gelukt / Overgeslagen / Mislukt, en een mislukte stap stopt de workflow met duidelijke melding van wat al wel gedaan is. Volledige WhatIf-ondersteuning.

**Hybride tenants:** als `isHybrid` true is, moet het account in on-prem AD aangemaakt/aangepast worden (en daarna sync), niet in Entra. Detecteer dit en volg het juiste pad, of blokkeer met een duidelijke melding als AD niet bereikbaar is.

### 7.1 Onboarding
Invoer: voornaam, achternaam, domein, afdeling, functie, manager, functieprofiel (uit `roletemplates.json`), startdatum, optioneel telefoonnummer.
Stappen: UPN/mail genereren en controleren op conflicten → account aanmaken met tijdelijk wachtwoord → attributen en manager → groepslidmaatschappen volgens functieprofiel (licenties via groepen) → wachten tot mailbox bestaat → distributielijsten/gedeelde mailboxen → Teams → samenvatting met inloggegevens (wachtwoord alleen eenmalig tonen, nooit loggen).

### 7.2 Offboarding
Invoer: gebruiker, manager/overnemer, opties.
Stappen: **snapshot** van huidige groepen, licenties, rollen, mailboxrechten (export naar `data/`) → aanmelden blokkeren → sessies intrekken → wachtwoord resetten → MFA-methodes verwijderen (optioneel) → mailbox omzetten naar gedeeld + toegang voor overnemer → automatisch antwoord / doorsturen (optioneel) → OneDrive-toegang voor overnemer → uit groepen halen → licenties verwijderen → Intune-devices retire/wipe (optioneel, `destructive`) → offboardingrapport (HTML/PDF).

## 8. Kwaliteit

- PSScriptAnalyzer zonder warnings, comment-based help op elke publieke functie, approved verbs.
- Pester-tests voor Core (manifest-loader, runner, logging) en de findings-engine (met gemockte Graph-responses).
- README met installatie, eerste tenant toevoegen, nieuwe actie maken (inclusief template), en architectuuruitleg.
- `Start-JorShell.ps1` controleert vereiste modules en biedt installatie aan.

## 9. Fasering

| Fase | Inhoud | Klaar als… |
|---|---|---|
| **0** | Lees deze prompt, stel mij max. 5 verduidelijkende vragen, bevestig de stack en geef een concreet plan. **Nog geen code.** | Ik ga akkoord met het plan |
| **1** | Repo-structuur, `JorShell.Core` (config, logging, audit), Pode-server, frontend-skelet met layout en dummy-data, `Start-JorShell.ps1` | App start lokaal en toont de lege UI |
| **2** | Tenantprofielen, verbindingslaag, `New-JorShellTenantApp.ps1`, tenant-switcher in UI | Ik kan een testtenant toevoegen en verbinden |
| **3** | Manifest-loader, runner met live log (SSE), parameterformulieren, resultaattabel + export, run-historie, Ctrl+K. Plus 5 read-acties (users, groepen, licenties, mailboxen, devices) | Ik kan acties draaien en resultaat exporteren |
| **4** | Veiligheidsflow (WhatIf-preview, bevestiging, risicobadges), audit log-viewer | Wijzigende test-actie werkt veilig |
| **5** | Assessment: findings-engine, collectors uit §6.2, HTML/JSON/Excel-rapport, vergelijking | Volledig rapport van een testtenant |
| **6** | On- en offboarding-workflows incl. hybride pad en `roletemplates.json` | Beide workflows werken met WhatIf en echt in testtenant |
| **7** | Afronding: tests, README, actie-template, opschonen | Klaar voor dagelijks gebruik |

Regels per fase:
- Stop na elke fase. Geef: wat is gebouwd, welke bestanden, hoe test ik het, openstaande punten.
- Wijzig geen werkende onderdelen van eerdere fases zonder het te melden.
- Test tegen een **testtenant**; ga er nooit van uit dat je in productie werkt.

---

**Begin nu met fase 0.**
