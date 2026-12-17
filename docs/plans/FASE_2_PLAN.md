# Fase 2: IT Toolbox — plan

- **Status:** voorstel van 2026-12-17, wacht op akkoord van Jordy.
- **Branch:** `platform/fase-2-toolbox`, vanaf `main` @ `4e4075f` (fase 1).
- **Bron:** master prompt §5, startprompt §3, ADR 0004 (manifest v2) en 0005 (elevation).

## Doel

Een bruikbare Toolbox in het bètakanaal:

- de tien gevraagde tools (§2a);
- de aanvullingen 1 tot en met 5 (§2b): mailauthenticatie, NDR-uitleg, mailheaders,
  M365-connectiviteit en VoIP/SIP;
- elk met invoercontrole, tijdslimiet, annuleren, een resultaat in gewone taal met ruwe gegevens,
  en "Kopieer voor ticket".

Stabiel merkt niets: flag `toolbox` gaat alleen in bèta aan. Voor stabiel komt dat pas na een
promotie.

## Voorstel: drie leveringen, met elk een stop voor akkoord

| Levering | Inhoud | Waarom zo |
|---|---|---|
| **2.1 Fundament en vier tools** | Module `JorShell.Toolbox` met hulpfuncties, de Toolbox-werkruimte (tegels, zoeken, favorieten, recente doelen, resultaatweergave, Kopieer voor ticket, de bevestiging "Ik ben gemachtigd"). Tools: IP-calculator, DNS lookup, TCP-poortdiagnose, HTTP-diagnose. | Alles wat elke tool nodig heeft eerst, getest met vier tools van verschillende soort (offline, DNS, TCP, HTTP). |
| **2.2 De andere zes tools** | Ping (live), traceroute, MX lookup, SSL-certificaatcheck, lokale netwerkdiagnose, Wi-Fi-diagnose. | Hierin zitten de lastige onderdelen: live resultaten, Windows-API's en adminrechten. |
| **2.3 Aanvullingen 1–5** | E-mailauthenticatie, NDR-uitleg, mailheader-analyse, M365-connectiviteit, VoIP/SIP. | De meeste inhoud en bronnen (RFC's, Microsoft-documentatie). Elke uitleg krijgt `references`, en een twijfelgeval wordt "te verifiëren". |

## A. Module `JorShell.Toolbox` — *backend-engineer, security*

- **Laden:** alleen in het runproces van een tool, nooit in de Pode-runspaces. Dat is de regel
  voor de opstarttijd; ik meet hem na elke levering.
- **Hulpfuncties** die het doel altijd eerst controleren (`Assert-JorToolDestination`). Elk heeft
  een tijdslimiet en stopt bij annuleren:
  - `Resolve-JorDns`: kiest de resolver (systeem, 1.1.1.1, 8.8.8.8, 9.9.9.9 of de
    autoritatieve NS), via `Resolve-DnsName -Server` (zie vraag 3);
  - `Test-JorTcpPort` (TcpClient);
  - `Invoke-JorHttpProbe` (HttpClient, met de tijd voor DNS, connect, TLS en het eerste byte;
    redirects stap voor stap);
  - `Get-JorTlsCertificate` (SslStream);
  - `Send-JorPing` (Ping).
- **Geen** `Invoke-WebRequest`, `Start-Process` of tekst als code. De loader dwingt dat al af
  (ADR 0004).
- **Pauzes tussen pogingen:** ping maximaal 1 pakket per 100 ms en maximaal 100 pakketten,
  traceroute maximaal 30 hops, poorttest maximaal 10 poorten per run.

## B. De Toolbox-werkruimte — *frontend-engineer, UX*

- Tegels per categorie (Netwerk, DNS & domein, Mail, Certificaten, VoIP, Hulpmiddelen), met
  zoeken en favorieten. Het patroon is dat van Alle acties.
- Het formulier gebruikt de bestaande `ParameterField`. Nieuw zijn de veldtypes host, ip, cidr,
  url en port, met dezelfde controle in de browser als op de server.
- **Recente doelen per tool**, in de browser bewaard (localStorage, maximaal 10), nooit op de
  server.
- **Resultaat:**
  - een lijst met checks: status, samenvatting en uitklapbare ruwe gegevens;
  - de bestaande tabel en export blijven beschikbaar;
  - **Kopieer voor ticket** geeft platte tekst: tool, doel, tijd, per check de status en de
    samenvatting. Ruwe gegevens gaan er niet in.
- **Live resultaten** (ping, traceroute): de bestaande live log met per regel een check-event.
  Een grafiek voor ping komt in 2.2.
- **Bevestiging** "Ik ben gemachtigd om dit doel te testen" bij tools die verkeer naar een
  extern doel sturen. Dat zijn de poorttest, SIP OPTIONS en de ping-sweep, maar niet DNS of
  HTTP naar een publieke website. De bevestiging gaat mee in de run en de audit.
- **Lui geladen** (zoals fase 1) en met WCAG 2.2 AA: toetsenbord, focus, contrast, en
  aria-live voor live resultaten.

## C. De tools — *network/security engineer*

Per tool: de manifest met `references`, het script in `actions/tool.*`, unittests met gemockte
netwerkantwoorden (geen echt netwerk in CI) en een korte uitleg.

| Tool | Opmerkingen |
|---|---|
| IP-calculator | Offline. IPv4 en IPv6, VLSM. Vergelijk met eigen testwaarden uit de RFC's. |
| DNS lookup | Alle gevraagde recordtypes, TTL en een vergelijking tussen resolvers. |
| MX lookup | Provider herkennen via een offline lijst (Exchange Online, Google, bekende spamfilters). Poort 25 is vaak dicht bij de provider van de beheerder; dat staat dan in gewone taal in het resultaat. |
| Ping | IPv4/6, grootte, interval, jitter (RFC 3550-stijl, gemiddeld verschil). |
| Traceroute | Ping met oplopende TTL, zonder adminrechten. ASN: zie vraag 4. |
| TCP-poortdiagnose | Open, dicht of gefilterd (geen antwoord binnen de tijdslimiet). Voorinstellingen. Een banner alleen bij SMTP, FTP en SSH, en alleen de eerste regel. |
| Lokale netwerkdiagnose | .NET `NetworkInterface`, gateway- en DNS-test, proxy/WPAD via WinHTTP, VPN-adapters, MTU. |
| Wi-Fi-diagnose | Zie vraag 2. |
| SSL-certificaatcheck | Keten, SAN's, verloopdatum, hostname, protocollen (TLS 1.0–1.3 apart geprobeerd), ontbrekende tussencertificaten. OCSP/CRL via de keten van .NET, gemarkeerd als "waar mogelijk". |
| HTTP-diagnose | Redirectketen, tijden, headers en security-headers met advies. |
| Aanvullingen 1–5 | In levering 2.3, met bronnen per uitleg (RFC 7208, 6376, 7489, 8461 en 8460, Microsoft-documentatie voor NDR-codes en de M365 endpoint-webservice). |

## Risico's en afdekking

| Risico | Afdekking |
|---|---|
| Opstarttijd stijgt (meer manifests om te laden) | Meten na elke levering. Stijgt het, dan krijgt de loader een cache op de wijzigtijd van de bestanden. |
| Tools gaan naar ongewenste doelen | `Assert-JorToolDestination`, de statische controle in de loader, de bevestiging en de pauzes tussen pogingen. Test: een tool probeert een niet-toegestaan doel en faalt. |
| Ongeldige of kwaadwillige invoer | `ConvertTo-JorTargetValue` (fase 1), plus tests met injectiestrings per tool. |
| CI heeft geen netwerk naar buiten (of mag dat niet nodig hebben) | Alle tooltests met gemockte antwoorden. Een handmatige rooktest per tool tegen echte doelen staat in de testlijst voor jou. |
| Stabiele gebruikers zien de Toolbox | Flag `toolbox` gaat alleen in bèta aan. De contracttest en de e2e-navigatiesnapshot bewaken de stand met flags uit. |
| Geheimen in de ruwe gegevens (headers, JWT) | De geheimenfilter uit fase 1. Kopieer voor ticket neemt geen ruwe gegevens mee. De geheimenzoektest wordt uitgebreid naar tool-runs. |

## Testaanpak

- Per tool: Pester met gemockte netwerkantwoorden, plus fouten: tijdslimiet, geen antwoord,
  ongeldig antwoord.
- **Contract:** `/api/tools` met de echte tools.
- **Playwright:** een tool kiezen, invullen, starten, het resultaat zien, Kopieer voor ticket en
  de recente doelen.
- **Handmatig (jij):** elke tool een keer tegen een echt doel, Wi-Fi op je laptop, en de
  verhoogde WLAN-rapport-run.

## Klaar als (per levering)

- Alle tests groen, ook die van fase 0 en 1.
- De opstarttijd is niet gestegen.
- De Toolbox werkt in bèta, en stabiel is ongewijzigd.
- CHANGELOG en de status zijn bijgewerkt.

## Vragen aan Jordy (max 5)

1. **Akkoord met drie leveringen** (2.1, 2.2, 2.3), met elk een stop voor akkoord? *Advies: ja.*
2. **Wi-Fi:** `netsh wlan` (eenvoudig, maar de uitvoer verschilt per Windows-taal) of de
   Native Wifi API `wlanapi.dll` (taalonafhankelijk, meer code)? Het WLAN-rapport vraagt
   adminrechten en loopt dan via UAC (ADR 0005).
   *Advies: wlanapi voor de gegevens, netsh alleen voor het rapport.*
3. **DNS-resolver kiezen:** `Resolve-DnsName -Server` (Windows-cmdlet, ingebouwd) of een eigen
   kleine DNS-client?
   *Advies: `Resolve-DnsName -Server`, dus geen eigen protocolcode. De eigen client alleen als
   CAA of de TTL per resolver ermee niet lukken.*
4. **ASN bij traceroute:** dat vraagt een externe bron, zoals Team Cymru via DNS of RDAP.
   *Advies: optioneel, standaard uit, met de bron in het manifest.*
5. **Bèta aan:** mag flag `toolbox` na levering 2.1 in het bètakanaal aan, zodat je de
   Toolbox in een bètaversie kunt testen? Een bèta uitbrengen blijft jouw opdracht.
