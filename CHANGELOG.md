# Wijzigingen

Elke versie die je uitbrengt krijgt hier een kopje `## <versie>`. De tekst eronder zien
collega's in JorShell voordat ze bijwerken.

## 0.39.1

- Ingevulde velden blijven staan als je naar een ander scherm, een andere actie of een andere tenant gaat. Dat geldt voor
  actieformulieren, functieprofielen en het tenantformulier, tot je JorShell sluit. Na uitvoeren of inplannen begint het
  formulier van een wijziging de volgende keer leeg.
- Actieformulieren hebben een knop Velden leegmaken, en Functieprofielen toont "Niet opgeslagen" zolang er wijzigingen openstaan.

## 0.39.0

- JorShell heeft een nieuw ontwerp, van het laadscherm tot de laatste tabel: rustiger, met een nieuw lettertype, in donker en licht.
- De bovenbalk is weg. Tenant, verbinding, zoeken, lopende runs, updates en je account staan nu in de zijbalk.
- Start toont de beveiligingsscore in één blok, met de belangrijkste bevindingen er direct onder. Alle tenants is nu een tabel.
- Terug (Alt+pijl links) gaat naar het vorige scherm.
- Het formulier voor onboarding is breder, met twee kolommen. In een klein venster zie je bij acties de lijst of de details.

## 0.38.1

- Beter leesbaar: uitleg, knoppen en labels zijn iets groter, en koppeltekens staan niet meer te ruim (zoals in
  "Run-historie"). In het lichte thema hebben invoervelden een duidelijke rand.
- Assessments: de vier downloadknoppen zitten nu onder Exporteren, en Verwijderen is een kleine knop ernaast.
- Dezelfde woorden als in het rapport: overal "Aandachtspunt" als status en een score van 0 tot 100 zonder procentteken.
  Op Start heet "Open dossiers" nu "Open on- en offboardings".
- Tenantbeheer: het verbindingslabel valt niet meer buiten zijn kaart.
- Toetsenbord en schermlezer: druk op Tab en Enter om met "Naar inhoud" het menu over te slaan.

## 0.38.0

- Een rustiger, zakelijker uiterlijk: geen gloed en kleurverlopen meer, iconen zonder vakjes in kaartkoppen, en geen
  dubbele informatie (zoals twee keer "Niet aangemeld" of "Niet in orde") op Start. Lopende tekst is iets groter;
  tabellen en lijsten blijven compact. In het lichte thema is oranje (aandacht) in balken en meters nu echt oranje.
- Start: klik op Niet in orde, Aandacht, In orde of een categorie om de belangrijkste bevindingen daaronder te filteren;
  nog een keer klikken haalt het filter weg. Een klik ergens op een rij opent de bevinding. Met meer assessments zie je
  het scoreverloop van de laatste twaalf, met datum en score per punt.
- Assessments: de categorietegels filteren de bevindingen.
- Meldingen rechtsonder bij kopiëren, opslaan en verwijderen. Lukt kopiëren niet, dan zegt de melding dat ook.
- Tooltips verschijnen sneller, ook als je met Tab door het scherm gaat.
- Alle tenants: elke kaart heeft knoppen naar Assessments, Run-historie en Beheer van die tenant.
- Lege schermen bieden de volgende stap aan, zoals Nieuw assessment, Nieuw pakket of Onboarding starten.

## 0.37.3

- Assessments: je kunt een assessment nu zelf verwijderen (knop Verwijderen, met bevestiging). De rapporten en de
  opgeslagen gegevens gaan mee, en het auditlog houdt bij wie wat verwijderde. Het nieuwste volledige assessment blijft
  altijd bewaard, omdat het volgende assessment ermee vergelijkt.

## 0.37.2

- Het nieuwe JorShell-logo verschijnt nu ook op snelkoppelingen die een eerdere versie heeft gemaakt (Start-menu,
  bureaublad en vastgezet op de taakbalk). Dat gebeurt bij de eerste start na deze update. Op de taakbalk kan Windows
  het soms pas na opnieuw aanmelden tonen.

## 0.37.1

- JorShell opent met een korte animatie: het logo en een groet, daarna schuift het logo naar zijn plek en bouwt het
  scherm zich op. Hij speelt één keer per venster; klik of druk op Esc om hem over te slaan. Staan animaties uit in
  Windows, dan zie je hem niet.

## 0.37.0

- Toolbox: vijf nieuwe tools.
  - **Mijn publieke IP**: met welk IPv4- en IPv6-adres deze computer op internet komt.
  - **WHOIS / RDAP**: registrar, registratie- en verloopdatum, status, name servers en DNSSEC van een domein,
    of van wie een IP-adres is. Werkt voor alle TLD's met RDAP, en via WHOIS voor .eu, .be, .de en .io.
    Contactgegevens van de houder worden niet getoond.
  - **Blacklistcheck**: staat het IP-adres van een mailserver op een spamlijst (negen gratis lijsten; Spamhaus en
    Barracuda kun je erbij zetten als je hun voorwaarden volgt).
  - **Foutcode-opzoeker**: legt Win32-, HRESULT- en NTSTATUS-codes uit, en ruim honderd veelvoorkomende codes van
    aanmelden, Entra ID (AADSTS), Intune, Autopilot en Windows Update, met advies. Werkt offline.
  - **Generators**: wachtwoord, GUID, hash, Base64 en URL coderen, en Unix-, FILETIME- en AD-tijd omzetten. Alles
    gebeurt in je browser; er wordt niets bewaard.

## 0.36.3

- Het assessmentrapport (HTML en PDF) heeft een nieuw ontwerp: een omslag met de kerncijfers, een overzichtelijke
  managementsamenvatting, een actieplan in stappen, bevindingen met meting, impact en advies, en een hoofdstuk
  over de werkwijze en de beperkingen. De inhoud en de score zijn niet veranderd.
- Rapporten van eerdere assessments worden bij het downloaden opnieuw gemaakt in het nieuwe ontwerp.
- Ochtendcheck: een tenant die niet is aangemeld, bleef soms op "Nog niet gecontroleerd" staan als je de check direct
  na het openen startte. Hij staat nu goed op "Niet gecontroleerd".

## 0.36.2

- Het logo heeft geen donker vlak meer om de J. Het ziet er nu ook goed uit in het lichte thema.

## 0.36.1

- JorShell heeft een nieuw logo. Je ziet het in het laadscherm, de zijbalk, het browsertabblad en in de
  snelkoppeling in het Startmenu en op het bureaublad.

## 0.36.0

- Het assessment zegt nu eerlijk wat het kon beoordelen. Een controle die niet kon, krijgt de reden als
  status: **Geen licentie**, **Geen recht**, **Overgeslagen** (Exchange niet verbonden) of **Fout**.
  **Niet van toepassing** betekent voortaan echt niet van toepassing, bijvoorbeeld geen apparaten.
  De score verandert niet: deze controles telden al niet mee.
- Nieuw: de **dekking**. Bij de score staat "Dekking x%", per categorie zie je wat niet is beoordeeld en
  waarom. Het rapport (PDF en HTML) heeft een hoofdstuk **Dekking en beperkingen**, met ontbrekende
  licenties en of Exchange verbonden was; de Excel heeft een zevende tabblad **Dekking**.
- Bij een aantal controles staat nu wat er **gemeten** is en wat er **verwacht** werd.
- Elk assessment legt vast welke gegevens het heeft opgehaald en met welke uitkomst (`snapshots` in de
  datamap). Dat is het begin van opnieuw beoordelen zonder tenant.
- Opgelost: de controle op break-glass-accounts herkent nu ook een gesynchroniseerd noodaccount dat
  direct Global Administrator is.
- **Let op:** assessments worden nu 12 maanden bewaard. Bij de eerste start van deze versie verdwijnen
  oudere assessments, behalve het nieuwste volledige assessment per tenant. Wil je ze houden, zet dan
  `"retention": { "assessmentMonths": 0 }` in `config/jorshell.json` vóór je bijwerkt. Per tenant kan
  het ook, met `retentionMonths` in het tenantprofiel.

## 0.35.0

- Zes nieuwe tools in de Toolbox:
  - **Ping**: tijd per pakket (live in het logboek), verlies, minimum, gemiddelde, maximum en jitter,
    met een kleine grafiek;
  - **Traceroute**: de routers op weg naar een host, met per hop de tijd, zonder adminrechten;
  - **MX lookup**: de mailservers van een domein, met de herkende mailprovider;
  - **SSL-certificaatcheck**: geldigheid, naam, keten (ook een ontbrekend tussencertificaat) en welke
    TLS-versies de server accepteert;
  - **Lokale netwerkdiagnose**: adapters, gateway, DNS, proxy, VPN en MTU van deze computer;
  - **Wi-Fi-diagnose**: signaal, kanaal, standaard, snelheid en beveiliging van de Wi-Fi-verbinding.

## 0.34.0

- Nieuw: de **Ochtendcheck**. In **Alle tenants** (of op **Start** als je één tenant hebt) zie je met
  één knop per tenant vijf signalen: mail die naar buiten wordt doorgestuurd, risicovolle gebruikers,
  wat binnen 30 dagen verloopt, niet-compliant apparaten en licenties die (bijna) op zijn. Wat nieuw is
  sinds de check van een eerdere dag, krijgt het label **Nieuw**.
- Er lopen hoogstens drie tenants tegelijk; je kunt stoppen en per tenant **Opnieuw** kiezen. Tenants
  met eigen account waarbij je niet bent aangemeld, staan op **Niet gecontroleerd** met een knop
  **Aanmelden**. Kan een controle niet (geen licentie, geen recht, geen Exchange), dan staat alleen die
  controle op Niet gecontroleerd met de reden.
