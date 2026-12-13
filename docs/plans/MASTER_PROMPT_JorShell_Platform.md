# Master prompt — JorShell van M365-beheertool naar IT-beheerwerkplek

Je werkt in de bestaande JorShell-repository (v0.23.x). JorShell is nu een lokale beheertool voor Microsoft 365-tenants: PowerShell-modules (`JorShell.Core`), een Pode-server (`JorShell.Server`), een runner die elke actie in een eigen `pwsh`-proces draait, acties met manifest, assessment, workflows, een React-frontend en een app-venster via Edge/Chrome in app-modus.

**Doel:** JorShell uitbreiden tot een complete werkplek voor een ICT-beheerder: naast M365-beheer ook een **IT Toolbox** (netwerk-, DNS-, mail- en certificaatdiagnose) en een **Troubleshooting Center** (gestructureerde diagnoseprocedures per probleemgebied), samengebracht in **dossiers** per ticket.

**Harde eis: de huidige applicatie mag niet stukgaan.** Alles wat nu werkt (acties, preview → uitvoeren, audit, assessment, workflows, updates, rollback, bestaande config en data) blijft werken, zonder handwerk van gebruikers. Je werkt in kleine, omkeerbare stappen.

Werk gefaseerd. Stop na elke fase, lever wat er gebouwd is, hoe ik het test en wat er openstaat, en wacht op mijn akkoord.

---

## 1. Productvisie en afbakening

JorShell wordt opgebouwd uit **werkruimtes** (modules) op één gedeeld platform:

| Werkruimte | Inhoud | Context |
|---|---|---|
| **Microsoft 365** | Alles wat er nu is: acties, Gebruiker 360°, assessment, workflows, pakketten | Tenant |
| **Toolbox** | Losse diagnose- en rekentools | Lokale computer / netwerkdoel |
| **Troubleshooting** | Diagnoseprocedures (runbooks) die tools en acties combineren | Tenant + gebruiker + apparaat + netwerk |
| **Dossiers** | Alles rond één ticket of melding: diagnoses, runs, bevindingen, notities, rapport | Overkoepelend |
| **Kennisbank** | Opgeloste problemen en vaste oplossingen, gekoppeld aan runbooks | Overkoepelend |

Uitgangspunten:
- **Eén platform, geen losse apps.** Gedeelde runner, audit, resultaatmodel, UI-componenten en veiligheidsflow.
- **Logica in PowerShell-modules, UI is een schil.** Elke tool en elke diagnose werkt ook in de console (`Invoke-JorTool`, `Invoke-JorRunbook`).
- **Lokaal en privé.** Geen eigen cloud-backend, geen telemetrie. Externe verbindingen alleen naar het doel van een diagnose, Microsoft en GitHub (updates), en per tool expliciet in het manifest vermeld.
- **Prioriteren op ticketvolume, niet op volledigheid.** "Alles voor een beheerder" leidt tot een half product. Elk nieuw onderdeel moet een veelvoorkomend ticket sneller of beter oplossen.

---

## 2. De kernbeslissing: waar draait een diagnose?

Dit is het belangrijkste architectuurpunt. Een ping vanaf de laptop van de beheerder zegt niets over het probleem op de laptop van de gebruiker. Voer daarom een expliciet **doel (target)** in:

| Target | Wat | Voorbeelden |
|---|---|---|
| `tenant` | Microsoft 365-tenant (bestaand) | Mailflow, Intune-status, aanmeldlogs |
| `local` | De computer waarop JorShell draait | Ping, traceroute, DNS, poorttest, Wi-Fi, IP-calculator |
| `network` | Een host, IP, domein of URL | SSL-check, HTTP-diagnose, MX, SPF/DMARC |
| `device` | Een ander Windows-apparaat (de pc van de gebruiker) | Outlook-profiel, printerwachtrij, eventlog, VPN-client |

