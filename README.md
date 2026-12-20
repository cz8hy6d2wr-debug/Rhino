# Rhino

Nichtkommerzieller, unabhängiger Fork von [Noop Aura 12.2.3](https://github.com/gdorgian/aura/releases/tag/v12.2.3) für iOS. Keine Verbindung zu WHOOP. Die Änderungen an der HRV-Berechnung sind experimentell. Die Korrekturen aus Aura 12.2.5 fehlen. Hinweise zum Testen und zu den Grenzwerten stehen in [START.md](START.md).

## SideStore

Nach dem ersten erfolgreichen Release in SideStore als Quelle hinzufügen

`https://github.com/cz8hy6d2wr-debug/Rhino/releases/latest/download/source.json`

Die App hat eine eigene Bundle-ID. Original-App behalten. Keine Gesundheitsdaten in Issues oder Build-Protokolle hochladen.

## Build

Ein Push auf main startet den Swift-Test und den iOS-Build. Für eine neue Veröffentlichung MARKETING_VERSION und CURRENT_PROJECT_VERSION in project.yml erhöhen. Vorhandene Releases werden übersprungen. Der Workflow benötigt GitHub Actions mit macOS und Schreibzugriff auf Releases. Keine Apple-Zugangsdaten erforderlich. Für eine lokale IPA auf dem Mac siehe START.md.

## Duo

Die Kartenansicht nutzt die verfügbare Breite. Ab 720 Punkten Inhaltsbreite können jeweils zwei passende Karten nebeneinander stehen. Hero-Bereiche bleiben breit. Beim Anordnen und bei Bedienungshilfen-Schriftgrößen bleibt die ursprüngliche Darstellung erhalten. Auf echter Hardware noch nicht geprüft.

## Lizenz

[PolyForm Noncommercial 1.0.0](LICENSE) und [Pflichtvermerke](NOTICE). Drittanbieterkomponenten behalten ihre eigenen Bedingungen.