- Klik op een signaal voor de lijst; een gebruiker of apparaat brengt je naar het juiste scherm van die
  tenant. **Kopieer als rapport** zet de uitslag als tekst op het klembord, voor Teams of een ticket.

## 0.33.0

- Nieuw assessmentrapport om aan een klant te geven. De **PDF** (A4) heeft een voorblad, een
  managementsamenvatting met score, scoreverloop, score per categorie, framework-dekking en de vijf
  belangrijkste risico's in gewone taal, een actieplan (snelle winst, korte termijn, project), de
  bevindingen per categorie, de geaccepteerde risico's, de vergelijking met het vorige assessment en
  een bijlage met getroffen objecten. Elke pagina heeft een kop- en voettekst met klant, datum en
  paginanummer. De PDF wordt gemaakt met Microsoft Edge; lukt dat niet, dan krijg je een melding en
  werken HTML en Excel gewoon.
- Het **HTML-rapport** heeft dezelfde opbouw, in het licht; bevindingen klap je in en uit.
- De **Excel-werkmap** heeft nu altijd zes opgemaakte tabbladen: Samenvatting (met grafieken),
  Actieplan, Bevindingen, Getroffen objecten, Vergelijking en Uitzonderingen, klaar om af te drukken.
- Download je een rapport van een ouder assessment, dan maakt JorShell het opnieuw in de nieuwe stijl.
- Je bedrijfsnaam en accentkleur in het rapport stel je in met `report` in `config/jorshell.json`
  (`companyName`, `accentColor`).

## 0.32.0

- Uitzonderingen per tenant in het assessment. Bij een bevinding die niet in orde is of aandacht vraagt
  kies je **Uitzondering**: je past de ernst voor deze klant aan, of je accepteert het risico tot een
  datum (hoogstens 12 maanden vooruit), altijd met een reden. Een uitzondering geldt vanaf het volgende
  assessment. Alle uitzonderingen van een tenant zie en verwijder je onder **Uitzonderingen** bovenaan
  het assessmentscherm. Elke wijziging staat in het auditlog.
- Een geaccepteerd risico telt niet mee in de score en staat apart als **Geaccepteerd**, ook op Start.
  Is de einddatum voorbij, dan telt hij weer mee en staat er **Uitzondering verlopen** bij.
- Het assessment toont het scoreverloop van de laatste zes volledige assessments, hoeveel punten van
  CISA SCuBA in orde zijn (geen volledige audit), en je kunt de bevindingen filteren op framework.
- Bij elke bevinding zie je nu de inspanning (snelle winst, korte termijn of project), waarom het ertoe
  doet, en de framework-labels.

## 0.31.1

- Veiliger uitvoeren: een wijziging voert nog strikter alleen uit wat in de preview stond.
  - Heb je na de preview het tenant-ID of de aanmeldwijze van een tenant aangepast, dan weigert
    JorShell de uitvoering en vraagt om een nieuwe preview.
  - Stond een uitvoering zo lang in de wachtrij dat de preview bij de start ouder is dan 30 minuten,
    dan start hij niet. Je ziet dezelfde melding als bij een verlopen preview.
  - Kon een run niet worden ingepland (zeldzaam), dan staat hij nu als mislukt in de lijst in plaats
    van voor altijd "bezig".
  - Acties en tools kunnen de sessiesleutel van de webapp niet meer lezen.
- Voor de rest werkt alles zoals voorheen; er verandert niets aan het scherm.

## 0.31.0

- Het tenant-assessment controleert nu 75 punten in plaats van 45. Er zijn 30 nieuwe controles bij, in
  de bestaande onderdelen: Conditional Access (onder meer device code flow, MFA voor gasten en voor
  Azure-beheer, brede uitsluitingen), Exchange en Defender for Office (voorgedefinieerd beleid,
  anti-phishing, Safe Links, Safe Attachments, auditlog, SMTP AUTH), Identiteit (gasten uitnodigen,
  wachtwoordherstel, zwakke aanmeldmethoden, wachtwoordverloop, gesynchroniseerde beheerders) en
  Intune (LAPS, app-beveiliging, apparaten zonder compliancebeleid). Een nieuwe aanmelding of nieuwe
  rechten zijn niet nodig.
- Elke controle heeft nu een inspanning (snelle winst, korte termijn of project) en een zin over
  waarom het ertoe doet. Waar dat goed onderbouwd is, heeft een controle een CISA SCuBA-label. Je ziet
  dit in een volgende versie in het scherm en het rapport.
- Let op: door de extra controles kan de score van een tenant veranderen zonder dat er in de tenant
  iets veranderde. Bij de vergelijking met het vorige assessment staan dan nieuwe bevindingen.

## 0.30.0

- Opnieuw ontworpen: de zijbalk loopt over de volle hoogte met het JorShell-logo bovenaan, het
  gekozen onderdeel licht blauw op, en bij Onderdelen zie je hoeveel acties er zijn. Ingeklapt is
  het een smalle rij iconen. Alles staat nog op dezelfde plek in het menu.
