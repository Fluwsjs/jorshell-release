# Review: spec — Ochtendcheck
Reviewer: GPT-6
Datum: 2026-12-19
## Bevindingen
### 1. App-registratie mist Exchange-recht voor doorsturen
- Ernst: moet
- Waar: Ontwerp → `action.json`; config/app-permissions.json
- Probleem: De actie noemt `Exchange.ManageAsApp` niet bij `graphScopes` en Exchange is alleen een optionele service. De spec maakt niet duidelijk hoe de Reader-app Exchange-toegang krijgt. Daardoor kan een app-tenant forwarding niet betrouwbaar controleren.
- Voorstel: Beschrijf hoe de bestaande Exchange-appmachtiging wordt gebruikt en gevalideerd, inclusief het geval waarin Exchange niet verbonden kan worden.
- Besluit:

### 2. Het resultaatmodel voor niet gecontroleerd is niet vastgelegd
- Ernst: moet
- Waar: Ontwerp → Niet gecontroleerd; codevoorbeelden
- Probleem: De spec gebruikt status `Info` plus `Evidence.notChecked`, terwijl de UI kleuren en statussen in een aparte categorie “niet gecontroleerd” toont. Ook is niet beschreven hoe `Error` wordt weergegeven. Een ontwikkelaar moet aannemen hoe status, kleur, aantal en reden op elkaar aansluiten.
- Voorstel: Leg de mapping van `Pass`, `Warning`, `Fail`, `Info` en `Error` naar label, kleur, aantal en rapporttekst vast, inclusief of `total` bij niet gecontroleerd nul of onbekend is.
- Besluit:

### 3. “Geslaagde runs” is niet gedefinieerd voor de vergelijking
- Ernst: moet
- Waar: In scope → “Nieuw sinds vorige”; `latestTwo`, `newKeys`
- Probleem: `latestTwo` filtert alleen op `status === 'success'`, maar de spec zegt dat de laatste twee geslaagde runs worden vergeleken. Een run kan succesvol eindigen terwijl een of meer controles `Info` of `Error` hebben. De betekenis van “Nieuw” bij een gedeeltelijke of foutieve vorige check is niet bepaald.
- Voorstel: Definieer welke run- en controlestatussen meetellen. Leg per controle vast of een vorige `Error` net als `notChecked` geen vergelijkingsbasis vormt.
- Besluit:

### 4. Opstarten van runs bij een gedeeltelijke verbinding is onduidelijk
- Ernst: moet
- Waar: Frontend → Uitvoeren; `connectionState`
- Probleem: `partial` is toegestaan om te starten, maar de spec definieert niet welke ontbrekende verbindingen daaronder vallen of hoe die de run beïnvloeden. Ook is niet beschreven of de tenant na de run nog als gedeeltelijk verbonden wordt getoond of de status van de ochtendcheck krijgt.
- Voorstel: Definieer per `connectionState` wanneer starten is toegestaan en hoe ontbrekende services in de vijf controles worden weergegeven.
- Besluit:

### 5. Afbreken en hervatten van een runqueue heeft open gedrag
- Ernst: moet
- Waar: Frontend → Stoppen; `runQueue`
- Probleem: Abort stopt alleen het starten van nieuwe runs en annuleert lopende runs. De spec bepaalt niet wat er met nog niet gestarte tenants gebeurt, welke status zij krijgen, of de UI na annuleren een gedeeltelijk rapport toont. Ook ontbreekt gedrag bij een fout in `start` of bij een mislukte annuleer-aanroep.
- Voorstel: Leg de status van wachtende tenants en het rapport na annuleren vast, en definieer foutafhandeling voor start- en annuleerfouten.
- Besluit:

### 6. Doorklikgedrag voor signalen is niet volledig bepaald
- Ernst: moet
- Waar: Frontend → Weergave
- Probleem: UPN-items zouden naar `onOpenUser` gaan, maar forwarding vereist mailbox en doel. De spec zegt elders dat forwarding zonder UPN geen link krijgt, maar definieert niet wat er gebeurt als het item wel een UPN heeft. Ook is voor licenties geen tenantselectie of filter-prefill gespecificeerd.
- Voorstel: Beschrijf per itemtype exact de bestemming en eventuele selectie of filter. Specificeer expliciet welke forwarding-items wel of geen link krijgen.
- Besluit:

### 7. De regels voor licentie-uitputting laten een grensgeval open
- Ernst: moet
- Waar: Ontwerp → `morning.licenses`
- Probleem: “0 vrij en ≥1 in gebruik” overlapt met “>95% in gebruik” niet, maar de spec behandelt 0 totaal en aantallen buiten het verwachte bereik niet. Daardoor is onduidelijk hoe lege of inconsistente SKU-data worden geclassificeerd en geteld.
- Voorstel: Definieer de verwerking van `enabled = 0`, `consumed > enabled` en ontbrekende velden, en of gratis/self-service-SKU’s worden uitgesloten zoals bij `entra.licenses.summary`.
- Besluit:

### 8. Foutafhandeling van Graph-responses is onvoldoende toetsbaar
- Ernst: moet
- Waar: Ontwerp → Niet gecontroleerd; Acceptatiecriteria
- Probleem: Alleen 401, 403 en 500 zijn beschreven. Graph kan ook paginering, throttling, andere niet-2xx-responses en ongeldige of onvolledige responsevelden opleveren. De actie moet toch precies vijf resultaten geven, maar gedrag bij zulke fouten is niet vastgelegd.
- Voorstel: Definieer per controle welke foutcodes `Info` opleveren en welke `Error`, hoe `429` en paginering worden afgehandeld, en wat er gebeurt bij ontbrekende velden.
- Besluit:

### 9. Paginering en limieten verschillen tussen controles
- Ernst: moet
- Waar: Ontwerp → Evidence; Testplan
- Probleem: `items` mag maximaal 50 elementen bevatten, maar de spec zegt niet of de controles alle pagina’s lezen om `total` exact te bepalen. `Get-JorExpiringItem` kapt appregistraties na 20 pagina’s af; de voorgestelde refactor kan daardoor de huidige betekenis van “echt aantal” niet garanderen.
- Voorstel: Leg vast of elk endpoint volledig gepagineerd wordt, wat de bovengrens is, en hoe een afgekapt resultaat zichtbaar wordt gemaakt.
- Besluit:

### 10. Tenantnaam en domein kunnen geen betrouwbare target vormen
- Ernst: suggestie
- Waar: Ontwerp → `Target`; codevoorbeeld
- Probleem: De primaire domeinnaam is niet gegarandeerd beschikbaar op `$JorContext.Tenant`; `displayName` is niet noodzakelijk uniek en duidt geen domein aan. De tekst laat de keuze open en daarmee ook de betekenis van `Target`.
- Voorstel: Gebruik een eenduidig beschikbaar tenantveld, of specificeer hoe de primaire domeinnaam wordt opgehaald en wat de fallback is.
- Besluit:

### 11. Klembordactie mist fout- en toegankelijkheidsgedrag
- Ernst: suggestie
- Waar: Wat je kunt verwachten, punt 8; Frontend → Kopieer als rapport
- Probleem: De spec noemt alleen de succesvolle clipboardwrite. Er is geen gedrag bij ontbrekende toestemming of een niet-beschikbare Clipboard API, en geen eis dat succes of fout toegankelijk wordt aangekondigd.
- Voorstel: Definieer een zichtbare en screenreader-beschikbare bevestiging of foutmelding, en een fallback wanneer schrijven naar het klembord niet lukt.
- Besluit:

### 12. Acceptatiecriteria verifiëren niet alle genoemde gedragingen
- Ernst: moet
- Waar: Acceptatiecriteria
- Probleem: Er is geen toetsbaar criterium voor statuskleuren en aantallen, itemdoorklikken, maximaal 50 items, lege staat, Stoppen, clipboardfouten, een mislukte start of gelijktijdige runs over meerdere tenants. “De verwachte tekst” voor `reportText` bevat bovendien geen exacte verwachte tekst.
- Voorstel: Voeg per gedrag expliciete invoer en verwachte uitkomst toe, met concrete statuswaarden, weergave en rapporttekst.
- Besluit:

### 13. Eén implementatie omvat meerdere risicovolle delen
- Ernst: suggestie
- Waar: In scope; Acceptatiecriteria
- Probleem: De scope combineert een nieuwe Graph/Exchange-actie, een refactor van bestaande expiring- en forwardinglogica, queue- en annuleergedrag, twee plaatsingen van een UI-component en unit-, contract- en e2e-tests. Een fout in de gedeelde helpers kan bestaande schermen en assessments raken.
- Voorstel: Splits de implementatie in serveractie en gedeelde logica, gevolgd door frontend en e2e-integratie; behoud per deel de bestaande regressiecriteria.
- Besluit: