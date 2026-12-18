# UI 3.0: analyse en ontwerpplan

Branch `ui/redesign-2`. Voor-screenshots (donker, 1440×900, e2e-flags-server met één run):
`docs/ui3/screenshots/voor/`. Het script staat in de sessie-scratchpad (`shots.mjs`); opnieuw te maken:
Playwright tegen poort 18992, elk menu-item aanklikken, `page.screenshot`.

## Waarom UI 2.0 weinig zichtbaar verschil gaf

1. Bijna alles zat in tokens (`index.css`) en klassen in `ui.tsx`: kleuren een stap blauwer, radius,
   iconen. De compositie bleef gelijk: topbar met logo, lijst-zijbalk, platte paginakop, raster van
   identieke kaarten.
2. Geen diepte: pagina `#0b0f16`, zijbalk `#0d121a` en kaart `#171d27` liggen te dicht bij elkaar, en
   elke kaart is dezelfde `bg-card border-line`-rechthoek.
3. Paginakoppen zijn platte tekst met een `border-b`; de zijbalk heeft geen merk (logo staat in de topbar).
4. Het dashboard is hetzelfde raster (4 tegels, ring + balken, lijsten) als vóór 2.0.

## Hefboom

Gedeelde bouwstenen raken bijna alle schermen: `PageHeader` (12 bestanden), `Stat` (12), `tableClass`
(5, 36 plekken), `EmptyState` (17), `bg-card` (12), `bg-panel` (15). Herontwerp daar, plus de shell en
het dashboard, en elk scherm verandert mee.

## Plan

**A. Design system** (`index.css`, `ui.tsx`, `Table.tsx`, `EmptyState.tsx`, `Badges.tsx`)
- Lagen verder uit elkaar: zijbalk ~`#06080d`, canvas `#0a0e15` met zachte blauwe gloed bovenaan,
  kaarten met verloop (`#151c28`→`#111723`), lichte binnenrand bovenaan, randen `rgb(255 255 255/.07)`.
- `surface`-utility (kaart) en `surface-hero` (blauwe gloed) in plaats van losse klassen.
- `PageHeader`: grotere titel (24 px), band met verloop, haarlijn in plaats van harde rand.
- `Stat`: icoontegel met gekleurde gloed, groter cijfer, optionele sparkline.
- Tabellen: kop zonder blok-achtergrond, kleine hoofdletters, rijen met accentstreep bij selectie.

**B. Shell** (`App.tsx`, `Sidebar.tsx`, `TopBar.tsx`, `Logo.tsx`)
- Zijbalk over de volle hoogte met logo + woordmerk bovenaan (buiten `<nav>`, zodat de aria-snapshot
  `e2e/navigation.spec.ts-snapshots/navigatie.aria.yml` gelijk blijft).
- Actief item: accentvlak met verloop, gloeiende streep links, icoon in accentkleur; aantallen per
  onderdeel met `aria-hidden` (verandert de toegankelijke naam niet).
- Ingeklapt: rail van 64 px met icoontegels; tooltips blijven.
- Topbar alleen boven de inhoud: tenantwissel, zoeken, verbinding, runs, account.

**C. Dashboard** (`Home.tsx`)
- Kop: tenantmerk, welkom (naam uit `session.user`, doorgeven vanuit App), verbindingsstatus
  (`connectionState`/`CONNECTION_LABEL`), laatste assessment, knop Nieuw assessment.
- KPI's met sparkline uit echte data: runs en wijzigingen per dag (7 dagen, uit `api.runs`),
  Niet in orde per assessment (uit `api.assessments`).
- Beveiligingsoverzicht als hoofdblok: grote boogmeter, verloop van de score over alle assessments,
  `comparison.new/resolved/unchanged` als vergelijking, verdeling als gestapelde balk, categorieën.
- Activiteitsfeed (runs) als tijdlijn met icoon en status; bevindingen als actietabel met
  prioriteit, categorie, omschrijving, status en knop Openen.
- Deze week, Binnenkort verlopen en Snelle acties blijven.

**D. Overige schermen**: vooral via A; daarna gericht ActionList-rijen (icoontegel per actie),
lege detailpaneel, Toolbox-tegels, Assessments (zelfde meter), Portfolio, Run-historie, Auditlog.

**E. Controle**: `npm run lint`, `typecheck`, `test`, `build`, `e2e`; na-screenshots in
`docs/ui3/screenshots/na/` met hetzelfde script.

## Stand (2026-12-18): A t/m E af, wacht op akkoord van Jordy

Niet gecommit. Voor en na: `docs/ui3/screenshots/voor/` en `na/` (zelfde nummers per scherm;
`na/00-start-volledig.png` is het hele Start-scherm, `na/19-start-1024.png` op 1024 px).

**Gewijzigd (frontend, geen backend, API, routes of PowerShell):**
- `index.css`: lagen verder uit elkaar, `surface`, `surface-hero`, `page-head`, `canvas-glow`,
  `--shadow-accent`, `text-hero`; licht thema met dezelfde rollen.
- `ui.tsx`: `IconTile`, `Sparkline`, `ScoreGauge` (nieuw); `Stat` met icoontegel en grafiekje; `Card` met
  icoon; `PageHeader` groter met gloed; knoppen, segmenten, popover, dialoog.
- `Table.tsx`, `EmptyState.tsx`: tabelkop in kleine hoofdletters, rij-accent; lege state met accenttegel.
- Shell: `App.tsx` (zijbalk over de volle hoogte, topbar boven de inhoud, tenantkleur als verloop),
  `Sidebar.tsx` (merk, icoontegels, actieve gloed, aantallen per onderdeel met `aria-hidden`, rail van
  68 px), `TopBar.tsx` (merk alleen zonder tenant; `z-30`, anders viel het tenantmenu onder de inhoud).
- `Home.tsx`: nieuwe compositie (welkomstkop met verbinding en laatste assessment, KPI's met
  sparklines uit runs en assessments, beveiligingsoverzicht met meter en vergelijking, bevindingen
  als actietabel, runs als tijdlijn per dag).
- `AssessmentView.tsx` (meter, surfaces), `Portfolio.tsx` (tenantkleur als licht), `ActionList.tsx`
  (icoontegel per actie), `ToolboxView.tsx`, `TenantManager.tsx`, `UserOverview.tsx`,
  `RoleTemplateEditor.tsx`, `ActionDetail.tsx`, `RunOutputs.tsx`: `surface` in plaats van losse klassen.
- `lib/util.ts` + test: `dailyCounts`, `greeting`.

**Controle:** lint (alleen de bekende waarschuwingen), typecheck, vitest 49/49, e2e 9/9 (ook de
aria-snapshot van de navigatie). Opstarttijd (3x, mediaan, server / UI): koud 17,92 / 18,37 s,
warm 17,84 / 18,27 s.

**Open:** geen aparte HTML-mock-up gemaakt (direct in de app ontworpen); tabellen (Run-historie,
Auditlog, Pakketten) volgen alleen de nieuwe tabelstijl en staan niet in een kaart; "Nieuw
assessment" ontbreekt op de testserver omdat de fixture die actie niet heeft.