- Start is nieuw ingedeeld: bovenaan de tenant, je verbinding en het laatste assessment. De vier
  kerncijfers tonen met een klein lijntje het verloop van de laatste dagen. De beveiligingsstatus is
  het hoofdblok, met een grote meter en de vergelijking met het vorige assessment. Belangrijkste
  bevindingen open je met één knop; recente runs staan als tijdlijn per dag.
- In heel JorShell: kaarten en panelen met meer diepte, grotere paginakoppen en een icoon per
  actie en tool. Er verdwijnt niets en er verandert niets aan acties of gegevens.

## 0.29.0

- Nieuw uiterlijk: rustiger donkere kleuren met een blauw accent, in heel JorShell. Alles werkt
  zoals voorheen; er verdwijnt niets en er verandert niets aan acties of gegevens.
- Start: de beveiligingsscore staat in een ring, de tegels bovenaan hebben een icoon en de
  categorieën staan als raster. Ook Assessments en Alle tenants tonen de score als ring.
- Het laadscherm toont de vier stappen elk met hun eigen status.
- Gebruiker 360°: het zoekveld is weer breed genoeg. Auditlog: leesbare namen voor beheeracties
  die nog een technische naam hadden.
- Toegankelijkheid: betere randen van invoervelden, ondersteuning voor het Windows-contrastthema,
  en de scheiding tussen de panelen is met de pijltjestoetsen te verschuiven.

## 0.28.0

- Nieuw: de Toolbox, onder Werkruimtes in de navigatie. Vier tools die zonder tenant werken. De IP-calculator
  rekent subnetten uit (IPv4 en IPv6, ook VLSM). DNS lookup vraagt alle gangbare records op met hun
  TTL en kan resolvers vergelijken. De TCP-poortdiagnose test tot 10 poorten (open, dicht of
  gefilterd). De HTTP-diagnose volgt doorverwijzingen, meet de tijden en geeft advies over
  security-headers. Elk resultaat kun je kopiëren voor een ticket.

## 0.27.0

- Achter de schermen: veel meer automatische tests, zodat een update niets stukmaakt. Ze
  controleren alle API-routes, de bestanden van 0.26 en de belangrijkste schermen in Edge.
  Bestaande instellingen en gegevens werken zonder iets te doen.
- Het auditlog is beter beschermd: elke nieuwe regel is gekoppeld aan de vorige, zodat een
  gewijzigde of verwijderde regel opvalt. Controleren kan met `Test-JorAuditChain`.
- Voorbereiding op nieuwe werkruimtes (Toolbox en Dossiers). Die staan nog uit en je ziet er
  niets van.

## 0.26.0

- Nieuw opstartscherm: het blauwe JorShell-logo in het midden, de stap waar het starten is
  ("Stap 2 van 4") met wat er op dat moment gebeurt, en een dunne voortgangsbalk die de echte
  stappen volgt. Lukt het starten niet, dan zie je welke stap mislukte en waarom, met dezelfde
  knoppen als eerst.
- Het icoon in de taakbalk en het Startmenu, het tabblad en de pagina's na het aanmelden zijn
  in de nieuwe blauwe stijl. Het assessmentrapport, de welkomstbrief en het workflowrapport ook.
- Meldingen zien er overal hetzelfde uit: rood voor een fout, oranje voor een waarschuwing, groen
  als iets gelukt is en blauw terwijl JorShell bezig is, zoals bij aanmelden en de verbindingstest.
- Alle knoppen hebben dezelfde maat en stijl, en pictogrammen springen niet meer op na kopiëren
  of een afgeronde run.
- In een smal venster schoof het zoekveld van Alle acties over het detailpaneel; het staat nu
  onder het risicofilter.

## 0.25.0

- Alle acties: het risicofilter toont per keuze hoeveel acties er overblijven, en boven de lijst
  staat hoeveel acties je ziet ("11 van 38"). Zoeken vindt nu ook het onderdeel, zoals Exchange.
  Elke rij toont de categorie, en "Filters wissen" helpt als je niets vindt.
- Het detailpaneel van een actie toont het risico en hoe de actie loopt, met welke diensten hij
  verbindt en welke Graph-rechten hij nodig heeft. Bij een wijziging zie je de stappen Preview,
  Controleren en Uitvoeren. Het uitvoeren zelf werkt zoals eerst.
- Gebruiker 360°: de blokken staan in kaarten, en tijdens het laden zie je de vorm van het profiel.
  Ben je niet aangemeld, dan zie je een duidelijke melding met een knop om aan te melden.
- On- en offboarding toont per dossier hoeveel taken af zijn. Functieprofielen zijn in blokken
  verdeeld, Tenantbeheer heeft een duidelijkere kop met een knop om het tenant-ID te kopiëren.
