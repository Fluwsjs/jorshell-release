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

**R1: af (2026-12-18), wacht op akkoord van Jordy**

1. Tokens naar het nieuwe palet (achtergronden met een blauwe ondertoon, `#3478F6`, statuskleuren),
   contrast nagerekend (tekst 4,5:1, invoerranden 3:1). Motion-tokens (150/200/250 ms), één
   disabled-stijl, `micro` naar 11 px, `forced-colors`-blok.
2. Shell: actief menu-item met accentvlak, rustiger topbar en zoekveld.
3. Start: scorering in plaats van het losse getal, KPI-tegels met icoon, categorieën als raster
   met neutrale cijfers.
4. Laadscherm: dezelfde kleuren, de vier stappen zichtbaar met hun eigen status.
5. Controle: lint, typecheck, vitest, e2e, voor/na-screenshots.

**R2: overige schermen** (de stappen 4.3–4.11 uit het plan van 14 december): Acties en resultaat,
Alle tenants, Gebruiker 360°, Assessments, Functieprofielen, Tenantbeheer, Auditlog, Run-historie,
Pakketten, Toolbox, dossiers.

**R3: afronding**: tabellen, formulieren en dialogen nalopen, responsive (960×540, 1440×900),
toetsenbord, licht thema.

## Buiten scope

Geen nieuwe schermen, instellingen of trends die niet uit bestaande data komen.
