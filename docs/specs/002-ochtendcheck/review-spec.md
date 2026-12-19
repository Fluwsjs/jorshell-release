# Review: spec — Ochtendcheck

Reviewers: Claude (subagent, met toegang tot de codebase) en GPT (via codex, met de spec en codefragmenten; de eigen bevindingen staan in `review-spec.gpt.md`)
Datum: 2026-12-19

Bevindingen die beide reviewers deden zijn samengevoegd en gemarkeerd met **[beide]**.

## Bevindingen

### 1. Hergebruik kan niet zoals beschreven: actiescripts zien alleen publieke commando's
- Ernst: blokkerend
- Waar: Ontwerp, "Hergebruik in plaats van kopiëren"; `JorActionRun.ps1:551-564`; `assessment/collectors/exchange.ps1`; `Get-JorExpiringItem.ps1`
- Probleem: een actie draait in een eigen module-sandbox en ziet alleen geëxporteerde functies. `Test-ExternalAddress`/`Get-ExoMailboxData` zitten in een collectorscript dat bij dot-sourcen al een check uitvoert; `Get-JorExpiringItem` leest via het private `Invoke-JorDirectoryRequest` ({Status, Body}); acties gebruiken `Invoke-JorGraph` (gooit tekst-excepties); `Get-JorSkuDisplayName` is privé. De spec laat de keuze en de plek open.
- Voorstel: (a) private kern met een lees-scriptblock, plus publieke `Get-JorExpiringData`; (b) publieke pure `Test-JorExternalAddress -Address -AcceptedDomain`; (c) `Get-JorSkuDisplayName` exporteren.
- Besluit: overgenomen — ontwerp vastgelegd zoals voorgesteld (a, b, c); `entra.licenses.summary` blijft ongewijzigd.

### 2. Wachtrij, stoppen en statussen: limiet is schijn en statussen ontbreken [beide]
- Ernst: moet
- Waar: Frontend `runQueue`, Stoppen; Wat je kunt verwachten 2 en 9
- Probleem: `api.startRun` komt meteen terug, dus zonder wachten op het einde starten alle tenants tegelijk. Geen mechanisme voor het einde van een run vastgelegd. Statussen voor wachtend, gestopt en time-out ontbreken; gedrag bij unmount, bij een fout in start of annuleren, en bij een al lopende run na opnieuw openen is open.
- Voorstel: `start` resolvet pas bij het einde (pollen van `api.run` elke 2 s); statussen Wachtend en Gestopt; wachtrij breekt af bij unmount; lopende run tonen als Bezig en overslaan.
- Besluit: overgenomen.

### 3. Foutherkenning: tekst-excepties, 403 is niet altijd "geen P2", Intune zonder licentie geeft 400 [beide]
- Ernst: moet
- Waar: Ontwerp, "Niet gecontroleerd"; `Invoke-JorGraph.ps1`; `JorAssessment.ps1:146-152`
- Probleem: `Invoke-JorGraph` gooit tekst; 403 kan ook een ontbrekende rol zijn; Intune zonder licentie geeft vaak 400 "not applicable to target tenant". 429, paginering en ontbrekende velden niet beschreven.
- Voorstel: patronen van het assessment hergebruiken; reden kiezen op patroon; 400 not-applicable als Niet gecontroleerd; 401 herkennen op "Graph-fout 401"; throttling via het bestaande gedrag van `Invoke-JorGraph`.
- Besluit: overgenomen.

### 4. Doorklikken naar een andere tenant ontbreekt [beide]
- Ernst: moet
- Waar: Frontend props; `App.tsx` (`selectTenant` wist prefill)
- Probleem: in Alle tenants hoort een item vaak bij een niet-actieve tenant; `onOpenUser(upn)` heeft geen tenant. Volgorde tenant kiezen → prefill is van belang. Niet per itemtype vastgelegd waar het heen gaat.
- Voorstel: callbacks met `tenantId`; App kiest eerst de tenant en opent dan; per itemtype de bestemming in een tabel.
- Besluit: overgenomen.

### 5. "Nieuw" verdwijnt bij opnieuw uitvoeren; een vorige Error maakt alles nieuw [beide]
- Ernst: moet
- Waar: `latestTwo`, `newKeys`; Wat je kunt verwachten 3 en 5
- Probleem: opnieuw uitvoeren na aanmelden vergelijkt met de run van vijf minuten eerder; een vorige controle met `Error` heeft geen items, dus alles wordt Nieuw.
- Voorstel: knop Opnieuw per tenant; vorige `Error` telt als geen vorige.
- Besluit: overgenomen — Jordy koos (2026-12-19): "Nieuw" vergelijkt met de laatste geslaagde check van een **eerdere dag**; Uitvoeren draait alle te lezen tenants; per tenant een knop Opnieuw. Een vorige `Error` of `notChecked` geldt als geen vorige.

### 6. Exchange bij aanmelden en bij een app-registratie [beide]
- Ernst: moet
- Waar: Wat je kunt verwachten 3; `useSignIn.ts`; `connectionState` `partial`
- Probleem: Aanmelden zonder Exchange laat doorsturen altijd Niet gecontroleerd; `partial` niet uitgelegd. GPT vroeg hoe de Reader-app Exchange krijgt.
- Voorstel: Aanmelden met `['graph', 'exchange']`; bij `partial` een hint. Reader-app: `Exchange.ManageAsApp` staat al in de rechtenlijst; een mislukte optionele verbinding geeft een waarschuwing en geen `Services['Exchange']` (geverifieerd in `Connect-JorTenant.ps1:109-115`).
- Besluit: overgenomen.