Uitvoering op `device` in stappen (fase 6), van eenvoudig naar ingrijpend:
1. **JorShell Collector**: een klein, ondertekend diagnoseprogramma/script dat de gebruiker (of jij tijdens Quick Assist) start. Het verzamelt diagnosegegevens alleen lezend in een zip die je in JorShell importeert in een dossier. Geen netwerkverbinding vanuit de Collector, geen agent die blijft draaien.
2. **Intune**: diagnose via Intune-remediations of device scripts (asynchroon; resultaat later ophalen).
3. **PowerShell Remoting / WinRM** binnen een domein, voor wie dat heeft.

Ontwerp het manifest, de runner en de UI vanaf fase 1 voor alle vier de targets, ook al komt `device` pas later.

---

## 3. Fase 0 — Vangnet vóór elke wijziging (verplicht)

Voordat er iets van het platform verandert:
1. **Bevries de huidige stand:** tag de huidige versie, maak een `stable`-branch en een bèta-releasekanaal (updater: kanaal kiezen in instellingen; standaard stabiel). Nieuwe werkruimtes gaan eerst alleen naar bèta.
2. **Feature flags:** een eenvoudig mechanisme (`config/jorshell.json` → `features`) waarmee nieuwe werkruimtes aan/uit kunnen. Standaard uit in stabiel.
3. **Karakteriseringstests:** leg het huidige gedrag vast voordat je refactort:
   - API-contracttests voor alle bestaande routes (request/response-vorm);
   - Pester-tests voor manifest-loader, runner-protocol, preview-binding, audit;
   - **Playwright end-to-end-tests** voor de kernflows: tenant kiezen, leesactie draaien + export, wijzigende actie preview → uitvoeren, assessment openen, onboarding-preview. Met gemockte backend-responses waar nodig.
   - Frontend: ESLint + Prettier toevoegen, en Vitest voor logica.
4. **Migratiebeleid:** elke wijziging aan config- of dataformaat krijgt een versienummer, een automatische migratie met back-up vooraf, en een test die oude bestanden migreert. Rollback naar de vorige app-versie moet blijven werken (oude versie leest de back-up).

Klaar als: alle bestaande checks groen, nieuwe e2e-tests groen op de huidige versie, bèta-kanaal werkt.

---

## 4. Fase 1 — Platform generaliseren (zonder zichtbare verandering)

1. **Manifest v2, achterwaarts compatibel**
   - Nieuw veld `"target": ["tenant"|"local"|"network"|"device"]` (standaard `["tenant"]` als het ontbreekt, zodat alle 37 bestaande acties ongewijzigd geldig blijven).
   - Nieuw veld `"kind": "action"|"tool"|"check"` (standaard `action`).
   - `"network": { "destinations": "target" | ["login.microsoftonline.com", …] }` — welke externe bestemmingen een tool mag benaderen.
   - `"elevation": "none"|"required"` — tools die admin nodig hebben (bijv. netwerkstack resetten).
   - Schema-validatie voor v1 én v2; de loader meldt welke versie een manifest heeft.
2. **Runner:** ondersteuning voor `local`- en `network`-runs zonder tenantverbinding. Een tool-run krijgt een `JorContext` zonder tokens. Bestaand gedrag voor `tenant` onveranderd.
3. **Elevation:** JorShell blijft zonder adminrechten draaien. Een actie met `elevation: required` start een apart verhoogd `pwsh`-proces via UAC voor alleen die run, met dezelfde preview-/auditflow. Nooit de hele app verhoogd.
4. **Gedeeld resultaatmodel voor diagnoses** (naast het bestaande tabelresultaat):
   ```json
   { "check": "dns.resolve", "target": "mail.klant.nl", "status": "Pass|Warning|Fail|Error|Info",
     "summary": "In gewone taal wat er gevonden is.",
     "evidence": { "…": "ruwe gegevens" }, "durationMs": 120 }
   ```
