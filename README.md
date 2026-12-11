# JorShell

Lokale webapp die een bibliotheek van PowerShell-scripts ontsluit voor het beheer van
Microsoft 365, Entra ID, Intune, Exchange Online en on-prem AD over meerdere tenants.

- **Acties per tenant**: kies een tenant, een actie en de parameters; volg de run live en
  exporteer het resultaat naar CSV, Excel of JSON.
- **Veilig wijzigen**: wijzigende acties maken altijd eerst een WhatIf-preview; JorShell voert
  daarna precies die preview uit. Alles komt in een auditlog.
- **Tenant-assessment**: doorlichting met score, top-10 risico's, rapport in HTML, Excel en JSON
  en vergelijking met de vorige keer.
- **On- en offboarding**: herhaalbare workflows, ook voor hybride tenants, met functieprofielen.
- **Uitbreidbaar**: een nieuwe actie is een map met een manifest en een script
  (`New-JorAction` maakt hem voor je aan). De logica zit in PowerShell-modules die ook zonder
  webapp werken.

Versie 0.12.1, met 35 acties. Alles draait op je eigen computer: de server luistert alleen op `127.0.0.1`, er is
geen telemetrie en JorShell praat alleen met Microsoft-API's, en met GitHub om updates op te halen.

**Inhoud:** [Installeren voor collega's](#installeren-en-bijwerken) · [Vanuit de repository](#installatie-en-starten) ·
[Een release uitbrengen](#een-release-uitbrengen) ·
[Eerste tenant](#eerste-tenant-toevoegen) · [Acties](#acties-uitvoeren) ·
[Een actie toevoegen](#een-actie-toevoegen) · [Assessment](#tenant-assessment) ·
[On- en offboarding](#on--en-offboarding) · [Onderhoud](#onderhoud) ·
[Architectuur](#architectuur) · [Beveiliging](#beveiliging-van-de-lokale-server)

## Installeren en bijwerken

Voor wie JorShell gebruikt, niet ontwikkelt. Nodig: Windows 10 of 11. Node.js en Git zijn niet nodig.

1. Download **JorShell-Setup.cmd**:
   <https://github.com/Fluwsjs/jorshell-release/releases/latest/download/JorShell-Setup.cmd>
2. Dubbelklik erop. Toont Windows *Beveiligingswaarschuwing*, kies dan **Uitvoeren**.

Staat PowerShell 7 er nog niet op, dan biedt het bestand aan om het met winget te installeren;
daarvoor vraagt Windows om beheerdersrechten. Daarna haalt het `Install-JorShell.ps1` van de
nieuwste release op en start JorShell in een eigen venster.

Liever zonder het .cmd-bestand? Download `Install-JorShell.ps1` van dezelfde releasepagina en voer
het uit met `pwsh -NoProfile -File "$HOME\Downloads\Install-JorShell.ps1" -Start`.

Het installatiescript controleert de handtekening van de release en de SHA-256 van het pakket. Daarna
installeert het JorShell voor jouw account in `%LOCALAPPDATA%\JorShell`, met de geteste
versies van de modules uit `config/modules.json`. JorShell komt in het Startmenu en op het bureaublad. Je hebt geen
beheerdersrechten nodig.

Vanuit het Startmenu of het bureaublad opent JorShell in een eigen venster (Microsoft Edge in app-modus, met een
eigen profiel in `data\browser` waarin niet wordt aangemeld of gesynchroniseerd), zonder
consolevenster. Sluit je het venster, dan stopt JorShell. Lukt het starten niet, dan zie je een
melding; de volledige fout staat in `data\logs\start-error.txt`. Zonder Edge of Chrome opent je
standaardbrowser en blijft JorShell draaien tot je afmeldt.

| Map in `%LOCALAPPDATA%\JorShell` | Inhoud |
|---|---|
| `app\<versie>` | het programma; de huidige en de vorige versie |
| `config` | jouw instellingen, tenants en functieprofielen |
| `data` | auditlog, runs, rapporten en pakketten |

**Bijwerken.** JorShell kijkt bij het starten, en daarna elk uur, of er een nieuwe release is.
Niet wachten? Kies **Controleren op updates** in het menu onder je naam rechtsboven. Is er een
nieuwe versie, dan staat rechtsboven *Versie x beschikbaar*, met wat er nieuw is.

1. Klik op **Bijwerken**. JorShell downloadt de nieuwe versie en controleert handtekening en
   SHA-256. De nieuwe versie komt naast de huidige; `config` en `data` blijven staan.
2. Klik op **Nu herstarten**. De open tab gaat daarna gewoon verder; je meldt je alleen opnieuw
   aan bij je tenants.

Bijwerken kan niet zolang er een run loopt. Elke update komt in het auditlog
(`jorshell.update.install`).

**Terug naar de vorige versie:**

```powershell
& "$env:LOCALAPPDATA\JorShell\JorShell.ps1" -Rollback
```

**Verwijderen:** sluit JorShell, verwijder `%LOCALAPPDATA%\JorShell` en de snelkoppelingen in het
Startmenu en op het bureaublad.

## Een release uitbrengen

Collega's krijgen alleen versies die GitHub Actions heeft getest, gebouwd en ondertekend.

**Eenmalig instellen**

1. Maak een repository op GitHub en push deze branch naar `main`.
2. Maak de ondertekeningssleutel:

   ```powershell
   .\build\New-JorReleaseKey.ps1
   ```

   - De publieke sleutel komt in `config/release-key.json`. Commit en push dat bestand.
   - De privésleutel komt alleen op het klembord. Zet hem in GitHub onder *Settings > Secrets and
     variables > Actions* als secret `JORSHELL_RELEASE_KEY`.
   - Met de GitHub CLI en `-Repository eigenaar/repo` zet het script de secret zelf.
   - Is SecretManagement ingesteld, dan komt er een reservekopie in je vault.

   Bewaar de privésleutel goed. Met een nieuwe sleutel accepteren bestaande installaties
   geen updates meer en moeten collega's opnieuw installeren.

**Elke release**

1. Verhoog `ModuleVersion` in `src/JorShell.Core/JorShell.Core.psd1`, bijvoorbeeld naar 0.12.1.
2. Zet onder `## 0.12.1` in `CHANGELOG.md` wat er nieuw is. Collega's zien die tekst voordat ze
   bijwerken.
3. Commit en push naar `main`.

De workflow `.github/workflows/release.yml` doet dan het volgende:

1. Hij draait alle tests en PSScriptAnalyzer, en bouwt de frontend.
2. Bestaat er nog geen release `v0.12.1`, dan maakt hij de zip met `build/New-JorShellRelease.ps1`,
   ondertekent het manifest en publiceert de release.

Faalt een test, dan komt er geen release. Een push zonder nieuwe versie test alleen.

In een release zit alleen wat in `build/JorShell.Release.psm1` staat. Tenants, `config/jorshell.json`,
`data` en de tests gaan nooit mee; een test controleert dat. Om lokaal te bekijken wat erin zou
zitten:

```powershell
.\build\New-JorShellRelease.ps1 -OutputPath .\out -Repository eigenaar/repo -Unsigned
```

Een release zonder handtekening installeert JorShell niet.

**Veiligheid.** De repository is openbaar: er staan geen tenants, geheimen of certificaten in.
Iedereen met schrijfrechten op `main` kan code bij je collega's laten landen, en die code draait
met hun beheerrechten. Zet daarom op `main` een branchbeveiliging aan (pull request verplicht,
de testjob moet slagen). Geef alleen jezelf schrijfrechten.

## Installatie en starten

Voor wie JorShell ontwikkelt, vanuit de repository. Nodig:

| Onderdeel | Waarvoor |
|---|---|
| PowerShell 7.4 of nieuwer | JorShell zelf (`winget install Microsoft.PowerShell`) |
| Node.js 20.19+ of 22.12+ (LTS) | alleen om de frontend te bouwen (`winget install OpenJS.NodeJS.LTS`) |
| Pode 2.14+ | de webserver (vereist) |
| Microsoft.Graph.Authentication, ExchangeOnlineManagement | verbinden met Graph en Exchange Online |
| ImportExcel | export en rapporten in Excel |
| Microsoft.PowerShell.SecretManagement | on-prem AD-credentials bij hybride tenants |
| RSAT ActiveDirectory | alleen bij hybride tenants (Windows-onderdeel, niet uit de Gallery) |

Haal de map op (bijvoorbeeld naar `C:\JorShell`) en start:

```powershell
.\Start-JorShell.ps1
```

Het script controleert de modules en biedt aan de ontbrekende te installeren (voor jouw account),
bouwt de frontend als dat nodig is, start de server op `http://127.0.0.1:8765` en opent JorShell
in een eigen venster met een eenmalige aanmeldlink. Stoppen: sluit het venster, of `Ctrl+C`.

| Optie | Wat het doet |
|---|---|
| `-NoBrowser` | Geen venster openen; de aanmeldlink staat in de console. |
| `-Build` / `-SkipBuild` | Frontend altijd / nooit opnieuw bouwen. |
| `-InstallMissing` | Ontbrekende modules zonder vragen installeren (CurrentUser). |
| `-Port 9000` | Andere voorkeurspoort; bij bezetting wordt de volgende vrije gekozen. |
| `-Dev` | Alleen de API starten, voor `npm run dev` in `frontend/`. |

**Thema.** Licht, donker of volgend op Windows: de knop rechtsboven wisselt. De gekleurde rand bovenaan heeft de kleur van de actieve tenant, zodat je altijd ziet bij welke klant je werkt. Na het starten opent **Start**: verbinding, laatste assessment, recente runs en veelgebruikte acties van de tenant.

Instellingen staan in `config/jorshell.json`: de poort en hoe lang runs bewaard blijven (zie
[Onderhoud](#onderhoud)). Een repository-versie werk je bij met `git pull` en daarna
`.\Start-JorShell.ps1 -Build`. Die gebruikt de eigen mappen `config/` en `data/`, los van een
installatie in `%LOCALAPPDATA%\JorShell`.

## Het scherm in het kort

- **Start** geeft per tenant de beveiligingsscore, wat niet in orde is, de runs en wijzigingen
  van de laatste 7 dagen en veelgebruikte acties.
- **Alle tenants** (zichtbaar vanaf twee tenants) zet al je klanten naast elkaar; klik op een kaart
  om die tenant te openen.
- De zijbalk is ingedeeld in Overzicht, Werken, Acties per onderdeel, Bibliotheek en Logboek, en
  klap je in met *Zijbalk inklappen*. Thema (licht, donker of volgens Windows) kies je in het menu
  onder je naam rechtsboven.

## Eerste tenant toevoegen

Begin altijd met een testtenant. Er zijn twee manieren om te verbinden; je kiest per tenant.

### Eigen account (standaard)

Geen app-registratie in de tenant van de klant. In JorShell: **Tenants**, dan **Toevoegen**, dan
**Aanmelden** onder "Aanmelden en invullen". Je browser opent de aanmeldpagina van Microsoft. Meld
je aan met het beheerdersaccount van de klant, inclusief MFA.

JorShell leest daarna de tenant-ID, de naam, de domeinen en de directory-synchronisatie uit en vult
het formulier in. Je controleert de gegevens, kiest een kleur en klikt op **Tenant toevoegen**. Je
blijft aangemeld, dus je kunt meteen **Test verbinding** doen.

- Woont je account in een andere tenant, zoals een partner- of gastaccount? Vul dan eerst het
  domein van de klant in, bijvoorbeeld `klant.nl`.
- Staat de tenant al in JorShell, dan wordt er geen tweede profiel gemaakt; je bent dan bij het
  bestaande profiel aangemeld.
- Je kunt het formulier ook zelf invullen en later aanmelden: **Aanmelden** staat in de bovenbalk
  en bij de tenant.
- Het beheerdersaccount in het profiel wordt voorgesteld bij het aanmelden. JorShell waarschuwt als
  je met een ander account aanmeldt.

- Er volgen twee aanmeldingen kort na elkaar: Microsoft Graph en Exchange Online. De tweede gaat
  meestal vanzelf. Exchange Online kun je uitvinken.
- JorShell controleert dat je in de juiste tenant bent aangemeld en voor beide diensten met
  hetzelfde account.
- De aanmelding blijft alleen in het geheugen van de server, nooit op schijf. Na het afsluiten
  meld je opnieuw aan.
- Elke bewerking draait in een eigen PowerShell-proces. Dat proces krijgt een kortlevend
  toegangstoken via stdin.
- Wat je mag, volgt je rollen in de tenant. Activeer een rol via PIM? Klik dan op **Opnieuw**.

De eerste keer vraagt Microsoft toestemming voor de leesrechten van *Microsoft Graph Command Line
Tools*. Zonder rechten om die toestemming te geven moet een Global Administrator dat eenmalig doen.

### App-registratie (optioneel)

Kies dit als de klant met app-registraties wil werken. Het setupscript maakt per tenant twee
app-registraties:

- **JorShell-Reader**: alleen lezen, plus de rol Global Reader.
- **JorShell-Operator**: wijzigen, plus Exchange Recipient Administrator.

Elk heeft een eigen certificaat in `Cert:\CurrentUser\My`, met een private key die niet
exporteerbaar is. De rechten staan in `config/app-permissions.json`. Toon eerst het plan:

```powershell
.\setup\New-JorShellTenantApp.ps1 -TenantId contosotest.onmicrosoft.com -Id contoso-test -WhatIf
```

Voer het daarna uit zonder `-WhatIf`. Je meldt je aan als beheerder en het script vraagt of het de
juiste tenant is. Daarna maakt het de certificaten, apps, admin consent en directoryrollen aan en
schrijft het profiel (met **App-registratie**) naar `config/tenants.json`. Dat bestand staat niet
in git en bevat alleen id's, accounts en thumbprints. Het script kun je opnieuw draaien:

- zonder extra opties herstelt het de rechten;
- met `-RenewCertificate` vernieuwt het de certificaten;
- met `-RemoveExtra` trekt het rechten in die niet in de config staan;
- met `-ReaderOnly` maakt het alleen de leesapp aan.

### Testen en de console

In JorShell: **Tenants**, dan (na het aanmelden) **Test verbinding**. In de console werkt hetzelfde
zonder de webapp. Een tenant toevoegen door eerst aan te melden:

```powershell
Import-Module .\src\JorShell.Core\JorShell.Core.psd1
$found = Find-JorTenant        # of: Find-JorTenant -Domain klant.nl
Add-JorTenant -InputObject @{ id = 'klant-a'; displayName = $found.displayName; tenantId = $found.tenantId; primaryDomain = $found.primaryDomain; initialDomain = $found.initialDomain; signInAccount = $found.account; accentColor = '#22C55E' }
```

Bij een tenant met eigen account opent `Connect-JorTenant` de aanmelding in je browser:

```powershell
Test-JorTenantConnection -Tenant contoso-test
$ctx = Connect-JorTenant -Tenant contoso-test -Service Graph
Invoke-JorGraph -JorContext $ctx -Uri 'organization'
Disconnect-JorTenant -JorContext $ctx
```

In **Tenants** kun je een profiel ook bewerken, bijvoorbeeld de kleur, de manier van verbinden of
de hybride instellingen. Wijzig je het tenant-ID of de manier van verbinden, dan vervalt de
aanmelding.

## Acties uitvoeren

Kies een tenant, een actie (links, of zoek met `Ctrl+K`), vul de parameters in en klik op
**Uitvoeren**. Onderin zie je in **Log** live wat de actie doet en in **Resultaat** de tabel: sorteren,
filteren en kolommen kiezen (je keuze wordt per actie onthouden). **Stoppen** breekt een lopende run
af. Elke run draait in een eigen PowerShell-proces met een tijdslimiet uit het manifest.

**Gebruikers en groepen kiezen.** Typ in een groeps- of gebruikersveld minstens twee letters. JorShell
zoekt dan live in de actieve tenant op naam, e-mailadres of UPN en toont maximaal 15 treffers:

- Kies met de muis, of met de pijltjes en Enter.
- Een groep komt als label in het veld; JorShell gebruikt het object-ID, zodat er nooit twee groepen met
  dezelfde naam door elkaar lopen.
- Bij een lijst met gebruikers komt elke keuze als nieuwe regel in de lijst. Je kunt ook UPN's
  plakken.
- Groepen waarvan JorShell de leden niet kan wijzigen staan grijs, met de reden erbij:
  dynamische groepen, groepen uit on-prem AD en distributielijsten.

Zoeken gebruikt je leesaanmelding (of JorShell-Reader), wijzigt niets en komt niet in het auditlog.
Zonder aanmelding zegt het veld dat je eerst moet aanmelden; zelf typen blijft altijd mogelijk.

- **CSV**, **Excel** en **JSON** exporteren altijd alle rijen en kolommen, ook als je in de tabel
  filtert. CSV gebruikt `;` en Nederlandse getallen zodat Excel het direct goed opent. Tekst die met
  `=`, `+`, `-` of `@` begint wordt nooit als formule uitgevoerd. Het Excel-bestand heeft een tweede
  blad **Run** met tenant, actie, parameters en tijdstip.
- **Run-historie** toont de runs van de actieve tenant, uit de webapp en uit de console.
  **Opnieuw** opent het formulier met dezelfde parameters. Elke run, en elke export, krijgt een
  record in het auditlog.
- Runs staan in `data/<tenant>/runs/<run-id>/` (`run.json`, `events.jsonl`, `result.json`). Stopt
  JorShell tijdens een run, dan staat die run na de volgende start op **onderbroken**.

### Meegeleverde acties

*Lezen* wijzigt niets. *Wijzigen* en *Destructief* lopen altijd via een WhatIf-preview (zie hieronder).
Bij *Destructief* typ je ook de naam van de tenant over. Probeer elke actie eerst in een testtenant.

| Onderdeel | Lezen | Wijzigen | Destructief |
|---|---|---|---|
| **Gebruikers** | Gebruikers, MFA-methodes, Verwijderde gebruikers | Aanmelden blokkeren of toestaan, Sessies intrekken, Wachtwoord resetten, Gebruikersgegevens wijzigen, Verwijderde gebruikers terugzetten | Gebruikers verwijderen, MFA-methodes verwijderen |
| **Groepen** | Groepen, Groepsleden | Leden toevoegen aan groep, Leden verwijderen uit groep | |
| **Licenties** | Licenties | Licentie toewijzen of verwijderen | |
| **Exchange** | Mailboxen, Mailboxrechten, Inboxregels, Message trace | Mailboxrechten toevoegen of verwijderen, Automatisch antwoord, Doorsturen instellen, Mailbox omzetten | |
| **Intune** | Apparaten, Apps, Win32-pakket bouwen | Apparaat synchroniseren of herstarten, Win32-app publiceren | Apparaat buiten gebruik stellen of wissen |
| **Assessment en workflows** | Tenant-assessment | Onboarding, Onboarding afronden | Offboarding |

Wat de acties altijd doen:

- **Je eigen account** wordt overgeslagen bij blokkeren, wachtwoord resetten, MFA verwijderen en
  gebruikers verwijderen.
- **Accounts uit on-prem AD** worden overgeslagen waar de waarde uit AD komt (aanmelden,
  wachtwoord, afdeling en functie). Alleen de gebruikslocatie kan voor zo'n account in Entra ID.
- **Wat al zo is**, wordt overgeslagen en komt niet in de preview.
- **Een nieuw wachtwoord** verschijnt één keer onder *Inloggegevens tonen*, net als bij de
  onboarding. Het staat nergens in het log, het resultaat of het auditlog.
- **Licenties toewijzen** stopt vóór de eerste wijziging als er te weinig vrij zijn, en slaat
  gebruikers zonder gebruikslocatie over. Een licentie die via een groep komt, haalt de actie niet
  weg.
- **Inboxregels** markeert regels die extern doorsturen, mail verwijderen of verbergen (RSS
  Feeds, Gespreksgeschiedenis, Archief) of een naam zonder letters hebben. Dat zijn typische tekens
  van een gehackte mailbox.
- **Apparaten** zoek je op naam, Intune-ID of Entra-apparaat-ID. Heeft een naam meer dan één
  apparaat, dan slaat de actie hem over; gebruik dan het ID.

Gedeelde hulpfuncties van de acties staan in `actions/_shared/ActionHelpers.ps1`.

### Wijzigende acties: eerst een preview

Acties met risico **Wijzigen** of **Destructief** lopen altijd in drie stappen:

1. **WhatIf-preview maken.** De actie draait met de leesrechten en wijzigt niets. Op het tabblad
   **Wijzigingen** zie je per object wat er zou gebeuren (status *Gepland*).
2. **Controleren en bevestigen.** Rechts staat hoeveel wijzigingen gepland zijn. Bij een
   destructieve actie typ je de naam van de tenant over, anders blijft de knop uit.
3. **Uitvoeren.** Alleen de wijzigingen uit de preview worden uitgevoerd; wat er sinds de preview
   bij is gekomen wordt overgeslagen (*Overgeslagen: stond niet in de preview*).

De server dwingt dit af, niet alleen de knoppen:

- een uitvoering heeft een geslaagde preview van dezelfde actie, met precies dezelfde parameters
  en hooguit 30 minuten oud, nodig;
- een preview kan één keer worden uitgevoerd;
- zonder geplande wijzigingen valt er niets uit te voeren;
- elke weigering komt in het auditlog als **Geweigerd**.

Wijzig je de parameters na de preview, of is hij te oud, dan vraagt JorShell om een nieuwe.

**Wijzigrechten.** Met je eigen account meld je je standaard aan met leesrechten. Voor uitvoeren
toont JorShell **Wijzigrechten aanvragen**. Je meldt je dan opnieuw aan, en Microsoft vraagt
toestemming voor alleen de Graph-rechten van die actie (bijvoorbeeld
`GroupMember.ReadWrite.All`). Je blijft gebonden aan je rollen in de tenant. Bij app-registraties
gebruikt het uitvoeren JorShell-Operator. Zonder die app kun je alleen een preview maken.

### Auditlog

**Auditlog** (links onder Overzicht) toont alle records, het nieuwste eerst:

- elke run, preview, uitvoering en weigering;
- beheeracties zoals tenantprofielen, aanmelden en exporteren.

Je filtert op tenant, periode, soort (lezen, preview, wijziging, beheer), resultaat en zoektekst.
Klik op een regel voor de details: parameters (zonder geheimen), run-id, de preview waarop een
uitvoering gebaseerd was, en het aantal wijzigingen. De bestanden staan in
`data/audit/audit-<jaar-maand>.jsonl`. In de console:

```powershell
Get-JorAuditEntry -Tenant contoso-test -Kind Change, Preview -Last 20
Get-JorAuditEntry -Result Blocked -From (Get-Date).AddDays(-7)
```

### In de console

```powershell
Import-Module .\src\JorShell.Core\JorShell.Core.psd1
Get-JorAction | Format-Table Id, Name, Risk
$run = Invoke-JorAction -Tenant contoso-test -Action entra.users.list -Parameters @{ UserType = 'Member' }
$run.Rows | Format-Table
Get-JorRun -Tenant contoso-test -First 10
Export-JorRunResult -Tenant contoso-test -RunId $run.RunId -Format Excel -Path .\export
```

Bij een tenant met eigen account meld je eerst aan (`Connect-JorTenant`), anders vraagt de actie
erom.

Zoeken zoals de keuzelijsten doen, kan ook in de console. Bij een tenant met eigen account meld je
dan eerst aan met `Connect-JorTenantSession`:

```powershell
Find-JorDirectoryObject -Tenant contoso-test -Kind Group -Query sales | Format-Table displayName, tags, reason
```

Een wijzigende actie volgt in de console de standaard van PowerShell:

```powershell
# Preview: wijzigt niets en laat per object "What if: ..." zien.
$preview = Invoke-JorAction -Tenant contoso-test -Action entra.groups.members.add -Parameters @{ Group = 'Sales'; Users = "jan@contoso.nl" } -WhatIf
$preview.ChangeList | Format-Table

# Uitvoeren van precies die preview (zelfde parameters, binnen 30 minuten). Zonder -Confirm:$false vraagt PowerShell om bevestiging.
Invoke-JorAction -Tenant contoso-test -Action entra.groups.members.add -Parameters @{ Group = 'Sales'; Users = "jan@contoso.nl" } -PreviewRunId $preview.runId
```

Zonder `-PreviewRunId` voert de console uit na de bevestigingsvraag van PowerShell (`ConfirmImpact
High`), zonder preview. Ook dat komt in het auditlog.

## Een actie toevoegen

Een actie is een map in `actions/` met `action.json` en `action.ps1`. JorShell laadt ze bij de start;
een ongeldig manifest wordt overgeslagen en gemeld (in de console en bovenin **Alle acties**). Je
hoeft nergens UI-code voor aan te passen: het formulier volgt uit het manifest.

### Vanuit de template

`New-JorAction` maakt een nieuwe map vanuit `actions/_template` en controleert hem meteen met
dezelfde loader als de webapp:

```powershell
Import-Module .\src\JorShell.Core\JorShell.Core.psd1
# Leesactie: voorbeeldscript dat gebruikers opvraagt
New-JorAction -Id entra.users.stale -Name 'Inactieve gebruikers' -Description 'Gebruikers zonder aanmelding in de afgelopen X dagen.' -Product 'Entra ID' -Category Inventarisatie
# Wijzigende actie: voorbeeldscript met Invoke-JorChange en WhatIf
New-JorAction -Id entra.users.department -Name 'Afdeling instellen' -Description 'Zet de afdeling van gebruikers.' -Product 'Entra ID' -Category Gebruikers -Risk change
```

Pas daarna de parameters in `action.json`, de Graph-rechten in `graphScopes` en het script aan, en
herstart JorShell. De template-scripts (`actions/_template/read.ps1` en `change.ps1`) leggen in
hun commentaar uit hoe een actie werkt. Probeer een nieuwe actie altijd eerst in een testtenant.

### Het manifest

```json
{
  "id": "entra.groups.list",
  "name": "Groepen",
  "description": "Korte uitleg voor in de lijst.",
  "product": "Entra ID",
  "category": "Inventarisatie",
  "risk": "read",
  "supportsWhatIf": false,
  "services": ["Graph"],
  "graphScopes": ["Group.Read.All"],
  "timeoutMinutes": 30,
  "parameters": [
    { "name": "Search", "type": "string", "label": "Naam begint met", "help": "Leeg = alles." },
    { "name": "Top", "type": "int", "label": "Maximaal", "default": 100, "min": 1, "max": 5000 },
    { "name": "Kind", "type": "choice", "label": "Soort", "default": "All",
      "choices": [{ "value": "All", "label": "Alle" }, { "value": "Security", "label": "Beveiliging" }] }
  ],
  "output": { "type": "table", "defaultColumns": ["DisplayName", "Mail"] }
}
```

- `product`: Entra ID, Exchange, Teams, SharePoint, Intune, AD, Assessment of Workflows.
- `risk`: `read`, `change` of `destructive`. Bij `change` en `destructive` horen
  `"supportsWhatIf": true` en `[CmdletBinding(SupportsShouldProcess)]` in het script.
- `services`: Graph, Exchange, Teams en/of AD; JorShell verbindt die voor je.
- `optionalServices` (alleen bij `read`): diensten die JorShell verbindt als dat lukt. Op dit
  moment alleen `Exchange`. Lukt het niet, dan draait de actie zonder die dienst.
- Parametertypes: `string`, `int`, `bool`, `choice`, `multiline`, `user-picker`, `group-picker` en
  `user-list`.
  - `user-picker` en `group-picker` zoeken live in de tenant. Het script krijgt de UPN van de
    gebruiker of het object-ID van de groep; zelf getypte tekst komt ongewijzigd door.
  - `user-list` is een `multiline` met een gebruikerszoeker erboven: één UPN per regel.
  - `"filter": "members-editable"` bij een `group-picker` maakt groepen grijs waarvan JorShell de
    leden niet kan wijzigen.

Het script krijgt `-JorContext` plus de parameters. Gebruik `Invoke-JorGraph -JorContext $JorContext`
(of `Invoke-JorGraphBatch`) en `Write-JorLog` voor de live log. Geef objecten terug: die worden de
tabel. Het script draait afgeschermd en ziet alleen de publieke JorShell-functies.

Een actie die wijzigt zet elke wijziging in `Invoke-JorChange`:

```powershell
$change = Invoke-JorChange -JorContext $JorContext -Cmdlet $PSCmdlet -Target $user.userPrincipalName `
    -Operation "Toevoegen aan groep '$($group.displayName)'" -PassThru -ScriptBlock {
    Invoke-JorGraph -JorContext $JorContext -Method POST -Uri "groups/$($group.id)/members/`$ref" -Body @{ ... }
}
[pscustomobject]@{ User = $user.userPrincipalName; Result = $change.Label }
```

- In de preview voert `Invoke-JorChange` het scriptblok niet uit, maar noteert het de wijziging
  als *Gepland*.
- Bij het uitvoeren voert het alleen wijzigingen uit waarvan de combinatie `Operation` + `Target`
  in de preview stond. Houd die twee dus gelijk tussen preview en uitvoeren.
- `Invoke-JorGraph` weigert schrijfverzoeken (`POST`, `PATCH`, `PUT`, `DELETE`) in een preview en
  buiten `Invoke-JorChange`. Lezen mag altijd.
- Een fout in het scriptblok stopt de actie. Wat al was uitgevoerd, staat in het log en in de
  audit.
- Zet de Graph-rechten van de actie in `graphScopes`. Ze moeten in de Operator-lijst van
  `config/app-permissions.json` staan.

## Tenant-assessment

Het assessment controleert een tenant op veelvoorkomende risico's en maakt een rapport. Het leest
alleen: het verbindt met de Reader-rol, dus `Invoke-JorGraph` weigert elke schrijfopdracht.

**In de webapp:** kies in de zijbalk **Assessments** en klik op **Nieuw assessment**. Daarmee open
je de actie *Tenant-assessment* (product Assessment). Kies *Alles* of één onderdeel en voer de actie
uit. Het live log toont elke controle. Daarna staat het assessment bij **Assessments**, met:

- de totaalscore en een score per categorie;
- de vergelijking met het vorige assessment: nieuw, opgelost en nog open;
- de top 10 risico's;
- alle bevindingen, met filters, objecten, aanbeveling en een link naar Microsoft-documentatie;
- het rapport als HTML (één bestand, zonder externe onderdelen), Excel (een tabblad per categorie
  plus samenvatting en vergelijking) en JSON (de bron).

**In de console** (headless, met dezelfde aanmelding, run-historie en audit als in de webapp):

```powershell
Connect-JorTenantSession -Tenant contoso-test        # alleen bij aanmelden met je eigen account
$a = Invoke-JorAssessment -Tenant contoso-test -OutputPath C:\Rapporten
$a.summary.score
$a.findings | Where-Object status -EQ 'Fail' | Format-Table id, severity, title
Get-JorAssessment -Tenant contoso-test               # eerdere assessments, nieuwste eerst
```

Opslag: `data/<tenant>/assessments/<datum_tijd>/` met `assessment.json`, `rapport.html`,
`rapport.xlsx` en `summary.json`. Een bevinding heeft `id`, `category`, `title`, `severity`
(Critical, High, Medium, Low, Info), `status` (Pass, Fail, Warning, NotApplicable, Error),
`detail`, `recommendation`, `affectedObjects`, `affectedCount` en `reference`.

**Score:** elke controle weegt naar ernst (Kritiek 10, Hoog 5, Gemiddeld 3, Laag 1, Info 0). *In
orde* telt volledig, *Aandachtspunt* half en *Niet in orde* niet. *Niet van toepassing* en *Fout*
tellen niet mee.

**Licenties:** een controle die een licentie nodig heeft die de tenant niet heeft (Entra ID P1/P2,
Intune), krijgt *Niet van toepassing* met uitleg. De Exchange-controles hebben Exchange Online
nodig. Bij aanmelden met je eigen account vink je *Ook Exchange Online* aan; zonder Exchange gaat
het assessment door en staan die controles op *Niet van toepassing*.

**Drempels** (aantal dagen inactief, minimale OS-versies, aantal Global Admins en meer) staan in de
code en zijn aan te passen in een optioneel `config/assessment.json`, bijvoorbeeld
`{ "inactiveDays": 60, "deviceStaleDays": 45 }`. De volledige lijst staat in
`Get-JorAssessmentSetting` (src/JorShell.Core/Private/JorAssessment.ps1).

### Een controle toevoegen

Collectors staan in `assessment/collectors/<categorie>.ps1`: identity, conditional-access, apps,
licenses, exchange, intune, sharepoint en other. Hulpfuncties staan in `_shared.ps1`. Een
controle:

```powershell
Invoke-JorCheck -Assessment $Assessment -Id 'ID-11' -Title 'Mijn controle' -Severity Medium -Requires EntraP1 `
    -Recommendation 'Wat te doen.' -Reference 'https://learn.microsoft.com/...' -ScriptBlock {
    $users = (Get-AssessmentUser).Users      # gedeelde gegevens: één keer gelezen per assessment
    @{ Status = 'Warning'; Detail = '3 gevonden.'; AffectedObjects = @('a', 'b', 'c') }
}
```

Een fout in het scriptblok wordt een bevinding met *Fout*; het assessment gaat door. Gebruik
`Get-JorAssessmentData` voor gegevens die meer controles nodig hebben. SPF en DMARC worden via
DNS opgevraagd met de resolver van deze computer (`Resolve-DnsName`); verder praat het
assessment alleen met Microsoft Graph en Exchange Online.

## Gebruiker 360° en aanmeldproblemen

*Gebruiker 360°* in de zijbalk toont alles over één gebruiker op één scherm:

- profiel, manager, account, wachtwoord en synchronisatie met on-prem AD;
- MFA-methodes, licenties, beheerdersrollen en groepen;
- Intune-apparaten met compliance, en het risico volgens Entra ID Protection;
- de interactieve aanmeldingen van de laatste 1 tot 30 dagen, met app, client, locatie, IP-adres
  en apparaat.

Bovenaan staat de **diagnose**. JorShell legt elke mislukte aanmelding uit in gewone taal, met
advies: verkeerd wachtwoord, vergrendeld, verlopen wachtwoord, geblokkeerd door Conditional Access
(met de naam van het beleid), apparaat niet compliant, MFA geweigerd, gast niet aanwezig, en meer.
Normale onderbrekingen, zoals een MFA-vraag, telt het niet als probleem. Het waarschuwt ook voor:

- een uitgeschakeld account;
- geen MFA-methode;
- verouderde protocollen zoals IMAP of ActiveSync;
- een gebruiker op risico;
- veel foute wachtwoorden vanaf veel IP-adressen of landen, wat op een wachtwoordaanval lijkt;
- veel geweigerde MFA-meldingen.

Waar een actie helpt, opent een knop die actie met de gebruiker al ingevuld, zoals Wachtwoord
resetten of Apparaat synchroniseren. Daarnaast staan knoppen voor de acties die je het vaakst
nodig hebt, ook die voor de mailbox.

In elke resultaattabel open je een gebruiker met een klik op zijn UPN.

Het overzicht leest alleen, met de leesrechten van de tenant, in twee Graph-batchaanvragen.
Omdat het iemands aanmeldgeschiedenis toont, komt elk bekeken overzicht in het auditlog
(`jorshell.users.view`). Mag een onderdeel niet, bijvoorbeeld aanmeldlogboeken zonder Entra ID
P1, dan meldt het scherm dat en toont het de rest wel. In de console:

```powershell
(Get-JorUserOverview -Tenant contoso -User anna@contoso.nl).diagnosis | Format-Table severity, title
```

## Intune-pakketten

JorShell maakt zelf Win32-pakketten (`.intunewin`), zonder de Microsoft Win32 Content Prep Tool,
en zet ze als app in Intune. Je levert de installer zelf aan: JorShell downloadt niets.

1. **Bouwen.** Zet de installer met alles wat die nodig heeft in een eigen map. Kies
   *Pakketten → Nieuw pakket* (of de actie *Win32-pakket bouwen*) en vul de map en het
   installatiebestand in. Bij een MSI leest JorShell naam, versie, uitgever en productcode uit het
   bestand en vult het de opdrachten en de detectie zelf in. Bij een .exe of script geef je die zelf
   op, met detectie op een bestand of registersleutel. Het pakket komt in `data/packages/<id>/` en
   is voor elke tenant te gebruiken. Bouwen wijzigt niets in een tenant.
2. **Publiceren.** Kies bij het pakket *Publiceren in <tenant>* (de actie *Win32-app publiceren*).
   De preview toont wat er gebeurt: de app aanmaken en de inhoud uploaden, en de toewijzing
   (vereist, beschikbaar in de Bedrijfsportal of verwijderen) aan een groep, alle gebruikers of alle
   apparaten. Staat dezelfde naam en versie al in Intune, dan wordt alleen de toewijzing gedaan.
   Bestaande toewijzingen blijven staan.
3. **Controleren.** De actie *Apps* toont de apps in Intune met hun toewijzingen.

De inhoud gaat versleuteld (AES-256, zoals de Content Prep Tool) naar de Azure Storage van Intune
(`*.blob.core.windows.net`); naar een ander adres uploadt JorShell niet. Mislukt het uploaden,
dan haalt JorShell de half aangemaakte app weer weg. Publiceren vraagt het Graph-recht
`DeviceManagementApps.ReadWrite.All`. Werk je met app-registraties, draai dan
`setup/New-JorShellTenantApp.ps1` opnieuw om dat recht toe te voegen.

In de console:

```powershell
New-JorIntunePackage -SourceFolder D:\Installers\7-Zip -SetupFile 7z2301-x64.msi
Get-JorIntunePackage | Format-Table id, displayName, version
Remove-JorIntunePackage -Id 7-zip-23.01 -Tenant contoso
```

Het parametertype `package` in een actiemanifest toont een keuzelijst met de pakketten uit de
bibliotheek.

## On- en offboarding

Onder **Workflows** staan drie acties:

| Actie | Wat het doet |
| --- | --- |
| Onboarding nieuwe medewerker | Account met tijdelijk wachtwoord, attributen en manager, groepen (licenties via groepen), Teams, distributielijsten en gedeelde mailboxen uit een functieprofiel. |
| Onboarding afronden | Voor een onboarding waarvan de mailbox nog niet klaar was: doet de Exchange-stappen alsnog. |
| Offboarding medewerker | Snapshot, aanmelden blokkeren, sessies intrekken, wachtwoord resetten, MFA-methodes weg (optioneel), mailbox naar gedeeld voor de overnemer, automatisch antwoord en doorsturen (optioneel), OneDrive delen met de overnemer, uit groepen, licenties weg, Intune-apparaten buiten gebruik stellen of wissen (optioneel) en een offboardingrapport. |

Een workflow bestaat uit genummerde stappen. Elke stap meldt **Gelukt**, **Overgeslagen** (was
al zo, of niet gekozen) of **Mislukt**. Na een mislukte stap stopt de workflow: het resultaat
toont wat al gedaan is en welke stappen niet zijn uitgevoerd. Los het probleem op en start
dezelfde workflow opnieuw; wat al gedaan is, wordt overgeslagen. Workflows volgen dezelfde
veiligheidsflow als andere wijzigende acties: eerst een WhatIf-preview (stappen staan dan op
*Gepland*), daarna voert JorShell precies die preview uit.

**Wachtwoorden.** Het tijdelijke wachtwoord van een nieuw account staat nergens: niet in de
log, het resultaat, de run-historie of het auditlog. Na de run verschijnt boven het resultaat
*Inloggegevens tonen*; de server geeft het één keer af en vergeet het dan (en anders na 60
minuten). In de console verschijnt het één keer op het scherm. Het wachtwoord dat de
offboarding zet, wordt nooit getoond.

**Mailbox.** Licenties komen via groepen, dus de mailbox komt pas na een paar minuten. De
onboarding wacht `mailboxWaitMinutes` (standaard 15). Is de mailbox er dan nog niet, dan worden
de Exchange-stappen overgeslagen en start je later *Onboarding afronden*.

**Offboarding.** De snapshot (groepen, licenties, rollen, mailboxrechten, apparaten) staat in
`data/<tenant>/offboarding/<tijd>-<naam>/` en komt, met het rapport, als download bij de run.
Open het HTML-rapport en druk op Ctrl+P voor een PDF. Licenties blijven staan als de gedeelde
mailbox ze nodig heeft (groter dan 50 GB, archief of litigation hold). Zonder overnemer wordt
de manager de overnemer.

### Functieprofielen

Beheer functieprofielen in **Functieprofielen** (links onder Overzicht), per tenant: naam,
afdeling, functie, groepen, Teams, distributielijsten, gedeelde mailboxen (met of zonder
*Verzenden als*) en voor hybride tenants AD-groepen. Bovenaan staan de standaardwaarden van de
tenant. JorShell slaat ze op in `config/roletemplates.json` (niet in git; voorbeeld:
`config/roletemplates.example.json`); dat bestand kun je ook zelf bewerken. Groepen, teams en distributielijsten noem je bij naam,
e-mailadres of object-ID; JorShell controleert ze vóór elke run en stopt als er iets niet
klopt (onbekende groep, dynamische groep, dubbele naam). Standaardwaarden per tenant:
`usageLocation`, `upnFormat` (met `{voornaam}`, `{achternaam}` en `{v}`), `companyName`,
`mailboxWaitMinutes`, `passwordLength` en voor hybride tenants `onPrem`.

### Hybride tenants

Bij een tenant met *hybride (on-prem AD)* maakt de onboarding het account in on-prem AD (in
`onPrem.ou`), zet de AD-groepen, schakelt de mailbox in op de Exchange-server
(`Enable-RemoteMailbox`, als *Exchange hybride* aan staat), start een synchronisatie op de
Entra Connect-server (`onPrem.syncServer`) en gaat verder in Entra ID zodra het account er is.
Een offboarding blokkeert en reset gesynchroniseerde accounts in AD. Is AD niet bereikbaar,
dan stopt de workflow vóór de eerste wijziging. Nodig: de RSAT-module ActiveDirectory en
PowerShell-remoting naar de Exchange- en Entra Connect-server.

### In de console

```powershell
$onboarding = @{ FirstName = 'Jan'; LastName = 'Jansen'; RoleTemplate = 'verkoop'; Manager = 'maria@contoso.nl'; StartDate = '2027-01-04' }
Invoke-JorAction -Tenant contoso -Action workflow.onboarding -Parameters $onboarding -WhatIf
Invoke-JorAction -Tenant contoso -Action workflow.onboarding -Parameters $onboarding
Get-JorRoleTemplate -Tenant contoso          # profielen en fouten in roletemplates.json
Set-JorRoleTemplate -Tenant contoso -Defaults $d -Profiles $p    # opslaan, met dezelfde controles
```

### Een workflow bouwen

Een workflow is een gewone actie die `New-JorWorkflow`, `Invoke-JorWorkflowStep` en
`Complete-JorWorkflow` gebruikt. Wijzigingen gaan, zoals altijd, via `Invoke-JorChange`.
`Write-JorSecret` toont een waarde één keer; `Publish-JorRunFile` zet een bestand bij de run.
Zie `actions/workflow.offboarding/action.ps1` en de helpers in `actions/_workflows/`.

## Onderhoud

**Opruimen.** Bij elke start ruimt JorShell oude gegevens op, volgens `config/jorshell.json`:

```json
{ "server": { "port": 8765 }, "retention": { "runDays": 90, "offboardingDays": 365 } }
```

- `runDays` (standaard 90): runs (parameters, log, resultaat, bestanden) en de dagelijkse logs.
  Een run die nog bezig is, blijft altijd staan.
- `offboardingDays` (standaard 365): offboardingsnapshots en -rapporten.
- `0` betekent: nooit opruimen.

Het auditlog, de assessments, de tenantprofielen en de functieprofielen worden nooit opgeruimd.
Elke opruimbeurt komt per tenant in het auditlog. Zelf opruimen, eerst met `-WhatIf`:

```powershell
Clear-JorRunHistory -WhatIf
Clear-JorRunHistory -Tenant contoso -RunDays 30
```

**Back-up.** Bewaar `config/tenants.json`, `config/roletemplates.json` en `data/` (vooral
`data/audit`). Certificaten van app-registraties staan in `Cert:\CurrentUser\My` en zijn
bewust niet exporteerbaar: maak ze op een nieuwe computer opnieuw met
`setup\New-JorShellTenantApp.ps1 -RenewCertificate`.

## Testen

```powershell
.\tests\Invoke-JorQualityCheck.ps1
```

Draait PSScriptAnalyzer (geen fouten of waarschuwingen toegestaan) en alle Pester-tests.
`-SkipIntegration` slaat de tests over die een echte server starten.

## Architectuur

```
browser (React)  ──HTTP + SSE──>  Pode-server (JorShell.Server, 127.0.0.1)
                                   │  API, beveiliging, live log, serveert frontend/dist
                                   ▼
                                  per run een eigen pwsh-proces (JorShell.Core Runner)
                                   │  verbindt met de diensten van de actie
                                   ▼
                                  action.ps1 (afgeschermd)  ──>  Microsoft Graph / Exchange Online / AD
```

- **Logica los van de UI.** Alles zit in `JorShell.Core`: tenantprofielen, aanmelden, verbinden,
  manifesten, runs, wijzigingen, audit, assessment en workflows. De webapp is een schil; elke
  functie werkt ook in de console, een scheduled task of Azure Automation.
- **Elke run is een eigen proces.** De server start per run een `pwsh`-proces dat de actie
  uitvoert en via stdout regels terugstuurt: log, resultaat, fout, eenmalige waarden en
  bestanden. Een vastgelopen of gecrashte actie raakt de server dus niet; de tijdslimiet uit het
  manifest stopt het proces.
- **Altijd een expliciete tenant.** Elke run krijgt zijn tenant mee, nooit uit een globale
  sessie. Verbindingen bestaan alleen in het proces van die run.
- **Acties draaien afgeschermd.** Een actiescript ziet alleen de publieke JorShell-functies.
  `Invoke-JorGraph` weigert schrijven in een preview en buiten `Invoke-JorChange`.
- **Opslag.** Alles staat in `data/` als JSON en JSONL: per tenant de runs, assessments en
  offboardingsnapshots; daarnaast het auditlog (per maand) en de logs (per dag).

```
src/JorShell.Core/     config, logging, audit, tenantprofielen, aanmelden, verbindingen (Connect-JorTenant,
                       Invoke-JorGraph), actiemanifesten, runs, wijzigingen, assessment, workflows, opruimen;
                       Runner/ draait elke bewerking in een eigen pwsh-proces
src/JorShell.Server/   Pode-server: REST-API, live log (Server-Sent Events), beveiliging, serveert de frontend
actions/               de acties: per map action.json en action.ps1; _template/ is de actie-template,
                       _shared/ en _workflows/ bevatten gedeelde helpers
assessment/collectors/ de controles van het tenant-assessment, per categorie
setup/                 New-JorShellTenantApp.ps1: optionele app-registraties per tenant
frontend/              React + TypeScript + Vite + Tailwind
config/                jorshell.json, app-permissions.json, tenants.json en roletemplates.json (de laatste twee niet
                       in git; zie de .example.json-bestanden)
data/                  auditlog, logs, verbindingsresultaten, runs, assessments en snapshots per tenant, en
                       packages/ met de pakketbibliotheek (niet in git)
tests/                 Pester-tests en kwaliteitscontrole
```

## Beveiliging van de lokale server

- Luistert alleen op `127.0.0.1`.
- Per start een nieuw sessietoken. De browser krijgt het via `/auth` en bewaart het in een
  `HttpOnly`, `SameSite=Strict` cookie.
- Host-header-controle tegen DNS-rebinding; wijzigende API-verzoeken vereisen
  `X-Requested-With: JorShell` (CSRF).
- Content-Security-Policy, `X-Frame-Options: DENY`, `nosniff`, `no-referrer`; API-antwoorden `no-store`.
- Aanmeldingen met je eigen account staan alleen in het geheugen van de server. De API geeft
  nooit tokens terug, alleen het account en de tijd van aanmelden. Een uitvoerproces krijgt een
  toegangstoken via stdin; dat proces controleert de tenant, de dienst en de verloopdatum.