- Run-historie, Auditlog en het resultaatpaneel hebben dezelfde tabelstijl, zoekvelden en tabbladen.

## 0.24.0

- Nieuw uiterlijk, eerste deel: een donkere stijl met elektrisch blauw als accentkleur, rustigere
  randen en overal dezelfde lettergroottes. Het lichte thema blijft beschikbaar. Het
  opstartscherm en het icoon krijgen de nieuwe stijl in een volgende versie.
- De balk bovenin blijft op elk schermformaat één regel. De tenantkiezer toont naam, domein en
  met een stip of je bent aangemeld; de verbinding rechtsboven is een rustige knop met dezelfde stip.
- Zoeken met Ctrl+K toont bij elke actie het icoon van het onderdeel, de sneltoetsen onderaan en
  een duidelijke melding als er niets gevonden wordt. Met Esc kom je terug waar je was.
- Start: een nieuw blok Beveiligingsstatus met de score, hoe de bevindingen verdeeld zijn (klik
  om ze te zien) en de score per categorie. De belangrijkste bevindingen staan in een eigen blok;
  Kritiek valt direct op.
- Tenantprofiel verwijderen opent een nieuw bevestigingsvenster; je typt nog steeds de tenantnaam.

## 0.23.2

- Op een kleiner scherm verdween de titel van Alle acties zodra je een actie opende. De titel
  blijft nu staan; de filters schuiven er dan onder.
- De balk om je aan te melden bij een tenant staat alleen nog op Start. Op de andere schermen
  vraagt de knop rechtsboven en het paneel van een actie erom, op de plek waar het nodig is.
- Gebruiker 360 en het auditlog zoeken sneller in het auditlog, vooral als dat groot wordt.

## 0.23.1

- Win32-pakket bouwen: ook een EXE vult nu alles zelf in. JorShell herkent installers van
  Inno Setup (zoals Visual Studio Code en Git), NSIS, WiX, Advanced Installer en InstallShield
  en vult stil installeren, verwijderen en detectie in. Je ziet welk soort installer het is.
- Verwijderen van zo'n EXE gaat via een klein script in het pakket: het zoekt de app op in de
  lijst met apps van Windows en verwijdert hem stil. Detectie kijkt in dezelfde lijst of de app
  er staat, met deze versie of nieuwer.
- Een setup voor een gebruiker, zoals de UserSetup van Visual Studio Code, installeert Intune
  als de gebruiker. Visual Studio Code start na het installeren niet meer vanzelf.
- Bladeren: het venster om een bestand te kiezen komt nu altijd vooraan en heeft een eigen knop
  in de taakbalk, zodat je het terugvindt als het toch achter JorShell valt.

## 0.23.0

- Win32-pakket bouwen: kies het installatiebestand met Bladeren in plaats van het pad te typen.
  JorShell leest het bestand meteen. Bij een MSI vult het naam, versie, uitgever, opdrachten en
  detectie zelf in, bij een EXE naam, versie en uitgever. Je ziet vooraf wat er nog ontbreekt
  en hoeveel bestanden er meegaan.
- Staat het bestand in een brede map zoals Downloads of het bureaublad, dan gaat alleen dat
  bestand mee in het pakket, niet de hele map.
- Minder velden in beeld: omschrijving, architectuur, installeren als en vervangen staan onder
  Meer opties.
- Na het bouwen staat er een knop Publiceren in de tenant, met het nieuwe pakket al gekozen.
- Een MSI met een lange naam gaf een fout bij het bouwen. Dat is opgelost.
- Publiceren uploadt vier blokken tegelijk en probeert een mislukt blok tot drie keer opnieuw.
  In het logboek zie je de voortgang en de snelheid.

## 0.22.1

- Is een run klaar, dan zie je dat even in de bovenbalk, ook op een ander scherm: Gereed of
  Mislukt met de naam van de actie. Klik erop om de run te openen.
- Spring je naar een bevinding of naar een blok in Gebruiker 360, dan licht dat even op, zodat
  je ziet waar je bent.

## 0.22.0

- Start is rustiger: banner, kop en inhoud staan op een lijn, en de kaart Laatste assessment
  toont de vijf belangrijkste bevindingen. Klik op een bevinding en je ziet hem meteen.
- Een categorie zonder controles die meetellen toont "Niet van toepassing" in plaats van 0.
- Recente runs tonen de hele naam, wanneer en door wie, en de status als label. Lezen en
  preview zijn grijs, wijzigingen amber en destructieve wijzigingen rood.
- De kaart Deze week toont de on- en offboardings van deze week; de tegel heet nu Open dossiers.
- De tegels bovenaan Start zijn even hoog en staan vanaf 1280 pixels breed op een rij.
- Het icoon voor lopende runs in de bovenbalk staat er alleen als er iets loopt, met het
  aantal in amber.
- Het opstartscherm toont de stappen. Lukt het starten niet, dan zie je waarom en kun je het
  logbestand openen of het opnieuw proberen.