5. **Dossiers (datamodel):** een dossier heeft id, titel, ticketnummer, klant (optioneel tenant), gebruiker, apparaat, status, notities, en gekoppelde runs/diagnoses/bevindingen. Elke run kan aan een dossier gehangen worden.
6. **Opslag:** beoordeel of runs, audit, dossiers en diagnoseresultaten naar **SQLite** moeten (één lokaal bestand, transacties, zoeken) in plaats van losse JSON/JSONL. Lever een advies met migratieplan; voer pas uit na mijn akkoord. Auditlog blijft in elk geval append-only en manipulatiebestendig (hash-keten).
7. **Navigatie voorbereiden:** de zijbalk krijgt werkruimtes, maar zolang de feature flags uit staan ziet de gebruiker exact de huidige app.

Klaar als: alle tests uit fase 0 nog steeds groen, bestaande gebruikers merken niets.

---

## 5. Fase 2 — IT Toolbox

Implementeer tools als acties met `kind: "tool"`, in PowerShell/.NET (**geen** samengestelde shell-strings: gebruik `System.Net.NetworkInformation.Ping`, `System.Net.Dns`/`Resolve-DnsName`, `TcpClient`, `SslStream`, `HttpClient`, zodat er geen command-injection mogelijk is). Elke tool: invoervalidatie, time-outs, annuleerbaar, resultaat in gewone taal + ruwe gegevens, kopieerknop "Voor in ticket".

### 2a. Gevraagd
| Tool | Minimale inhoud |
|---|---|
| **IP-calculator** | IPv4 én IPv6, CIDR ↔ subnetmasker, netwerk/broadcast, bruikbare hosts, range, wildcard, "past dit IP in dit subnet?", subnet opsplitsen (VLSM) |
| **DNS lookup** | A, AAAA, CNAME, MX, TXT, NS, SOA, SRV, PTR, CAA; keuze resolver (systeem, 1.1.1.1, 8.8.8.8, 9.9.9.9, autoritatieve NS); TTL tonen; **vergelijking tussen resolvers** (propagatie) |
| **MX lookup** | MX met prioriteit, per MX: IP, PTR, bereikbaarheid poort 25 (waar toegestaan), herkenning provider (Exchange Online, Google, spamfilter) |
| **Ping** | Aantal, interval, pakketgrootte, IPv4/6; verlies, min/gem/max, **jitter**; live grafiek |
| **Traceroute** | Hops met latency, PTR, eventueel ASN; herkenning waar het misgaat |
| **TCP-poortdiagnose** | Eén of enkele poorten op één doel, open/dicht/gefilterd, banner waar veilig; voorinstellingen (RDP, SMB, HTTPS, SMTP, SIP, VPN) |
| **Lokale netwerkdiagnose** | Adapters, IP/gateway/DNS, DHCP-lease, gateway bereikbaar, DNS werkt, internet bereikbaar, proxy/WPAD, VPN-adapters actief, MTU |
| **Wi-Fi-diagnose** | SSID, BSSID, band/kanaal, signaal (dBm/%), linksnelheid, beveiliging, roaming; overzicht netwerken in de buurt (`netsh wlan`); WLAN-rapport genereren en samenvatten |
| **SSL-certificaatcheck** | Keten, geldigheid/verloopdatum, SAN's, issuer, protocolversies/ciphers, hostname-match, OCSP/CRL waar mogelijk, ontbrekende tussencertificaten |
| **HTTP-diagnose** | Statuscode, redirects-keten, response-tijden (DNS/connect/TLS/TTFB), headers, security-headers, HSTS |

