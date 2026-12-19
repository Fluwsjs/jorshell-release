# Review: spec — Assessment 2.0 (003-assessment-uitbreiding)

Reviewers: Claude (subagent, met toegang tot de codebase) en GPT (via codex; kon de repository niet lezen
en beoordeelde alleen de spec, eigen bevindingen in `review-spec.gpt.md`)
Datum: 2026-12-19

Bevindingen die beide reviewers vonden, zijn samengevoegd en gemarkeerd met **[beide]**.

## Bevindingen

### 1. De scope is te groot voor één levering
- Ernst: moet
- Waar: Deel 1 "In scope", heel Deel 2
- Probleem: checks + metadata, uitzonderingen, score/trend en een nieuw rapport (HTML, print, PDF, Excel, opnieuw maken) zijn vier leveringen. Een fout in de rapporten houdt de checks tegen.
- Voorstel: drie leveringen, elk een eigen versie.
- Besluit: overgenomen (keuze Jordy): 0.31 checks en metadata; 0.32 uitzonderingen, score, framework, trend en frontend; 0.33 rapporten. Eén spec met drie fasen en criteria per fase.

### 2. Wanneer een rapport opnieuw gemaakt wordt, is tegenstrijdig; een PDF-fout blokkeert HTML/Excel **[beide]**
- Ernst: moet
- Waar: Deel 1 punt 8; §6 report-route
- Probleem: Deel 1 zegt "elk oud rapport opnieuw", §6 alleen "als `rapport.pdf` ontbreekt". Een oude HTML blijft dan oud; zonder Edge wordt bij elke PDF-vraag alles opnieuw gebouwd en volgt toch een 500. HTML/Excel hangen af van de PDF.
- Voorstel: een marker (`reportVersion`) die bepaalt of HTML/Excel opnieuw moeten; fouten per formaat.
- Besluit: overgenomen: `reportVersion = 2` in `assessment.json`; HTML/Excel opnieuw als die ontbreekt of lager is, voor elk formaat; PDF alleen bij `format=pdf` als `rapport.pdf` ontbreekt. Een PDF-fout raakt HTML/Excel niet. Criterium toegevoegd.

### 3. Opnieuw maken in de server botst met de request-timeout; bewering over opstarttijd klopt niet
- Ernst: moet
- Waar: §5 PDF, §6, Risico's "Opstarttijd"; `JorShell.Core.psm1:10`
- Probleem: Pode breekt een request na 30 s af, Edge krijgt 60 s. Core dot-sourcet alle `Private/*.ps1` (gecontroleerd), dus de rapportcode laadt wél bij de serverstart.
- Voorstel: Edge-limiet onder de timeout; bewering weghalen en meten.
- Besluit: overgenomen: Edge-limiet 25 s; bewering vervangen door "laadt mee bij de start; meet tegen 0.30".

### 4. Edge-aanroep: aanhalingstekens, URI, procesboom
- Ernst: moet
- Waar: §5 PDF
- Probleem: `Start-Process -ArgumentList` zet geen aanhalingstekens om paden met spaties; de `file:///`-URI moet geëncodeerd zijn; na een time-out blijven kindprocessen de tijdelijke map vergrendelen.
- Voorstel: paden zelf quoten, `([uri]$path).AbsoluteUri`, `-PassThru` + `WaitForExit` + `Kill($true)`, opruimfout alleen loggen; test met een spatie in het pad.
- Besluit: overgenomen.

### 5. `New-JorFinding` ontbreekt
- Ernst: moet
- Waar: §1; `Invoke-JorCheck.ps1`, `New-JorFinding.ps1`
- Probleem: `Invoke-JorCheck` splat naar `New-JorFinding`, dat de nieuwe sleutels niet kent: elke check faalt.
- Voorstel: `New-JorFinding` krijgt optionele `-Tags`, `-Effort`, `-Impact`.
- Besluit: overgenomen.

### 6. Geen Core-laag voor uitzonderingen
- Ernst: moet
- Waar: §3, §6
- Probleem: niet vastgelegd waar lezen, valideren, schrijven en audit komen; risico op dubbele validatie.
- Voorstel: `Get-/Set-/Remove-JorAssessmentException` in Core (patroon `Set-JorRoleTemplate`), dunne handler met het bestaande `problems`-formaat.
- Besluit: overgenomen.

### 7. PUT-semantiek, veldcombinaties, kapot bestand bij schrijven, `updatedBy` **[beide]**
- Ernst: moet
- Waar: §3, §6
- Probleem: vervangen of samenvoegen? `accepted: true` zonder `until`? `until` zonder `accepted`? Onbekende velden? PUT op een kapot bestand kan alle uitzonderingen wissen. Bron van `updatedBy` onbekend.
- Voorstel: volledige vervanging; vaste combinaties; kapot bestand → 500 zonder schrijven; `updatedBy` = `(Get-JorIdentity).User`.
- Besluit: overgenomen, met criteria.

### 8. Wat accepteren doet buiten de score
- Ernst: moet
- Waar: Deel 1 punt 3; §3, §4; `Compare-JorAssessmentFinding`; `Home.tsx`
- Probleem: acceptatie op een Pass haalt die uit de score; vergelijking en dashboard tonen geaccepteerde Fails als open; knopzichtbaarheid onbepaald.
- Voorstel: acceptatie alleen voor Fail/Warning; keuze voor dashboard en vergelijking.
- Besluit: overgenomen: acceptatie geldt alleen bij Fail/Warning; knop alleen daar. Dashboard telt geaccepteerde apart (keuze Jordy): `counts` blijft, `summary.accepted` erbij, "Niet in orde" = Fail+Warning min geaccepteerd. Vergelijking houdt ze, met badge **Geaccepteerd**.

### 9. Huisstijlvalidatie spreekt `Get-JorConfig` tegen
- Ernst: moet
- Waar: §5 Huisstijl; `Get-JorConfig.ps1:61-88`
- Probleem: `Get-JorConfig` gooit bij ongeldige waarden (gecontroleerd); dat patroon volgen maakt de app onbruikbaar door een tikfout in een kleur.
- Voorstel: `report` ruw doorgeven, valideren in de rapportcode.
- Besluit: overgenomen.

### 10. Rollbacktest werkt met 0.26, niet 0.30
- Ernst: moet
- Waar: Acceptatiecriteria; `tests/JorShell.Rollback.Tests.ps1`
- Probleem: de test gebruikt tag `v0.26.0`; er is geen tag `v0.30.0` (gecontroleerd).
- Voorstel: bestaande 0.26-test uitbreiden, of tag zetten.
- Besluit: overgenomen: bestaande 0.26-test uitbreiden met een nieuw assessment en een uitzonderingenbestand.

### 11. Excel-eisen spreken elkaar tegen
- Ernst: moet
- Waar: §5 Excel; criterium "precies de tabbladen"
- Probleem: Vergelijking ontbreekt nu zonder vorig assessment; Samenvatting past niet als één Excel-tabel; bron van Uitzonderingen onduidelijk; lege tabellen.
- Voorstel: altijd zes tabbladen met lege-tekst; Samenvatting uitgezonderd van de tabelregel; Uitzonderingen = momentopname.
- Besluit: overgenomen.

### 12. CIS v7.0.0-tags niet te verifiëren
- Ernst: moet
- Waar: §1 `-Tags`; Research; Risico's
- Probleem: de benchmarktekst vereist registratie, Maester gebruikt een oudere nummering; een ontwikkelaar kan geen CIS-tag onderbouwen. ID-13 is strenger dan CIS.
- Voorstel: bron vastleggen of CIS uitstellen; Pass-criterium moet met het framework overeenkomen.
- Besluit: overgenomen (keuze Jordy): voorlopig alleen SCuBA-tags. Het tagpatroon staat CIS toe voor later; framework-blok en filter tonen alleen frameworks met getelde findings. Tag alleen als het Pass-criterium overeenkomt met de baseline.

### 13. EXO-09 en EXO-10 zonder Defender-licentie
- Ernst: moet
- Waar: §2 Exchange
- Probleem: `Get-ATPProtectionPolicyRule` bestaat zonder licentie niet → Error; EXO-10 zegt niet wat er gebeurt bij een onbekende licentie.
- Voorstel: ATP-deel alleen bij `Features['DefenderO365'] -ne $false` en als het cmdlet bestaat; test zonder licentie.
- Besluit: overgenomen.