- Previews zijn blauw in plaats van paars.

## 0.21.2

- De installatie voor nieuwe collega's ziet er rustiger uit: genummerde stappen met per stap
  klaar, overgeslagen of mislukt, en aan het eind waar je JorShell vindt.
- Gaat de installatie mis, dan zie je in het Nederlands wat er mis ging en waar het logboek
  staat. Elke installatie schrijft een logboek in data\logs, handig als je iemand helpt.
- JorShell-Setup.cmd controleert of PowerShell 7.4 of nieuwer aanwezig is en biedt anders aan
  om het bij te werken.

## 0.21.1

- Gaat er iets mis bij het tonen van een scherm, dan blijft de rest van JorShell werken. Alleen
  dat scherm, het detailpaneel of het resultaat toont een melding met Opnieuw proberen en App
  opnieuw laden. Kies je een ander scherm, een andere actie of een andere run, dan probeert
  JorShell het vanzelf opnieuw. Runs die al liepen, lopen gewoon door.

## 0.21.0

- Gebruiker 360° is vernieuwd. Bovenaan zie je in zes tegels hoe het account ervoor staat:
  account, MFA, laatste aanmelding, mislukte aanmeldingen, licentie en apparaten. Alleen wat
  aandacht nodig heeft krijgt kleur; een klik op een tegel springt naar de details.
- De belangrijkste acties staan direct in de kop: Gehackt account herstellen, Wachtwoord resetten
  en Aanmelden blokkeren. De rest vind je onder Meer acties, verdeeld in Account en Mailbox.
- De diagnose toont eerst de problemen. Wat in orde is staat samen op één regel die je openklapt.
- Bij elke MFA-methode staat wanneer hij is toegevoegd. Een methode uit de gekozen periode krijgt
  het label nieuw: vaak het eerste teken van een overgenomen account.
- Boven de aanmeldingen staat per dag een balkje met gelukte en mislukte pogingen. Met de knoppen
  per reden, zoals Onjuist wachtwoord, filter je de tabel.
- Nieuw blok Mailbox: met Nakijken zie je doorsturen, inboxregels (verdachte apart), wie toegang
  heeft, het automatische antwoord en de grootte. Werkt als je bij Exchange bent aangemeld. Dit is
  ook een losse actie: Mailbox nakijken.
- Nieuw blok In JorShell: de runs over deze gebruiker en het on- of offboardingdossier. Een
  klik op een run opent hem in de run-historie.
- Met Samenvatting kopieer je de stand van het account, de problemen en de mailbox als tekst
  voor een ticket.
- Zonder gekozen gebruiker zie je de gebruikers die je laatst bekeek.
- In het auditlog vind je met een naam of e-mailadres nu ook de runs die over die gebruiker
  gingen.
- Een geopende actie sluit je met het kruisje rechtsboven. Het detailpaneel is rustiger: de
  diensten staan bij Technische details en onderaan staat één regel over wat de actie doet in
  welke tenant.

## 0.20.1

- Rustiger scherm als je een actie open hebt. Hoort het laatste resultaat bij een andere actie,
  dan klapt het in tot een balk onderaan; één klik opent het weer. Start je een preview of run,
  of ga je terug naar de actie van dat resultaat, dan gaat het vanzelf open.
- Zolang er een actie openstaat, staat de actielijst op één regel per actie. De omschrijving zie
  je in het detailpaneel of als je met de muis over een actie gaat.
- Het label Lezen is grijs. Alleen acties die iets wijzigen hebben nog kleur.

## 0.20.0

- Het resultaat van een run ziet er nieuw uit. Bovenaan staat een kop met de actie, voor wie
  hij draait, de tenant, hoe lang hij duurt en hoeveel er gelukt, gepland of mislukt is.
- Workflows volg je live per stap: je ziet welke stap bezig is, welke klaar zijn en welke
  overgeslagen. Mislukt er een stap, dan staat die bovenaan met de fout erbij. Wil je liever de
  tabel, dan schakel je om met Stappen of Tabel.
- Een tijdelijk wachtwoord staat in een eigen kaart: klik op Tonen, kopieer het met één klik of
  verberg het weer als je je scherm deelt. Rapporten en andere bestanden krijgen ook een kaart.
  Een HTML-rapport open je met Openen direct in een eigen venster.
- Het tabblad Wijzigingen groepeert per account en laat met een icoon zien wat voor wijziging het
  is, met de tijd sinds de start van de run.
- In de log filter je op Alles, Let op en fouten of alleen Fouten. Bij een workflow begint elke
  stap met een eigen regel, en met Alles kopiëren zet je de log in één keer op je klembord.

## 0.19.0

