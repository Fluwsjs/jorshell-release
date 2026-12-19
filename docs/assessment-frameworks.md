# Assessment: frameworks en labels

Een check krijgt alleen een framework-label als hij naar een baseline te herleiden is. Het
Pass-criterium van de check moet daarbij met die baseline overeenkomen: een Pass betekent dat de
baseline gehaald is, en een Fail betekent dat hij niet gehaald is. Bij twijfel krijgt de check geen
label. Voorlopig zijn er alleen labels voor CISA SCuBA. CIS volgt zodra de CIS Microsoft 365
v7.0.0-benchmark beschikbaar is.

Bron: de ScubaGear-baselines van CISA, gelezen op 19 december 2026:
<https://github.com/cisagov/ScubaGear/tree/main/PowerShell/ScubaGear/baselines>
(`aad.md`, `exo.md`, `securitysuite.md`). Een test (`tests/JorShell.Assessment.Tests.ps1`)
controleert dat elk label uit de collectors in deze tabel staat.

## Labels

| Check | Tag | Bron (baseline) |
|---|---|---|
| APP-05 | SCuBA:MS.AAD.5.1v1 | aad.md: "Only administrators SHALL be allowed to register applications." |
| CA-02 | SCuBA:MS.AAD.3.2v2 | aad.md: MFA voor alle gebruikers |
| CA-03 | SCuBA:MS.AAD.1.1v1 | aad.md: legacy-authenticatie blokkeren |
| CA-13 | SCuBA:MS.AAD.3.9v1 | aad.md: device code-authenticatie blokkeren |
| ID-05 | SCuBA:MS.AAD.7.4v1 | aad.md: geen permanente actieve toewijzingen voor zwaar bevoorrechte rollen |
| ID-12 | SCuBA:MS.AAD.8.2v1 | aad.md: alleen de rol Guest Inviter mag gasten uitnodigen |
| ID-13 | SCuBA:MS.AAD.8.1v1 | aad.md: gasten beperkte toegang tot directoryobjecten |
| ID-15 | SCuBA:MS.AAD.3.5v2 | aad.md: sms, spraakoproep en e-mailcode uitgeschakeld |
| ID-18 | SCuBA:MS.AAD.6.1v1 | aad.md: "User passwords SHALL NOT expire." |
| ID-19 | SCuBA:MS.AAD.7.3v1 | aad.md: bevoorrechte gebruikers alleen met cloud-only accounts |
| EXO-04 | SCuBA:MS.EXO.13.1v1 | exo.md: "Mailbox auditing SHALL be enabled." |
| EXO-05 | SCuBA:MS.EXO.2.2v3 | exo.md: SPF per domein dat niet-goedgekeurde afzenders afwijst (-all of ~all) |
| EXO-06 | SCuBA:MS.EXO.3.1v1 | exo.md: "DKIM SHOULD be enabled for all domains." |
| EXO-07 | SCuBA:MS.EXO.4.1v1 | exo.md: DMARC-record voor elk domein van het tweede niveau |
| EXO-15 | SCuBA:MS.SECURITYSUITE.5.1v1 | securitysuite.md: "Unified audit logging SHALL be enabled." |
| EXO-16 | SCuBA:MS.EXO.5.1v1 | exo.md: "SMTP AUTH SHALL be disabled." |

## Bewust zonder label

| Check | Reden |
|---|---|
| CA-04 | SCuBA (MS.AAD.3.6v1) eist phishingbestendige MFA voor beheerders; de check is al tevreden met gewone MFA. |
| CA-05 | SCuBA (MS.AAD.2.1/2.3) eist blokkeren bij hoog risico; de check telt elk risicobeleid. |
| CA-10 | SCuBA (MS.AAD.3.7v1) eist een beheerd apparaat voor alle aanmeldingen; de check telt elk beleid met een apparaateis. |
| CA-15 | SCuBA (MS.AAD.3.8v1) eist een beheerd apparaat bij MFA-registratie; de check telt elk beleid op de registratie. |
| ID-04 | SCuBA (MS.AAD.7.1v1) staat 2 tot 8 Global Administrators toe; de check 2 tot 4. |
| APP-04 | SCuBA (MS.AAD.5.2v1) zegt niet welke beperkte toestemming nog mag; de check keurt toestemming met weinig rechten goed. |
| EXO-01, EXO-03 | SCuBA (MS.EXO.1.1v2) meet automatisch doorsturen via de externe domeinen (remote domains); de checks meten mailboxen en het uitgaande spambeleid. |
| EXO-09 | De voorgedefinieerde beleidsregels zijn in SCuBA een manier om andere eisen te halen, geen eigen eis. |
| EXO-10, EXO-11, EXO-12 | De SCuBA-eisen (MS.SECURITYSUITE.1.x, 2.x en 7.x) gaan over andere onderdelen of andere instellingen dan de check meet. |
| EXO-13 | SCuBA (MS.SECURITYSUITE.1.1v1) eist dat minstens .exe, .cmd en .vbe geblokkeerd worden; de check kijkt alleen of het filter aan staat. |
| EXO-14 | SCuBA (MS.EXO.7.1v1) beschrijft de waarschuwing via een transportregel; de check kijkt naar de markering in Outlook. |
| SPO-01 | SCuBA (MS.SHAREPOINT.1.1v1) eist "Bestaande gasten" of strenger; de check keurt "Nieuwe en bestaande gasten" goed. |
| SPO-02 | SCuBA (MS.SHAREPOINT.1.3v1) geldt alleen bij bepaalde deelinstellingen; de check meet dat niet. |

## Bronnen per check

- INT-08 (Windows LAPS): Microsoft Learn beschrijft het profiel "Local admin password solution
  (Windows LAPS)" onder Endpoint Security, Accountbeveiliging, maar noemt geen sjabloon-ID
  (<https://learn.microsoft.com/intune/intune-service/protect/endpoint-security-account-protection-policy>).
  De check herkent het beleid daarom aan de sjabloonfamilie `endpointSecurityAccountProtection`
  met de sjabloon-ID die Intune voor LAPS gebruikt (`adc46e5a-f4aa-4ff6-aeff-4f27bc525796`), of met
  "LAPS" in `templateReference.templateDisplayName`.

## Niet gebouwd

Alle checks uit spec 003 (fase 1) zijn gebouwd.