### 2b. Aanvullingen (prioriteit in deze volgorde)
1. **E-mailauthenticatie-check**: SPF (inclusief telling van DNS-lookups, max 10), DKIM (selectors voor Exchange Online `selector1/selector2` en gangbare), DMARC (beleid, rua/ruf), MTA-STS, TLS-RPT, BIMI. Met advies.
2. **NDR-/foutcode-uitleg**: plak een bounce of foutcode (bijv. `5.7.1`, `5.7.233`, `4.4.7`) → betekenis, waarschijnlijke oorzaak, oplossing. Offline database.
3. **Mailheader-analyse**: plak headers → route met vertragingen, SPF/DKIM/DMARC-resultaat, spamscores (SCL/BCL), afzender-IP.
4. **Microsoft 365-connectiviteit**: bereikbaarheid van M365-endpoints (uit de officiële Microsoft 365 endpoint-webservice), proxy-detectie, Teams-mediapoorten (UDP 3478–3481).
5. **VoIP/SIP-diagnose** (belangrijk voor een telefonie-/ICT-bedrijf): SIP SRV/NAPTR-records, SIP OPTIONS-ping naar een SIP-server, latency/jitter/verlies met **MOS-schatting**, NAT-type/SIP-ALG-indicaties, bereikbaarheid RTP-poortbereik, QoS/DSCP-uitleg.
6. **Whois/RDAP** voor domeinen en IP's (registrar, verloopdatum, nameservers).
7. **MTU / path-MTU-test** (relevant voor VPN-problemen).
8. **Wake-on-LAN**, **MAC-fabrikant (OUI, offline)**, **LAN-overzicht** (ARP-tabel + ping-sweep **alleen** van het eigen subnet).
9. **Certificaat-/CSR-tools**: PEM/PFX/CSR uitlezen, CSR maken, PFX ↔ PEM converteren (offline, sleutels verlaten de machine niet).
10. **Kleine hulpjes**: wachtwoord-/wachtzingenerator, Base64/URL encode/decode, JWT decoderen (offline, met waarschuwing dat tokens geheim zijn), tijdzone/epoch-omrekening, NTP-tijdverschil.

### 2c. Verantwoord gebruik
- Netwerkscans alleen op het eigen subnet of op doelen die de gebruiker expliciet bevestigt ("Ik ben gemachtigd om dit doel te testen"). Geen massascans, geen exploits, rate-limits.
- Ook tool-runs komen in het auditlog (doel, tool, tijd, gebruiker), zonder gevoelige inhoud.

UI: een **Toolbox**-werkruimte met zoekbare tegels per categorie (Netwerk, DNS & domein, Mail, Certificaten, VoIP, Hulpmiddelen), favorieten, en recente doelen (per tool onthouden). Elke tool werkt zonder tenantaanmelding.

---

## 6. Fase 3 — Troubleshooting Center: de engine

Bouw eerst de **engine** met 2 voorbeeldrunbooks, pas daarna de inhoud (fase 4).

### 6a. Runbook = declaratief bestand
Runbooks zijn data (YAML of JSON, met JSON-schema), geen code. Zo kun je ze zonder app-release uitbreiden, testen en reviewen. Opslag: `runbooks/<id>/runbook.yaml` + optionele helperscripts.

Een runbook bevat:
- **Metadata:** id, titel, gebied, versie, eigenaar, laatst gecontroleerd, symptomen (zoekwoorden), benodigde targets en rechten.
- **Intake:** vragen aan de beheerder/gebruiker (wie, welk apparaat, sinds wanneer, één of meer gebruikers, op kantoor/thuis, foutmelding) met keuzes.
- **Stappen** (de beslisboom):
  - `check`: automatische diagnose (verwijst naar een tool/check met parameters) **of** `manual`: handmatige controle met instructie en antwoordopties.
  - `evaluate`: regels die de uitkomst omzetten naar vervolgstappen (vertakken).
- **Mogelijke oorzaken:** per oorzaak de bewijzen die ervoor/tegen pleiten, zodat de engine oorzaken kan **rangschikken** op basis van de uitkomsten.
- **Aanbevolen acties:** per oorzaak; kan een bestaande JorShell-actie openen met ingevulde parameters (en dan altijd via de normale preview → uitvoeren-flow), of een handmatige instructie zijn.
- **Verificatie:** stappen die bevestigen dat het probleem opgelost is (vaak dezelfde checks opnieuw).
- **Afronding:** samenvatting en kennisbank-suggestie.