- Nieuwe workflow "Gehackt account herstellen" (Entra ID, Beveiligingsincident). Eerst legt
  JorShell het bewijs vast: inboxregels, doorsturen, MFA-methodes met de datum waarop ze zijn
  toegevoegd, gemachtigden, apps met toestemming en de aanmeldingen van de laatste 14 dagen.
  Daarna zet hij het account in één run veilig: aanmelden blokkeren, wachtwoord resetten,
  sessies intrekken, MFA-methodes verwijderen, extern doorsturen en verdachte inboxregels
  uitzetten en de verzendblokkade opheffen. Je krijgt een incidentrapport met vervolgstappen.
- Inboxregels worden uitgezet, niet verwijderd: een regel die de medewerker nodig heeft, zet je
  later weer aan. Gemachtigden en apps meldt JorShell alleen; die beoordeel je zelf.
- In Gebruiker 360° staat een knop "Gehackt account herstellen". Staat een gebruiker op risico,
  dan opent de melding deze workflow.
- Nieuw laadscherm bij het starten, in de kleuren van JorShell en in licht of donker, zoals
  Windows staat ingesteld. De balk loopt mee met de stappen van het opstarten.
- Meer beweging in de app: menu's en vensters gaan zacht open, de cijfers op Start tellen op en
  kaarten komen iets omhoog als je ze aanwijst. Staan animaties uit in Windows, dan blijft alles
  stil.

## 0.18.0

- Nieuw scherm "On- en offboarding" (in de zijbalk): per medewerker een dossier met de datum,
  het ticket, de runs en een checklist. Taken vink je af of voeg je zelf toe.
- Plan een on- of offboarding vooruit met "Inplannen voor later" in het formulier. Op de dag zelf
  klik je in het dossier op "Starten" en staat het formulier al ingevuld.
- Na een onboarding komen er vanzelf vervolgtaken bij: de onboarding afronden als de mailbox nog
  niet klaar was, en de dag na de start controleren of de medewerker MFA heeft ingesteld.
- Offboarding heeft een veld "Laatste werkdag"; het komt in het dossier en het rapport.
- Checklists stel je in bij de functieprofielen: een vaste lijst voor on- en offboarding en een
  extra lijst per profiel.
- Op Start zie je de lopende on- en offboardings en wat er deze week op de planning staat.

## 0.17.0

- Offboarding wist nooit meer een privé-apparaat. Kies je "Wissen", dan gaan alleen
  bedrijfsapparaten terug naar de fabrieksinstellingen; privé-apparaten worden buiten gebruik
  gesteld (de bedrijfsgegevens gaan eraf).
- Offboarding zet extern doorsturen uit: doorsturen naar een adres buiten de organisatie en
  inboxregels die naar buiten doorsturen. Intern doorsturen blijft staan en wordt gemeld.
- Offboarding maakt de overnemer eigenaar van groepen en Teams waarvan de medewerker de enige
  eigenaar was (staat standaard aan), en meldt voor wie de medewerker manager was.
- Nieuwe keuzes bij offboarding: vergaderingen annuleren die de medewerker organiseert, en de
  mailbox verbergen in de adreslijst.
- Bij on- en offboarding vul je een ticketnummer en de aanvrager in. Ze komen in de run, het
  auditlog en het offboardingrapport.
- Onboarding kan een tijdelijke toegangspas (TAP) geven in plaats van een wachtwoord. Die werkt
  vanaf 07:00 op de startdatum en de medewerker stelt op dag 1 MFA in. Het TAP-beleid moet aan
  staan in de tenant; hoe lang de pas werkt, stel je in bij de functieprofielen.
- Functieprofielen kunnen licenties ook direct toewijzen, voor tenants zonder licenties via
  groepen. JorShell controleert in de preview of er een licentie vrij is.
- Onboarding maakt een printbare welkomstbrief voor de manager of de nieuwe medewerker, zonder
  inloggegevens. Nieuwe velden: kantoorlocatie en personeelsnummer.
- Was de mailbox na een onboarding nog niet klaar, dan staat in het resultaat een knop
  "Onboarding afronden" met alles al ingevuld.

## 0.16.0

- Nieuw Start-scherm: de beveiligingsscore met trend, wat niet in orde is, en de runs en
  uitgevoerde wijzigingen van de laatste 7 dagen. Klik op een cijfer of een categorie en je
  ziet direct de bevindingen, de run-historie of het auditlog met het juiste filter.
- Op Start staat ook wat binnenkort verloopt: clientgeheimen en certificaten van
  app-registraties en licentie-abonnementen die binnen 30 dagen aflopen. JorShell leest dit
  alleen, met je aanmelding bij de tenant, en onthoudt het een uur.
- Een nieuwe bovenbalk: wissel van tenant, zoek acties, gebruikers en groepen (Ctrl+K), en zie
  in één oogopslag of je bij de tenant bent aangemeld en welke runs nog lopen.
- Ben je nog niet aangemeld bij de tenant, dan staat er een balk boven de pagina met een knop
  om je aan te melden. Die verdwijnt zodra je bent aangemeld. Ontbreekt alleen Exchange
  Online, dan zegt de balk dat.