### 7. Licentieregels: gratis SKU's, randgevallen en naambron [beide]
- Ernst: moet
- Waar: Ontwerptabel `morning.licenses`; `entra.licenses.summary/action.ps1:61-86`
- Probleem: gratis/virale SKU's maken elke tenant rood; `enabled = 0` deelt door nul; negatief vrij niet gedefinieerd; twee bronnen voor de leesbare naam.
- Voorstel: gratis SKU's uitsluiten met één gedeelde lijst; percentage alleen bij `enabled > 0`; één naambron.
- Besluit: overgenomen — Jordy koos (2026-12-19): precies 0 vrij en meer dan 95% in gebruik zijn **Warning**; overtoegewezen (minder dan 0 vrij) is **Fail**; gratis SKU's tellen niet mee.

### 8. Paginering en echte totalen
- Ernst: moet
- Waar: Ontwerp, Evidence; `Get-JorExpiringItem` kapt af na 20 pagina's
- Probleem: niet vastgelegd of elke controle alle pagina's leest en hoe een afgekapt resultaat zichtbaar wordt.
- Voorstel: volledig pagineren tot een vaste grens; `truncated` in evidence.
- Besluit: overgenomen.

### 9. Key van een abonnement bevat het aantal licenties
- Ernst: moet
- Waar: Evidence expiring `key`
- Probleem: een licentie erbij of eraf maakt het abonnement weer Nieuw.
- Voorstel: `subscription|<name>|<expiresAt>`; test erbij.
- Besluit: overgenomen.

### 10. e2e raakt het run-pad niet
- Ernst: moet
- Waar: Testplan; `tests/support/JorTestServer.ps1`; `playwright.config.ts`
- Probleem: beide testtenants zijn eigen-account en niet aangemeld; de testserver heeft een eigen actiemap; `workspaces.spec.ts` hoort bij project `werkruimtes`.
- Voorstel: fixture-actie met `services = @()` en vijf vaste resultaten; nep-sessie via `page.route` zoals in `core.spec.ts`; nieuw bestand `frontend/e2e/morningcheck.spec.ts` in `kern`.
- Besluit: overgenomen.

### 11. Acceptatiecriteria tegenstrijdig of niet toetsbaar [beide]
- Ernst: moet
- Waar: Acceptatiecriteria
- Probleem: "altijd vijf" botst met 401; blok op Start niet getest; exacte rapporttekst ontbreekt; status/kleur/aantal-mapping, doorklikken, Stoppen en lege staat niet als criterium.
- Voorstel: criteria herschrijven met concrete invoer en uitkomst; exact rapportvoorbeeld.
- Besluit: overgenomen.

### 12. Toegankelijkheid en klembord [beide]
- Ernst: moet
- Waar: Frontend, weergave; Kopieer als rapport
- Probleem: niets over toetsenbord, schermlezer, status zonder kleur, live-voortgang, en een mislukte klembordactie.
- Voorstel: knoppen met `aria-expanded`, labels met aantal en status, `aria-live` voor voortgang, foutmelding als het klembord niet lukt.
- Besluit: overgenomen.

### 13. Kleine afwijkingen tussen spec en code [beide]
- Ernst: suggestie
- Waar: Ontwerp, Context, Codevoorbeelden
- Probleem: `$JorContext.Tenant.primaryDomain` bestaat en is verplicht; `description` is verplicht in het manifest; type `Evidence` bestaat niet; `EmptyState` staat in `EmptyState.tsx`; `TenantMark` in `Home.tsx` geeft een cyclische import; het actiecontract is `tests/contracts/actions.json` (37 → 38 acties); `graphScopes` waarschuwen alleen bij leesacties.
- Voorstel: zo corrigeren.
- Besluit: overgenomen.

### 14. Get-EXOMailbox haalt alle mailboxen op
- Ernst: suggestie
- Waar: `morning.forwarding`
- Probleem: traag bij grote tenants; `ForwardingAddress` naar een extern contact valt buiten de assessmentregel.
- Voorstel: server-side `-Filter "ForwardingSmtpAddress -ne `$null"`; `ForwardingAddress` bewust buiten scope.
- Besluit: overgenomen.

### 15. confirmedCompromised valt buiten de filter
- Ernst: suggestie
- Waar: `morning.riskyusers`
- Probleem: bevestigd gecompromitteerde, nog niet herstelde gebruikers ontbreken.
- Voorstel: ook `confirmedCompromised`, als Fail.
- Besluit: overgenomen.

### 16. Laadkosten en neveneffecten op Alle tenants
- Ernst: suggestie
- Waar: `Portfolio.tsx`; `GET /runs` (200 runs); `RunsIndicator`
- Probleem: dubbele `api.runs`; na 200 andere runs geen vorige check; "laatste activiteit" wordt de ochtendcheck; RunsIndicator meldt N runs.
- Voorstel: `api.runs` één keer delen; grens van 200 als `shortcut:`; ochtendcheck overslaan in "laatste activiteit".
- Besluit: overgenomen; de meldingen van RunsIndicator blijven (dat zijn echte runs).

### 17. Scope: in twee stappen bouwen [beide]
- Ernst: suggestie
- Waar: In scope
- Probleem: actie + refactor + frontend + drie soorten tests in één keer; een fout in de refactor is moeilijk te isoleren.
- Voorstel: stap 1 actie + refactor + Pester; stap 2 blok + Vitest + e2e.
- Besluit: overgenomen als bouwvolgorde binnen één levering (één release, zoals de werkwijze voorschrijft): stap 1 moet groen zijn (Pester, kwaliteitscontrole) voordat stap 2 begint.