Voorbeeld (verkort):
```yaml
id: outlook.not-connecting
title: Outlook maakt geen verbinding
area: Outlook
version: 1.0.0
symptoms: ["outlook verbinding", "verbinding verbroken", "probeert verbinding te maken"]
targets: [tenant, device, local]
intake:
  - id: scope
    question: Geldt het voor één gebruiker of meerdere?
    options: [een, meerdere]
steps:
  - id: service-health
    check: m365.servicehealth
    params: { service: Exchange }
    next:
      - when: status == Fail
        cause: m365-incident
        goto: verify
      - goto: user-mailbox
  - id: user-mailbox
    check: exchange.mailbox.status
    params: { user: "{{intake.user}}" }
    next:
      - when: evidence.licensed == false
        cause: geen-licentie
      - goto: autodiscover
  - id: autodiscover
    check: dns.autodiscover
    params: { domain: "{{tenant.primaryDomain}}" }
causes:
  - id: geen-licentie
    title: Gebruiker heeft geen Exchange-licentie
    actions:
      - jorAction: entra.licenses.assign
        params: { Users: "{{intake.user}}" }
verify:
  - check: exchange.mailbox.status
    expect: evidence.licensed == true
```
De engine gebruikt een **kleine, veilige expressietaal** voor `when`/`expect` (vergelijkingen, en/of/niet, paden in de evidence). Geen `Invoke-Expression`, geen willekeurige code in runbooks.

### 6b. Engine en UI
- Een runbook-run hoort bij een **dossier** (maak er een aan als er geen is).
- Wizard-UI: links de stappen (gedaan/bezig/open, met status), midden de huidige stap, rechts de **waarschijnlijke oorzaken** die live bijgewerkt worden.
- Automatische checks draaien vanzelf (met toestemming bij `device`/`elevation`); handmatige stappen tonen instructie + antwoordknoppen.
- Terugkeren naar een eerdere stap, stap overslaan (met reden), pauzeren en later hervatten.
- **Rapport** aan het eind: symptomen, uitgevoerde controles met uitkomst, vastgestelde oorzaak, uitgevoerde acties, verificatie. Export als tekst **"Voor in ticket"** (gewoon Nederlands, plakbaar in TopDesk e.d.), HTML en PDF.
- Runbook-tests: per runbook gesimuleerde uitkomsten → verwachte oorzaak (Pester), zodat een gewijzigd runbook niet ongemerkt breekt. Een `Test-JorRunbook` valideert schema, verwijzingen naar checks/acties en onbereikbare stappen.

Voorbeeldrunbooks in deze fase: **Netwerk — "geen internet"** (alleen `local`) en **Outlook — "maakt geen verbinding"** (`tenant` + `local`).

---

## 7. Fase 4 — Runbooks (inhoud)

Elk runbook bevat aantoonbaar: **diagnosestappen, mogelijke oorzaken, aanbevolen acties en verificatiestappen**. Gebruik bestaande checks en acties waar mogelijk (Gebruiker 360°-diagnose, assessment-collectors, Exchange-acties) in plaats van opnieuw te bouwen.

### Gevraagd
| Gebied | Voorbeeldscenario's (minimaal) |
|---|---|
| **Outlook** | Geen verbinding; blijft om wachtwoord vragen; gedeelde mailbox/agenda niet zichtbaar; OST te groot/traag; zoeken werkt niet; mail komt niet aan (→ mailflow) |
| **Netwerk** | Geen internet; traag netwerk; één site/dienst onbereikbaar; DNS-problemen; IP-conflict |
| **Printer** | Printer offline; wachtrij hangt (spooler); verkeerde driver; scan-naar-mail/map werkt niet; Universal Print/Printix-specifiek |
| **Windows** | Traag systeem; opstartproblemen/BSOD (minidump-samenvatting); Windows Update faalt; schijf vol; profielproblemen |
| **Intune** | Apparaat niet compliant; inschrijving mislukt; app installeert niet (Win32-logs, IME); beleid komt niet binnen; Autopilot faalt |
| **Teams** | Kan niet aanmelden; geluid/beeld slecht (mediapoorten, kwaliteit); vergadering joinen lukt niet; telefonie werkt niet |
| **VPN** | Verbindt niet (FortiClient/SonicWall/Always On VPN); verbindt maar geen toegang tot resources (routes/DNS/split tunnel); valt steeds weg (MTU); MFA/Duo-problemen |
| **VoIP** | Eenzijdig geluid; gesprekken vallen weg; slechte kwaliteit (jitter/verlies, QoS); toestel registreert niet (SIP); doorschakelen/wachtrij werkt niet |

