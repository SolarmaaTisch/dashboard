# Entscheide und bekannte Lücken

Diese Liste lesen Planer und Prüfer vor jeder Arbeit. Ein hier aufgeführter Punkt ist **kein** neuer Befund, solange eine Änderung ihn nicht verschlechtert. Neue Abweichungen kommen nur mit Tins OK auf die Liste.

## Bewusste Entscheide

| Nr. | Entscheid | Grund | Seit |
|---|---|---|---|
| E1 | Ausfallverhalten der Abregelung ist pro Anlage wählbar: `halten` (Standard), `einspeisung`, `aus`. «Halten» lässt die letzte Grenze stehen, bis der Zähler zurück ist oder der Preis positiv wird. | Wunsch von Tin: nicht automatisch freigeben, dafür alarmieren (Lampe, Push, E-Mail). | 11.11.2026 |
| E2 | Tagessummen werden aus der Leistung integriert, nicht aus Zählerständen. | Funktioniert mit jedem Gerät, auch ohne Energiezähler-Register. Für Abrechnung ist smart-me massgebend, nicht der Pi. | 10.11.2026 |
| E3 | Das Anlagen-Dashboard auf dem Pi ist im Kundennetz ohne Anmeldung sichtbar; Wohnungsdaten, Rechnungen und Wartung nur mit Login. | Einfache Bedienung im Einfamilienhaus. | 10.11.2026 |
| E4 | Die App auf dem Pi läuft im Heimnetz über HTTP. Zugriff von aussen nur über das Portal (HTTPS) oder VPN, nie per Portfreigabe. | Kein Zertifikat für lokale Adressen. | 11.11.2026 |
| E5 | Solaranteil pro Wohnung wird live nach Verbrauch verteilt. | Anzeige, keine Abrechnung. | 10.11.2026 |
| E6 | Fernbefehle des Portals (Update, Konfiguration) nur von Solarmaa-Konten mit Zwei-Faktor-Anmeldung; der Pi lehnt sie während einer aktiven Abregelung ab. | Portal ist das lohnendste Angriffsziel. | 13.11.2026 |
| E7 | Fernwartung ist pro Anlage ausgeschaltet, bis in der Pi-Konfiguration `[portal] fernwartung = true` steht. Ist sie ein, darf die Konfiguration über das Portal ganz geändert werden, auch Abregelung, Alarme und Haus. Nur vor Ort änderbar bleiben `[portal]`, `[server]`, `[daten]` (Schutz vor Aussperren) und der Wechsel in den Demo-Modus. Jeder Fernbefehl, «Neuen Pi-Token erzeugen» und «Anlage löschen» verlangen ein Solarmaa-Konto mit Zwei-Faktor. Die maskierte Konfiguration liegt bei eingeschalteter Fernwartung in der Portal-Datenbank. | Entscheid von Tin: alles von fern, aber nur durch Solarmaa mit Zwei-Faktor. | 13.11.2026 |
| E8 | Anlagedoku im Portal: Dokumente liegen pro Anlage in einem privaten Supabase-Storage-Bucket. Nur Solarmaa-Konten mit Zwei-Faktor laden hoch, ändern, löschen und sehen interne Dokumente; Kunden sehen nur die als «auch für Kunde» freigegebenen Dokumente ihrer Anlage. Standard beim Hochladen ist «nur Solarmaa». Erlaubt: PDF, JPEG, PNG, WebP bis 20 MB; Kategorien Schema, Datenblatt, Foto, Protokoll, Sonstiges. Keine gemeinsame Bibliothek. | Entscheid von Tin. | 14.11.2026 |
| E9 | Updates nur als von Solarmaa signierte Pakete (geplant, noch nicht umgesetzt). Unterschrieben wird mit USB-Sicherheitsschlüsseln (FIDO, z. B. YubiKey): ein Hauptschlüssel bei Tin, ein Ersatzschlüssel bei einer zweiten Vertrauensperson von Solarmaa. Zwei Kanäle: «test» (zuerst nur Test-Pi) und «stabil» (alle Kunden). Ein Update startet nicht, solange eine Abregelung aktiv ist oder die Freigabe eines Wechselrichters aussteht. Standardannahmen: Paket öffentlich abrufbar (keine Geheimnisse darin), Ablage im Supabase-Storage, Hochladen über das Dashboard, kein Ablaufdatum der Freigaben, Repository erst nach dem ersten erfolgreichen Paket-Update privat. | Entscheid von Tin. | 17.11.2026 |
| E10 | Portal Stufe 4: Geräte im Portal, PVGIS-Vergleich, Wartung, Nachrichten (Teile 1–3 ausgeliefert 08.12.2026). PVGIS: 12 erwartete Monatswerte trägt Solarmaa pro Anlage aus der eigenen Planung ein (Zwei-Faktor), kein automatischer Abruf; verglichen werden nur Tage mit Daten; bewertet erst ab 9 Tagen mit Daten und ≥ 90 % der Tage, laufender Monat ab dem 10.; «auffällig» ab mehr als 15 % unter Erwartung; Kunde sieht den Vergleich. Wartung: pro Anlage Arbeiten mit Intervall und letztem Datum, 30 Tage Vorlauf; Kunde sieht Arbeiten ohne interne Bemerkung, pro Arbeit «nur Solarmaa» stellbar (lesbar nur mit Zwei-Faktor). Nachrichten: Kunde schreibt Solarmaa pro Anlage, Solarmaa antwortet im Portal (Lesen/Antworten nur mit Zwei-Faktor); max. 4000 Zeichen, 10/h und 30/Tag; keine Anhänge; kein KI-Assistent. E-Mail-Hinweise vorerst keine (nur Anzeige im Portal), folgen erst mit einem festgelegten Mailkonto. | Entscheide von Tin. | 08.12.2026 |

## Bekannte Lücken (offen, als Aufgaben geführt)

| Nr. | Lücke | Risiko | Geplant |
|---|---|---|---|
| L1 | Updates sind nicht signiert: Wer auf `stabil` pushen kann, erhält Root-Rechte auf jedem Pi. | hoch | Repository privat, Zwei-Faktor bei GitHub, Branch-Schutz; Signaturprüfung als eigene Aufgabe |
| L2 | Das Portal prüft eingehende Messwerte nicht auf Wertebereich und Plausibilität. | mittel | Stufe 2 |
| L3 | Das Portal zeigt «offline», alarmiert Solarmaa aber nicht, wenn ein Pi ausbleibt. | hoch für den Betrieb | Stufe 2 (bis dahin `lebenszeichen_url`) |
| L4 | Geräte- und Cloud-Passwörter stehen im Klartext in `/etc/solarmaa-dash/config.toml` (Dateirechte 660, root und Dienst). | mittel | offen |
| L5 | Kein Geräteadapter und kein Steuerprofil ist an echter Hardware geprüft (`geprueft = false`). Register des PIKO CI stammen aus Auszügen. | hoch vor dem Feldtest | Feldtest in Stufen: Simulation, ein Wechselrichter, alle |
| L6 | Es gibt nur ein Supabase-Projekt (Produktion). Getestet wird gegen lokale Postgres-Instanz und Attrappe. | mittel | zweites Projekt für Tests |
| L7 | Der Demo-Modus (`[haus] demo = true`) legt Benutzer mit bekanntem Passwort an. | hoch, falls auf Kundenanlage | Installations-Checkliste |