### 14. Checkdefinities die tot aannames dwingen
- Ernst: moet
- Waar: §2 tabellen (ID-14, ID-18, CA-09/11, INT-08, ID-19)
- Probleem: `isSsprEnabled` vs. `isSsprRegistered`, "actieve leden", `$null`-gedrag, MFA-definitie, LAPS-sjabloon, "bevoorrecht".
- Voorstel: per punt een keuze.
- Besluit: overgenomen: MFA via `Test-AssessmentCaRequiresMfa`; bevoorrecht via `Get-AssessmentAdmin` (zoals ID-02); ID-14 `isSsprRegistered` onder ingeschakelde leden, Error bij `$null`; ID-18 `$null` = niet-verlopend; INT-08 sjabloon-ID uit Learn, genoteerd in `docs/assessment-frameworks.md`.

### 15. "Nieuwe controles"-opmerking mist `version` van het vorige assessment
- Ernst: suggestie
- Waar: Risico's; `ConvertTo-JorAssessmentSummary`
- Probleem: `summary.json` en `comparison` bevatten geen `version`.
- Voorstel: `version` in `summary.json` (additief).
- Besluit: overgenomen.

### 16. Datum en tijdzone van `until`
- Ernst: suggestie
- Waar: §3
- Probleem: geen tijdzone vastgelegd; rond middernacht verschuift een acceptatie.
- Voorstel: lokale datum; "tot en met" inclusief.
- Besluit: overgenomen.

### 17. Frontend: plaats van het tabblad, bestaande componenten, optionele types
- Ernst: suggestie
- Waar: §7; `ui.tsx` (`Dialog`, `Sparkline`)
- Probleem: `AssessmentView` heeft geen tabbladen; `Dialog` en `Sparkline` bestaan al (gecontroleerd); verplichte types op oude data.
- Voorstel: componenten noemen, plaats vastleggen, velden optioneel typen.
- Besluit: overgenomen.

### 18. "Atomair" klopt niet met `Save-JorAssessment`
- Ernst: suggestie
- Waar: §5 Opslag; `JorAssessment.ps1:363-368`
- Probleem: schrijft nu direct; gelijktijdig opnieuw maken kan bestanden half schrijven.
- Voorstel: via tijdelijk bestand + vervangen.
- Besluit: overgenomen.

### 19. Codebase niet gecontroleerd (GPT)
- Ernst: moet
- Waar: hele spec
- Probleem: GPT kon de repository niet lezen.
- Voorstel: opnieuw met leesrechten.
- Besluit: afgewezen: de Claude-subagent controleerde de code; de codeclaims hierboven zijn nagekeken.

### 20. Opleverstappen tussen de acceptatiecriteria (GPT)
- Ernst: moet
- Waar: Acceptatiecriteria (versie, status, akkoord Jordy)
- Probleem: onduidelijk wanneer de implementatie klaar is als Jordy's akkoord nodig is.
- Voorstel: opleverstappen apart.
- Besluit: deels overgenomen: per fase een kopje "Oplevering" met versie, CHANGELOG, status en meting (vaste werkwijze); Jordy's akkoord op het rapport alleen in fase 3, ná de technische criteria.

### 21. "Volledig assessment" niet gedefinieerd (GPT)
- Ernst: moet
- Waar: §4 trend
- Probleem: wanneer is een assessment volledig?
- Voorstel: definiëren.
- Besluit: overgenomen: volledig = `partial` is false (bestaand veld). Checks met Error of NotApplicable maken een assessment niet gedeeltelijk.

### 22. Status van Graph-fouten en framework-totalen (GPT)
- Ernst: moet
- Waar: §2; Risico's
- Probleem: wanneer NotApplicable vs. Error, en hoe ze tellen.
- Voorstel: per foutklasse vastleggen.
- Besluit: afgewezen: dat doet `Resolve-JorCheckError` al (bestaand gedrag); framework-totalen tellen alleen Pass/Warning/Fail en niet-gecontroleerde checks staan apart met reden (§5). Het EXO-09-geval valt onder #13.

### 23. "Niet gebouwd" maakt het aantal checks onstabiel (GPT)
- Ernst: moet
- Waar: §2; criterium 1
- Probleem: niet vastgelegd wanneer een check mag vervallen en wie dat beslist.
- Voorstel: vaste lijst; besluit expliciet.
- Besluit: overgenomen: weglaten alleen met een reden (welke API faalt) in `docs/assessment-frameworks.md`; Jordy beoordeelt dat in `/review-code`.
