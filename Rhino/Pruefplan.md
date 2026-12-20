# HRV mit einem WHOOP 4.0 prüfen

Dieser Versuch prüft die Robustheit gegen Datenlücken. Das Band liefert keine unabhängige Referenz für Genauigkeit.

## Wiederholbarer Test

Mit bash Rhino/test.sh starten. Die synthetische Reihe enthält drei Fenster mit 40 ms und drei mit 80 ms. Der Mittelwert aller sechs Fenster beträgt 60 ms. In der Kontrollfassung können die ersten drei allein 40 ms und die letzten drei allein 80 ms ergeben. In diesem Versuch muss mindestens ein Drittel der Fenster in jedem Drittel der zugelassenen Fensterfolge gültig sein. Die bisherige Mindestzahl von drei Fenstern und die Hälfte insgesamt gelten weiter. Im Tiefschlafmodus beziehen sich die Drittel nur auf die ausgewählten Fenster. Die Schwellen sind experimentell.

## Praxistest

- 14 Nächte denselben Sitz und dieselbe Messstelle nutzen. Zeit im Bett, letzte wache Uhrzeit, erinnerte Wachphasen und Aufstehen vor dem Blick in die App notieren.
- Lokale Daten für beide Algorithmen identisch halten. Vor manuellen Korrekturen die automatische Auswertung sichern. Keine persönlichen Messdaten auf GitHub hochladen.
- In Woche eins die Ursachen für Lücken prüfen. In Woche zwei die Regeln unverändert lassen. Zahl der verworfenen Nächte, nutzbare Fenster, absolute Abweichung der Aufwachzeiten und verpasste erinnerte Wachphasen vergleichen.
- Den Anteil fehlender Nächte immer mit angeben. Weniger ausgegebene Zahlen können den Eindruck höherer Genauigkeit erzeugen. Eine unabhängige Referenz ist für eine Aussage zur absoluten Genauigkeit erforderlich.