- De zijbalk is opnieuw ingedeeld: Overzicht, Werken, Onderdelen, Bibliotheek en Logboek.
  Tenantbeheer staat onder Bibliotheek. Ingeklapt tonen de iconen hun naam als je erop staat
  of er met Tab naartoe gaat.
- Een nieuwe huisstijl: amber accent, het lettertype Inter, en dezelfde koppen en knoppen op
  elk scherm, in licht en donker.
- Voor wie acties maakt: een actie kan in `action.json` een eigen icoon krijgen, bijvoorbeeld
  `"icon": "key"`.

## 0.15.2

- Tijdens het starten zie je een laadscherm in JorShell-stijl met de stap waar JorShell mee
  bezig is. Het sluit zodra het JorShell-venster er is.

## 0.15.1

- De installatie zet JorShell ook op het bureaublad. Gooi je dat icoon weg, dan komt het bij
  een update niet terug.
- Opgelost: een nieuwe installatie van 0.15.0 stopte met een fout en maakte geen snelkoppeling
  in het Startmenu. Ook werd een oude snelkoppeling niet bijgewerkt als er geen kopie op de
  taakbalk of het bureaublad stond.

## 0.15.0

- JorShell opent in een eigen venster met eigen taakbalkknop, zonder tabbladen of adresbalk.
  Sluit je het venster, dan stopt JorShell ook; het consolevenster is weg, ook bij een aan de
  taakbalk vastgemaakte of bureaublad-snelkoppeling en direct na de installatie.
- De snelkoppeling in het Startmenu heeft het JorShell-icoon. Lukt het starten niet, dan zie
  je een melding met de reden. Een bestaande snelkoppeling wordt bij de eerste start bijgewerkt.
- Gewone taal in plaats van PowerShell-termen: de knop heet "Bekijk wat er verandert", runs
  tonen "Preview" in plaats van "WhatIf". Actie- en parameternamen staan onder Technische details.
- Met je eigen account tonen Graph en Exchange "Niet aangemeld" tot je bent aangemeld, in plaats
  van het groene resultaat van een oude verbindingstest.
- Onboarding meldt niet langer een overgeslagen wijziging bij "Attributen": die gegevens worden
  al gezet bij het aanmaken van het account.
- In de PowerShell-console werken Exchange-acties nu ook nadat je je met je eigen account hebt aangemeld.

## 0.14.0

- Op smallere schermen klapt de zijbalk vanzelf in, past de balk boven het resultaat zich aan
  en houdt het actieformulier genoeg ruimte; de kop van een actie scrolt mee met de velden.
- Wisselen tussen licht en donker gebeurt in één keer, zonder flitsende vlakken.
- Run-historie, Auditlog en Pakketten zijn met het toetsenbord te bedienen: pijltjes tussen de
  rijen, Enter om te openen; een auditrecord klap je open met Enter of spatie.
- Tijdens het laden zie je de vorm van de inhoud in plaats van "Laden…"; mislukt laden, dan
  staat er een knop Opnieuw proberen.
- Alle tabellen hebben dezelfde stijl; statuskolommen (Gelukt, Mislukt, Overgeslagen) tonen een
  label met icoon, getallen staan met hun kop rechts. Het Auditlog toont geen 0 ms meer bij
  beheeracties, en bij geen resultaten kun je de filters in één klik wissen.
- Formulieren: na een fout springt de cursor naar het eerste veld met een probleem, en
  Ctrl+Enter start vanuit een veld de actie of de preview (uitvoeren van wijzigingen blijft een
  aparte klik).
- Rustige overgangen bij schermen, panelen en nieuwe runs; uit als Windows minder animatie vraagt.

## 0.13.1

- Controleren op updates kan nu altijd, via het menu onder je naam.
- Na het opstarten zoekt JorShell meteen naar een nieuwe versie; daarna elk uur.

## 0.13.0

- Nieuw ontwerp: rustiger kleuren, duidelijke paginakoppen en kaarten, en een licht thema met
  meer contrast.
- Start toont de beveiligingsscore, bevindingen, runs en wijzigingen van de laatste week in één
  overzicht.
- Nieuw scherm Alle tenants: per klant de score, bevindingen, verbinding en laatste run.
- De zijbalk is in groepen ingedeeld en in te klappen; het thema kies je nu in het menu onder je naam.

## 0.12.1

- Installeren met een dubbelklik: JorShell-Setup.cmd regelt PowerShell 7 en installeert JorShell.

## 0.12.0

- JorShell is te installeren met één script en werkt zichzelf bij vanaf GitHub, na een klik.
- Configuratie en gegevens van een installatie staan in `%LOCALAPPDATA%\JorShell`; een update
  raakt ze niet.

## 0.11.0

- Gebruiker 360°: alles over één gebruiker, met uitleg bij mislukte aanmeldingen.

## 0.10.0

- Intune-pakketten bouwen, uploaden en toewijzen.