### Aanvullingen
| Gebied | Waarom |
|---|---|
| **Aanmelden & MFA** | Meest voorkomende ticket; Gebruiker 360°-diagnose is de basis (CA-blokkade, vergrendeld, MFA-registratie, risk) |
| **Mailflow** | Mail komt niet aan / gaat niet weg: message trace, NDR-uitleg, transportregels, SPF/DMARC, connectors |
| **OneDrive & SharePoint** | Synchronisatie stopt, bestanden vergrendeld, toegang geweigerd, delen extern |
| **Bestanden & rechten (on-prem)** | Netwerkschijf ontbreekt, toegang geweigerd, NTFS/share-rechten, GPO-drive mappings |
| **Remote Desktop / AVD** | Kan niet verbinden, traag, sessiehost, scaling plan |
| **Certificaten & domeinen** | Certificaat verlopen/ongeldig, domein verlopen, DNS-wijziging werkt niet |
| **Firewall** | Dienst onbereikbaar van buitenaf, port forwarding, SonicWall/FortiGate-specifieke checks (later: config-import en regelreview) |
| **Back-up** | Back-up mislukt (Veeam-veelvoorkomend), restore-test |
| **Nieuwe medewerker / vertrek** | Koppeling naar bestaande on-/offboarding-workflows |

Prioriteer de volgorde op werkelijk ticketvolume (vraag mij om een export van ticketcategorieën als die beschikbaar is). Lever eerst 1 runbook per gebied volledig af voordat je per gebied verdiept.

---

## 8. Fase 5 — Dossiers, kennisbank en Start

- **Dossiers-werkruimte:** lijst (open/gesloten, klant, ticketnummer), detail met tijdlijn van alle runs/diagnoses/acties/notities, rapport genereren.
- **Kennisbank:** artikel aanmaken vanuit een afgerond dossier (probleem, oorzaak, oplossing, gekoppeld runbook), zoeken, tags per klant/gebied. Runbooks kunnen naar kennisbankartikelen verwijzen. Lokaal, export/import als Markdown om met het team te delen.
- **Globale zoekbalk (Ctrl+K)** doorzoekt acties, tools, runbooks (op symptoom!), dossiers, kennisbank, gebruikers.
- **Start-scherm** per werkruimte: M365 zoals nu; daarnaast "Open dossiers", "Recente diagnoses", "Snelle tools".

---

## 9. Fase 6 — Diagnose op het apparaat van de gebruiker

In deze volgorde, elk afzonderlijk af te ronden:
1. **JorShell Collector**: ondertekend, alleen-lezen, draagbaar (geen installatie, geen adminrechten nodig voor de basis), verzamelt per gekozen gebied (netwerk, Outlook, printer, Windows, Intune, Teams, VPN) een zip met: systeeminfo, adapters/IP/DNS, relevante eventlogs, Outlook-/Teams-/IME-logs, `dsregcmd /status`, `gpresult`, printerwachtrijen, VPN-clientstatus. Toon de gebruiker vooraf wat er verzameld wordt; filter secrets. JorShell importeert de zip in een dossier en voert de runbook-checks op die gegevens uit.
2. **Intune**: diagnose via on-demand remediations/device scripts met resultaat terug in het dossier.
3. **WinRM/PowerShell Remoting** voor domeinomgevingen.

