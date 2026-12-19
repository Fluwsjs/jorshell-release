# Review: spec — Assessment 2.0

Reviewer: GPT-6  
Datum: 2026-12-19

## Bevindingen

### 1. Codebase niet gecontroleerd
- Ernst: moet
- Waar: `docs/specs/003-assessment-uitbreiding/spec.md` en genoemde codebestanden
- Probleem: Ik kon de bestanden in `C:\web\shell` niet lezen: de omgeving blokkeerde het uitvoeren van leescommando’s. Daardoor kan ik niet controleren of de genoemde paden, API-routes, patronen en versies overeenkomen met de code. De onderstaande review is daarom alleen gebaseerd op de aangeleverde spec.
- Voorstel: Laat de review opnieuw uitvoeren in een omgeving met leesrechten voor de repository.
- Besluit:

### 2. Acceptatiecriteria omvatten werk buiten de beschreven implementatiescope
- Ernst: moet
- Waar: Acceptatiecriteria; versie, changelog, platformstatus, kwaliteitsscripts en testtenant
- Probleem: De criteria eisen onder meer versie 0.31.0, een bijgewerkte platformstatus, kwaliteitschecks, een meting van de opstarttijd en akkoord van Jordy op een testtenant. Deze werkzaamheden zijn geen onderdeel van de beschreven productfunctionaliteit en voor het akkoord op de testtenant is een externe actie nodig. Daardoor is onduidelijk wanneer de implementatie als klaar geldt en wie deze stappen uitvoert.
- Voorstel: Wijs eigenaar en moment toe aan deze opleverstappen en splits ze af van de technische acceptatiecriteria. Definieer ook of een implementatie kan worden opgeleverd voordat de testtenantbeoordeling is afgerond.
- Besluit:

### 3. “Volledige” assessment heeft geen eenduidige definitie
- Ernst: moet
- Waar: Deel 1 punt 4; Deel 2, sectie 4; acceptatiecriteria
- Probleem: De spec gebruikt “volledig” voor trendberekening en rapportage, maar legt niet vast wanneer een assessment volledig is. Daardoor kan een gedeeltelijke run, een run met checks in `Error` of `NotApplicable`, of een run waarbij rapportgeneratie faalt verschillend worden behandeld voor trend en score.
- Voorstel: Definieer volledigheid aan de hand van concrete runstatussen en categorieën, en beschrijf afzonderlijk hoe `Error`, `NotApplicable` en mislukte rapportgeneratie daarop van invloed zijn.
- Besluit:

### 4. Regels voor uitzonderingen spreken elkaar tegen en laten combinaties open
- Ernst: moet
- Waar: Deel 2, sectie 3 en 6; frontend-uitzonderingsdialoog
- Probleem: Een uitzondering mag volgens de opslagregels `severity`, `accepted` en `until` in combinaties bevatten, maar de API vereist alleen `severity` of `accepted: true`. De frontend vraagt altijd een reden, maar de spec zegt niet hoe een ernstaanpassing zonder acceptatie wordt opgeslagen of weergegeven, en welke einddatum daarbij hoort. Ook is niet beschreven of een bestaand item volledig wordt vervangen of gedeeltelijk bijgewerkt bij een nieuwe PUT.
- Voorstel: Leg vast welke veldcombinaties geldig zijn, of PUT een volledige vervanging of gedeeltelijke update is, en hoe een ernstaanpassing zonder acceptatie wordt teruggelezen en getoond. Geef `until` alleen betekenis bij acceptatie.
- Besluit:

### 5. Graph-fouten kunnen controles onterecht als niet van toepassing laten gelden
- Ernst: moet
- Waar: Deel 2, sectie 2; Risico’s, “API-endpoints van checks”
- Probleem: De spec staat toe dat endpoint- of licentiefouten via `Resolve-JorCheckError` `NotApplicable` of `Error` opleveren, maar specificeert niet wanneer welke status wordt gebruikt of hoe die fouten in framework-dekking en de rapporttotalen tellen. Een ontbrekende permissie of tijdelijke Graph-storing kan daardoor als een niet-relevante controle worden gepresenteerd.
- Voorstel: Definieer per foutklasse de status, toon foutieve controles herkenbaar in samenvatting en rapport, en sluit ze expliciet uit van framework-totalen. Maak onderscheid tussen ontbrekende licentie, ontbrekende rechten en tijdelijke/API-fouten.
- Besluit:

### 6. Het ontbreken van een bestaand PDF-bestand stuurt ook HTML- en Excel-downloads door PDF-generatie
- Ernst: moet
- Waar: Deel 2, sectie 6
- Probleem: De report-route maakt HTML, Excel én PDF opnieuw zodra `rapport.pdf` ontbreekt, ongeacht het aangevraagde formaat. Als Edge ontbreekt of PDF-generatie faalt, kan daardoor ook een HTML- of Excel-download mislukken, hoewel die formaten beschikbaar zouden moeten blijven.
- Voorstel: Genereer alleen het gevraagde formaat, of behandel fouten per formaat zodat een PDF-fout de HTML- en Excel-download niet blokkeert.
- Besluit:

### 7. Validatie van exception-data dekt niet alle waarden uit de API af
- Ernst: moet
- Waar: Deel 2, sectie 3 en 6; acceptatiecriteria
- Probleem: De servervalidatie noemt wel de `severity`-waarden, maar specificeert geen validatie voor het type en de toegestane waarden van `accepted`, datumparsing en onbekende velden in het request. Ook kan `until` zonder `accepted: true` worden meegestuurd. Dit laat ruimte voor inconsistente opslag en verschillende API-implementaties.
- Voorstel: Definieer schema-validatie voor alle velden, inclusief booleans, ISO-datum zonder tijdzone, toegestane combinaties en afhandeling van onbekende velden; voeg daarvoor expliciete API-tests toe.
- Besluit:

### 8. De betekenis van “ongeveer 75” en de checklijst is niet toetsbaar
- Ernst: moet
- Waar: Deel 1, uitkomst en punt 1; Deel 2, sectie 2; acceptatiecriteria
- Probleem: De tabellen bevatten 9 CA-, 8 Exchange-, 9 identiteits- en 4 Intune-checks (30 nieuw), wat met 45 bestaande checks 75 oplevert. De criteria verwijzen echter naar “minus de ... als Niet gebouwd genoteerde” checks, terwijl niet vastligt wanneer een check als niet gebouwd mag worden weggelaten of wie dat accepteert. Daarmee is het verwachte aantal en de vereiste dekking niet stabiel.
- Voorstel: Maak een definitieve lijst met verwachte IDs en expliciteer welke checks alleen na gemotiveerde documentatie mogen vervallen en wie dat besluit neemt.
- Besluit: