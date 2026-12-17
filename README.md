# JorShell

Lokale webapp die een bibliotheek van PowerShell-scripts ontsluit voor het beheer van
Microsoft 365, Entra ID, Intune, Exchange Online en on-prem AD over meerdere tenants.

- **Acties per tenant**: kies een tenant, een actie en de parameters; volg de run live en
  exporteer het resultaat naar CSV, Excel of JSON.
- **Veilig wijzigen**: wijzigende acties maken altijd eerst een WhatIf-preview; JorShell voert
  daarna precies die preview uit. Alles komt in een auditlog.
- **Tenant-assessment**: doorlichting met score, top-10 risico's en rapport in HTML, Excel en JSON.
- **On- en offboarding**: herhaalbare workflows, ook voor hybride tenants, met functieprofielen.

Alles draait op je eigen computer: de server luistert alleen op `127.0.0.1`, er is geen
telemetrie en JorShell praat alleen met Microsoft-API's, en met GitHub om updates op te halen.

## Installeren

Nodig: Windows 10 of 11. Node.js en Git zijn niet nodig.

1. Download **JorShell-Setup.cmd**:
   <https://github.com/Fluwsjs/jorshell-release/releases/latest/download/JorShell-Setup.cmd>
2. Dubbelklik erop. Toont Windows een *Beveiligingswaarschuwing*, kies dan **Uitvoeren**.

Staat PowerShell 7 er nog niet op, dan biedt het bestand aan om het met winget te installeren
(daarvoor vraagt Windows om beheerdersrechten). Daarna installeert het JorShell en start het.

Liever zonder het .cmd-bestand? Download `Install-JorShell.ps1` van dezelfde releasepagina en voer
het uit met:

```powershell
pwsh -NoProfile -File "$HOME\Downloads\Install-JorShell.ps1" -Start
```

Het installatiescript controleert de handtekening en de SHA-256 van de release en installeert
JorShell voor jouw account in `%LOCALAPPDATA%\JorShell`. Je hebt geen beheerdersrechten nodig.
JorShell komt in het Startmenu en op het bureaublad en opent in een eigen venster. Sluit je het
venster, dan stopt JorShell. Tijdens het starten zie je een laadscherm met de stap waar JorShell
mee bezig is.

### Bijwerken

JorShell kijkt bij het starten, en daarna elk uur, of er een nieuwe versie is. Is die er, dan
staat rechtsboven *Versie x beschikbaar*. Klik op **Bijwerken** en daarna op **Nu herstarten**.
Je instellingen en gegevens blijven staan.

Terug naar de vorige versie:

```powershell
& "$env:LOCALAPPDATA\JorShell\JorShell.ps1" -Rollback
```

### Verwijderen

Sluit JorShell, verwijder `%LOCALAPPDATA%\JorShell` en de snelkoppelingen in het Startmenu en op
het bureaublad.

## Hoe het werkt

### 1. Tenant toevoegen

Ga naar **Tenants**, dan **Toevoegen**, dan **Aanmelden**. Meld je aan met het beheerdersaccount
van de klant (inclusief MFA). JorShell vult tenant-ID, naam en domeinen zelf in; je kiest een
kleur en klikt op **Tenant toevoegen**. Begin altijd met een testtenant.

- Er volgen twee aanmeldingen: Microsoft Graph en Exchange Online (die laatste kun je uitvinken).
- De aanmelding blijft alleen in het geheugen, nooit op schijf. Na afsluiten meld je opnieuw aan.
- Wat je mag, volgt je rollen in de tenant.

Werkt de klant liever met app-registraties, dan kan dat ook via
`setup\New-JorShellTenantApp.ps1`.

### 2. Een actie uitvoeren

Kies een tenant, een actie (links, of zoek met `Ctrl+K`), vul de parameters in en klik op
**Uitvoeren**. In **Log** zie je live wat de actie doet, in **Resultaat** de tabel. Exporteer naar
CSV, Excel of JSON. Elke run draait in een eigen PowerShell-proces en komt in het auditlog.

### 3. Wijzigen: eerst een preview

Acties die iets wijzigen lopen altijd in drie stappen:

