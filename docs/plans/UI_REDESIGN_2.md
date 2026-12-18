# UI 2.0: plan

Branch `ui/redesign-2` (vanaf 0.28.0). Opdracht: het masterprompt "JorShell UI/UX 2.0" (2026-12-18),
met de referenties (donker, blauw accent, scorering, rustige kaarten). De audit van 14 december
(branch `ui-redesign`, `docs/ui-redesign/FASE_1..3`) is nog geldig; sindsdien zijn alleen de Toolbox
en de dossiers bijgekomen.

## Uitgangspunt uit de audit

- React 19 + Vite + Tailwind 4; alle stijl loopt via de tokens in `frontend/src/index.css` en de
  klassen in `components/ui.tsx`, `Table.tsx` en `Badges.tsx`. Een tokenwijziging raakt dus elk scherm.
- Wat het masterprompt vraagt en er **al is**: inklapbare zijbalk met tooltips, Ctrl+K-palet met
  pijltjes/Enter/Esc en groepen, verbindingspil, tenantwissel, skeletons, lege en foutstates,
  dialoog met focus-trap, `prefers-reduced-motion`, echte laadstappen in het WPF-laadscherm.
- Er is geen backend-, API- of routewijziging nodig. Niets aan gedrag verandert.

## Leveringen

**R1: af en gecommit (2026-12-18)**

1. Tokens naar het nieuwe palet (achtergronden met een blauwe ondertoon, `#3478F6`, statuskleuren),
   contrast nagerekend (tekst 4,5:1, invoerranden 3:1). Motion-tokens (150/200/250 ms), één
   disabled-stijl, `micro` naar 11 px, `forced-colors`-blok.
2. Shell: actief menu-item met accentvlak, rustiger topbar en zoekveld.
3. Start: scorering in plaats van het losse getal, KPI-tegels met icoon, categorieën als raster
   met neutrale cijfers.
4. Laadscherm: dezelfde kleuren, de vier stappen zichtbaar met hun eigen status.
5. Controle: lint, typecheck, vitest, e2e, voor/na-screenshots.

**R2: af en gecommit (2026-12-18).** Overige schermen (stappen 4.3–4.11 van 14 december):
- geen icoontegel meer naast paginatitels (alleen het detailscherm van een tool); `rounded` op de schaal;
- topbar als raster: het zoekveld blijft in het midden (tot 120 px extra rechts, bij 1440 px);
- zijbalk: vervaging onderaan zolang er meer onder staat (CSS scroll-timeline);
- Log-tabblad: "Wachten op de eerste logregel…" tijdens een run in plaats van een lege state;
- Assessments: app-id onder "Technische details", totaalscore als ring, categoriecijfers neutraal;
- Alle tenants: tenantkleur één keer, score als ring; `scoreTone` staat nu in `ui.tsx`;
- Gebruiker 360°: zoekveld niet meer ingeknepen (`w-28` verloor van `w-full`; ook het datumveld in
  ParameterField); kleurstalen van Tenantbeheer in een raster van 6;
- Auditlog: labels voor de elf id's die er nog geen hadden; lichte kleuren van het laadscherm gelijk
  aan `index.css`.
- Open: knoppen buiten `buttonClass` (review-bevinding 10), de "Gereed"-pil kan het zoekveld bij een
  lange naam nog verschuiven.

**R3: af (2026-12-18), wacht op akkoord van Jordy.**
- `segmentedClass`/`segmentClass` (risicofilter, logniveau, stappen/tabel) en `chipClass`
  (statusfilter Assessments); `buttonClass.dangerOutline` (run stoppen, profiel verwijderen); de grote
  Uitvoeren/Preview-knoppen met de neutrale disabled-stijl.
- Splitter met het toetsenbord: pijltjes 16 px (Shift 64), Enter klapt in, `aria-valuenow`; e2e-test.
- e2e "wijzigende actie" wacht op de auditregel (las hem te vroeg en faalde soms).
- Nagelopen, ongewijzigd: tabellen (sticky kop, pijltjes, skeletons), formulieren (veldfouten,
  samenvatting), dialoog (focus-trap, Esc). 960×540: geen horizontale scroll; licht thema in orde.
- Opstarttijd (3×, mediaan, koud server/UI): 21,48 / 22,17 s; 0.28.0 op dezelfde machine en dag
  21,35 / 21,87 s. Gelijk binnen de ruis.

**Open na R3**
- De Pester-test "Loading screen shows a failed start … past its time limit" faalde 2 van ~10 keer,
  alleen in volle runs; los en onder CPU-belasting niet te reproduceren, ook niet met het oude
  laadscherm.
- Tabellen hebben geen sortering of paginering (nieuwe functie, buiten deze opdracht).
- Auditlog op 960 px: de kolom Detail ligt buiten beeld (de tabel scrolt horizontaal).
- De "Gereed"-pil kan het zoekveld bij een heel lange actienaam nog verschuiven.

## Buiten scope

Geen nieuwe schermen, instellingen of trends die niet uit bestaande data komen.
