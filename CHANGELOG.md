# Wijzigingen

Elke versie die je uitbrengt krijgt hier een kopje `## <versie>`. De tekst eronder zien
collega's in JorShell voordat ze bijwerken.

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
