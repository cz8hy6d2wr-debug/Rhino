# Rhino 1.0 · Testversion für iPhone

Der Ordner enthält den angepassten Swift-Quellcode. Die installierte App bleibt unverändert. Basis ist [Aura 12.2.3](https://github.com/gdorgian/aura/releases/tag/v12.2.3). Die [WHOOP-4.0-Korrekturen aus 12.2.5](https://github.com/gdorgian/aura/releases/tag/v12.2.5) fehlen, insbesondere für fälschlich verworfene Nächte, Hauttemperatur und Belastung. Benutze die Variante zunächst separat. Sie ist kein medizinisch validiertes Messgerät.

## Auf dem Mac starten

1. ZIP entpacken. Aktuelles Xcode samt iOS-SDK einrichten und XcodeGen installieren, z. B. mit Homebrew über `brew install xcodegen`. Beim ersten Build braucht Swift Package Manager Internetzugriff.
2. Terminal im entpackten Projektordner öffnen. Mit `bash Rhino/test.sh` den HRV-Kern prüfen.
3. Für SideStore mit `bash Rhino/IPA.command` die Tests, XcodeGen und den unsignierten Gerätebuild starten. Bei Erfolg liegt die IPA im Projektordner. Die Datei aufs iPhone übertragen und in SideStore über das Plus auswählen. Signing, Widgets, HealthKit und App-Gruppen hängen vom verwendeten Profil ab. Keine bestehende App ersetzen. Bei einer Ersetzen-Meldung abbrechen.
4. Alternativ `xcodegen generate` und `open Strand.xcodeproj` ausführen. Für NOOPiOS und NOOPiOSWidgets das eigene Team wählen. Das Schema NOOPiOS starten. Die separate App-ID lautet de.rhino.auralab.noop. Die App-Gruppe steht in Config/BundleId.xcconfig.
5. Mit Testdaten beginnen. Beim Test am Band nur eine App gleichzeitig verbinden und für den Vergleich Schreibzugriff auf Apple Health ausgeschaltet lassen. Der neue lokale Datenbestand übernimmt keine bestehende Kalibrierung. Die Original-App behalten. Updates der Original-App enthalten die Anpassungen nicht.

## Auswertung lesen

Öffne in der App HRV oder Erholung. Unter dem Diagramm zeigt „HRV · Messqualität“ die letzte lokal ausgewertete Nacht mit Datum. Beim Auswählen eines Diagrammpunkts wechselt die Anzeige zum ausgewählten Tag. Unter Erholung erklärt eine aufklappbare Zeile die Faktoren. Der Balken bezeichnet den Anteil verwendbarer Zeitfenster. Grün ab 80 Prozent, blau bei ausreichend Daten darunter, orange bei Ablehnung. Ein hoher Anteil ist kein Genauigkeitsnachweis.

Für lokal berechnete Tageswerte aus RR-Daten prüft Rhino vollständige Fünfminutenfenster. Im Tiefschlafmodus zählt die Schlafphase zur Fenstermitte. Die folgenden Grenzen sind experimentelle Entwicklungsentscheidungen.

- Mindestens 20 bereinigte Intervalle, mindestens 90 Prozent behalten, mindestens 240 Sekunden zwischen erstem und letztem Zeitstempel.
- Zeitstempelsprünge über drei Sekunden verwerfen das Fenster. Kurze Lücken können unentdeckt bleiben. Gebündelte Übertragung kann gute Daten ausschließen.
- Summe der bereinigten Intervalle 240 bis 330 Sekunden und Rohsumme höchstens 330 Sekunden. Der vorhandene Ausreißerfilter und die RMSSD-Funktion bleiben erhalten.
- Mindestens drei gültige Fenster und mindestens die Hälfte der geprüften Fenster. Sonst liefert der neue Tagespfad keine HRV. Der Rückgriff auf alte Tageswerte über legacySnapshots wird für geprüfte Tage übersprungen.
- Der Tageswert ist das arithmetische Mittel der gültigen Fenster. Die Änderung kann den persönlichen Vergleichsbereich verschieben. Auch andere Quellen mit lokalen RR-Daten können betroffen sein. Importwerte, die ursprünglichen Sitzungswerte, die Schlafphasenerkennung, SDNN-Export und die Gewichtung der Erholung bleiben separat. Die lokale Anzeige belegt keine Prüfung externer Diagrammwerte.

## Prüfstand und Grenzen

12 synthetische Swift-Tests unter Linux mit Swift 6.1.2 bestanden, siehe Rhino/Tests.txt. Das Testskript kompiliert den originalen RR-Datentyp und HRVAnalyzer mit dem neuen RhinoNight-Kern. Es ersetzt nur den SwiftPM-Ressourcenzugriff im Test durch Bundle.main. Die Tests lesen keine Banddaten. Die geänderten iOS-Dateien wurden syntaktisch geprüft. Xcode-Build, Signierung, Datenbankpfad, Benutzeroberfläche, Live-Synchronisation und Messgenauigkeit stehen noch aus.

Die Vorlage enthält weder das referenzierte llama.xcframework noch das Übungsvideopaket. Die fehlenden Projektverweise wurden entfernt und der Gemma-Reader bedingt kompiliert. Der Apple-Reader bleibt auf unterstützten Systemen verfügbar, sofern die Systemvoraussetzungen erfüllt sind.

Änderungen in RhinoNight.swift, AnalyticsEngine.swift, IntelligenceEngine.swift, NoopMetricSheet.swift, NoopLogModels.swift, project.yml und Config/BundleId.xcconfig. Lizenz und Urheberhinweise stehen in LICENSE und NOTICE. Nur für nichtkommerzielle Verwendung gemäß Lizenz.