1. **Preview maken.** De actie draait met leesrechten en laat per object zien wat er zou gebeuren.
2. **Controleren en bevestigen.** Bij een destructieve actie typ je de naam van de tenant over.
3. **Uitvoeren.** Alleen wat in de preview stond wordt uitgevoerd.

De server dwingt dit af: een uitvoering heeft een preview met dezelfde parameters nodig die
hooguit 30 minuten oud is, en elke preview kan maar één keer worden uitgevoerd.

### Architectuur in het kort

```
browser (React)  ──>  lokale server (127.0.0.1)  ──>  per run een eigen pwsh-proces  ──>  Graph / Exchange / AD
```

De logica zit in PowerShell-modules (`JorShell.Core`) die ook zonder webapp werken; de webapp is
een schil eromheen. Runs, rapporten en het auditlog staan als JSON in de map `data`.

## Ontwikkelen

Vanuit de repository, met PowerShell 7.4+ en Node.js 20.19+ of 22.12+:

```powershell
.\Start-JorShell.ps1
```

Het script controleert de modules, bouwt de frontend en opent JorShell op `http://127.0.0.1:8765`.

### Tests

```powershell
.\tests\Invoke-JorQualityCheck.ps1
```

PSScriptAnalyzer en alle Pester-tests. Daar horen ook de vangnettests bij:

- de API-contracten van alle routes (`tests/contracts/api.json`);
- de consolecommando's (`tests/contracts/console-commands.json`);
- het protocol met het runproces (`tests/contracts/runner.json`);
- de bestanden van 0.26 (`tests/fixtures/0.26`).

Verandert een contract bewust, zet dan `$env:JORSHELL_UPDATE_CONTRACTS = '1'`, draai de test
opnieuw en bekijk de diff.

In `frontend/`:

```powershell
npm run lint; npm run format:check; npm run typecheck; npm test
npm run build; npm run e2e
```

`npm run e2e` draait de kernflows in Edge tegen de echte server, op een verse testomgeving in
`tests/out/e2e`. Het gebruikt de gebouwde `dist`, dus bouw eerst.

De opstarttijd meet je met `.\tests\Measure-JorStartup.ps1`.

### Kanalen en releasen

Zie [docs/adr/0001-releasekanalen.md](docs/adr/0001-releasekanalen.md).

- **Let op:** een push naar `main` met een nieuwe `ModuleVersion` (in
  `src/JorShell.Core/JorShell.Core.psd1`) maakt een **bètaversie** (GitHub-prerelease). Alleen
  installaties op het kanaal Bèta krijgen die.
- Een nieuwe versie op `stable` wordt een stabiele release. Dat is voor hotfixes; pas ze daarna
  ook toe op `main` (cherry-pick).
- Promoveren van bèta naar stabiel bouwt niets opnieuw:
  `gh release edit v<versie> --prerelease=false --latest`.
- Versies zijn uniek over beide kanalen. De bètalijn loopt een minor voor, bijvoorbeeld stabiel
  0.26.x en bèta 0.27.x.
- Feature flags (nieuwe werkruimtes) volgen het kanaal: een ontwikkelcheckout telt als bèta. Per
  flag kun je dat overschrijven in `config/jorshell.json`, bijvoorbeeld
  `{ "features": { "naam": true } }`. Zie [docs/adr/0003-feature-flags.md](docs/adr/0003-feature-flags.md).

### Tools en manifest v2

Een tool (Toolbox) is een actie met `"kind": "tool"`, die zonder tenant werkt. Een voorbeeld:

```json
{ "kind": "tool", "product": "Toolbox", "category": "Netwerk", "target": ["network"],
  "network": { "destinations": "target" }, "output": { "type": "checks" },
  "parameters": [{ "name": "Target", "type": "host", "label": "Doel", "required": true }] }
```

- Een tool draait als pseudo-tenant `_local` (Deze computer), alleen met flag `toolbox`.
- Gebruik voor elke verbinding eerst `Assert-JorToolDestination`.
- Geef resultaten terug met `New-JorCheckResult`.
- Een tool mag `Invoke-WebRequest`, `Start-Process` en dergelijke niet zelf aanroepen.

Zie [ADR 0004](docs/adr/0004-manifest-v2.md) en, voor tools met adminrechten,
[ADR 0005](docs/adr/0005-elevation.md).