---

## 10. Fase 7 — Integraties (later, alleen ontwerp tenzij ik akkoord geef)
- Ticketsysteem (TopDesk en de PSA die mijn werkgever gebruikt): dossier koppelen aan ticket, rapport als notitie terugschrijven. Ontwerp een adapterlaag; bouw pas na akkoord.
- Firewall-API's (SonicWall, FortiGate) voor read-only checks.

---

## 11. Niet-functionele eisen (gelden voor alles)

- **Niets breekt:** elke fase eindigt met alle bestaande tests + e2e groen, en een handmatige check van de kernflows op een testtenant.
- **Achterwaarts compatibel:** bestaande manifests, config, data, API-routes en consolecommando's blijven werken. Nieuwe API's onder eigen paden (`/api/tools/…`, `/api/runbooks/…`, `/api/cases/…`).
- **Feature flags + bèta-kanaal** voor alle nieuwe werkruimtes tot ze stabiel zijn.
- **Beveiliging:** geen shell-string-constructie met gebruikersinvoer; invoervalidatie op elk veld (hostnames, IP's, poorten); time-outs; geen gevoelige data in logs; elevation alleen per run; runbooks bevatten geen uitvoerbare code buiten verwijzingen naar bestaande checks/acties.
- **Performance:** toolbox-tools reageren binnen 1 s met eerste resultaat (streaming), runbooks laden direct; opstarttijd van de app mag niet toenemen (meten).
- **UX:** zelfde design-tokens en componenten als de rest van de app; resultaten in gewone Nederlandse taal met ruwe gegevens uitklapbaar; overal "Kopieer voor ticket".
- **Toegankelijkheid:** WCAG 2.2 AA.
- **Documentatie:** per tool en runbook een korte uitleg; ontwikkelaarsdocs voor "een tool toevoegen" en "een runbook schrijven" (met template en `New-JorRunbook`).
- **Tests:** per tool unit-tests met gemockte netwerkresultaten; per runbook simulatietests; e2e voor toolbox en een volledige runbook-doorloop.

---

## 12. Fasering

| Fase | Inhoud | Klaar als… |
|---|---|---|
| **0** | Vangnet: tag/stable-branch, bèta-kanaal, feature flags, karakteriseringstests, e2e (Playwright), ESLint/Vitest, migratiebeleid | Alles groen op huidige versie; bèta-kanaal werkt |
| **1** | Platform: manifest v2 (target/kind/network/elevation), runner voor local/network, elevation per run, diagnoseresultaatmodel, dossier-datamodel, opslagadvies (SQLite), navigatie achter flags | Geen zichtbare verandering; alle tests groen |
| **2** | Toolbox: 10 gevraagde tools + aanvullingen 1–5 | Toolbox bruikbaar in bèta |
| **3** | Troubleshooting-engine + 2 voorbeeldrunbooks + rapport "Voor in ticket" | Volledige doorloop werkt incl. actie via preview |
| **4** | Runbooks per gebied (eerst 1 per gebied) | Elk gevraagd gebied heeft ≥ 1 getest runbook |
| **5** | Dossiers, kennisbank, globale zoekfunctie, Start per werkruimte | Ticket van begin tot eind in één dossier |
| **6** | Collector → Intune → WinRM | Diagnose op gebruikersapparaat via Collector |
| **7** | Integraties (ontwerp) | Ontwerpdocument goedgekeurd |

Regels per fase:
- Begin elke fase met een kort plan (welke bestanden, welke risico's voor bestaande functionaliteit, hoe je dat afdekt) en wacht op akkoord.
- Kleine commits, één onderwerp per commit, tests erbij, CHANGELOG bijwerken.
- Twijfel je of iets bestaande functionaliteit raakt: stop en vraag.

**Begin met fase 0: lever eerst het plan voor het vangnet.**
