# Gouden bestanden van JorShell 0.26

Echte config- en databestanden zoals JorShell 0.26.0 ze schrijft. Ze zijn gemaakt met de
testserver (`tests/support/JorTestServer.ps1`) en de assessmenttest, daarna geanonimiseerd.
`tests/JorShell.Formats.Tests.ps1` controleert dat de huidige code ze leest (ADR 0002).

**Niet aanpassen.** Een wijziging aan een formaat krijgt een nieuwe map (`tests/fixtures/<versie>/`)
en een migratietest; deze map blijft het bewijs dat data van 0.26 blijft werken. `SHA256SUMS`
bewaakt dat.
