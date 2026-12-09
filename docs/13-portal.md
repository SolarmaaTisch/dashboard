# Solarmaa-Portal (Stufen 1, 3 und 4)

Zentrale Webseite für alle Anlagen: Solarmaa sieht jede Anlage mit Status und Störungen, Kunden sehen ihre eigene, von überall, mit HTTPS und ohne App-Installation.

```mermaid
flowchart LR
  PI[Pi beim Kunden] -- "alle 60 s, ausgehend, HTTPS" --> DB[(Supabase<br/>Datenbank + Anmeldung)]
  WEB[Portal-Webseite<br/>Vercel] -- "liest, was die Datenbank erlaubt" --> DB
  K[Kunde / Solarmaa<br/>Handy, PC] --> WEB
```

- **Pi → Portal:** Der Pi meldet sich von sich aus (keine Portfreigabe beim Kunden) und schickt Messwert, Tagessummen, Störungen und Abregelstatus. Ohne Internet läuft vor Ort alles weiter, das Portal zeigt «offline».
- **Zugriff:** Die Datenbank prüft jede Zeile (Row Level Security). Solarmaa-Konten sehen alle Anlagen, Kunden nur zugeordnete, alle anderen nichts. Geprüft in einer lokalen Postgres-Datenbank mit denselben Regeln.
- **Pi-Token:** Jede Anlage hat einen geheimen Token. Gespeichert ist nur sein Hash. Geht ein Pi verloren, im Portal «Neuen Pi-Token erzeugen».

- **Fernwartung (Stufe 3):** Solarmaa-Konten mit Zwei-Faktor-Anmeldung können pro Anlage ein Update auslösen und die Konfiguration ändern, sofern die Fernwartung auf dem Pi eingeschaltet ist. Siehe Kapitel «Fernwartung» unten.
- **Update-Pakete (E9):** Öffentlicher Storage-Bucket `pi-pakete` für signierte Pakete der Pis. Hochladen nur über das Supabase-Dashboard; für angemeldete und nicht angemeldete Konten gibt es keine erlaubende Regel, dazu drei einschränkende (`pakete_schranke_hochladen`, `…_aendern`, `…_loeschen`). Noch nicht eingespielt. Am echten Projekt ungeprüft: ob das Hochladen im Dashboard trotz der einschränkenden Regeln geht (es nutzt die Dienstrolle) und wie lange die öffentliche Ablage eine ersetzte `freigabe.txt` zwischenspeichert. Ablauf: [15-update-pakete.md](15-update-pakete.md).
- **Wartung (Stufe 4, Teil 3):** Pro Anlage Wartungsarbeiten mit Intervall, Fälligkeit und «erledigt»; Solarmaa sieht Fälliges schon in der Anlagenliste. Siehe Kapitel «Wartung» unten. Noch nicht ausgeliefert.
- **Nachrichten (Stufe 4, Teil 4):** Pro Anlage schreiben Kunde und Solarmaa einander im Portal; Zeichen «neu» in der Anlagenliste. Keine E-Mail. Siehe Kapitel «Nachrichten» unten. Noch nicht ausgeliefert.
- **Anlagedoku:** Pro Anlage Dokumente (PDF, Bilder) mit Sichtbarkeit pro Dokument. Siehe Kapitel «Anlagedoku» unten. Ausgeliefert am 14.11.2026: Datenbank, privater Bucket `anlagedoku` und 7 Regeln im Supabase-Projekt eingespielt und kontrolliert, Portal aus `stabil` veröffentlicht. Im echten Projekt geprüft (nur Datenbank): Hochladen ohne Reservierung wird abgewiesen, auch mit Zwei-Faktor. Hochladen, Abrufen und Löschen über die Storage-Schnittstelle sind erst mit dem ersten echten Dokument geprüft.

Noch nicht gebaut: Hausansicht und Rechnungen im Portal, Alarm an Solarmaa bei ausbleibendem Pi (Stufe 2).

> **Stand der Stufe 3 (14.11.2026):** ausgeliefert. Datenbankstruktur im Supabase-Projekt eingespielt, Portal-Seite veröffentlicht, Pi-Stand 1.6.0 auf dem Branch `stabil`. Pis im Feld erhalten 1.6.0 erst mit dem nächsten Update von `stabil`.

## Stand (14.11.2026)

- Portal: **https://solarmaa-portal.vercel.app** (Vercel-Projekt `solarmaa-portal`, Team tisch1, verbunden mit diesem Repository, Ordner `portal/web`). Veröffentlicht wird nur der Branch `stabil`: Ein «Ignored Build Step» in den Vercel-Einstellungen überspringt Produktiv-Builds aus allen anderen Branches; sie ergeben nur Vorschauen (geschützt durch die Vercel-Anmeldung). Ein Stand von `stabil` wird im Vercel-Dashboard (Deployments → Promote to Production) veröffentlicht, solange im Projekt nicht `stabil` als Produktions-Branch eingetragen ist.
- Supabase-Projekt SolarmaaPortal: Struktur der Stufe 3 eingespielt (14.11.2026), TOTP-Zwei-Faktor eingeschaltet, offene Registrierung aus, Passwort-Mindestlänge 10, Portal-Adresse als Site URL gesetzt, ein Solarmaa-Admin eingetragen.
- Die Schritte 1 bis 4 unten sind damit erledigt und dienen als Nachschlagewerk.

## Einrichtung (einmalig)

### 1. Datenbankstruktur einspielen

Supabase → Projekt «SolarmaaPortal» → **SQL Editor** → «New query» → den ganzen Inhalt von [`portal/supabase/schema.sql`](../portal/supabase/schema.sql) einfügen → **Run**. Erwartet: «Success. No rows returned». Das Skript kann gefahrlos mehrfach ausgeführt werden.

### 2. Anmeldung absichern

Supabase → **Authentication**:
- **Sign In / Providers → Email:** «Allow new users to sign up» **ausschalten**. Sonst kann sich jeder ein Konto anlegen. Er sähe zwar keine Daten, soll aber gar nicht erst hineinkommen.
- **URL Configuration → Site URL:** die Adresse des Portals eintragen (z. B. `https://portal.solarmaa.ch`). Dorthin führen die Links in Einladungs- und Passwort-E-Mails.
- Passwort-Mindestlänge auf 10 stellen, «Leaked password protection» einschalten, falls im Plan enthalten.

### 3. Erstes Solarmaa-Konto

- Authentication → **Users → Add user → Create new user**: eigene E-Mail und ein Passwort, «Auto Confirm User» an.
- Dann im SQL Editor (E-Mail anpassen):

  ```sql
  insert into public.admins (user_id) select id from auth.users where email = 'deine.adresse@solarmaa.ch';
  ```

Weitere Solarmaa-Konten genauso. Kunden werden **nicht** in `admins` eingetragen.

### 4. Portal-Webseite veröffentlichen (Vercel)

- Neues Vercel-Projekt aus diesem Repository, **Root Directory: `portal/web`**, Framework «Other», kein Build-Befehl.
- Domain `portal.solarmaa.ch` zuweisen (DNS-Eintrag laut Vercel).
- Die Seite enthält nur den öffentlichen Supabase-Schlüssel (`portal/web/config.js`). Geheime Schlüssel braucht sie nicht.

## Anlage anbinden

1. Im Portal als Solarmaa anmelden → **Anlage hinzufügen** (Name, Ort, kWp).
2. Das Portal zeigt einmalig einen Block:

   ```toml
   [portal]
   url = "https://….supabase.co"
   schluessel = "sb_publishable_…"
   token = "…"
   fernwartung = true
   ```

   Die Zeile `fernwartung = true` erlaubt die Fernwartung dieser Anlage (Entscheid E7). Wer sie weglässt oder auf `false` setzt, schaltet die Fernwartung aus; das geht nur vor Ort. `pi/portal-verbinden.sh` trägt die Zeile ebenfalls ein.
3. Auf dem Pi: Wartung → Konfiguration → Laden → Block ans Ende einfügen → Speichern. Nach etwa einer Minute erscheint die Anlage im Portal als «online».

## Kunde freischalten

1. Supabase → Authentication → Users → **Invite user** (E-Mail des Kunden). Der Kunde erhält einen Link und setzt sein Passwort im Portal.
2. Im Portal die Anlage öffnen → «Zugriff für Kunden» → E-Mail eintragen → **Zugriff geben**.

Zugriff entziehen: gleiche Stelle, «Entfernen».

## Fernwartung (Stufe 3)

Grundlage sind die Entscheide E6 und E7 in [`ENTSCHEIDE.md`](ENTSCHEIDE.md).

### Wer darf was

- **Einschalten** lässt sich die Fernwartung nur auf dem Pi: `[portal] fernwartung = true`. Standard ist aus. Der Pi meldet den Schalter dem Portal; ist er aus, nimmt die Datenbank keine Befehle für die Anlage an und der Pi führt keine aus.
- **Befehle senden, Konfiguration lesen, «Neuen Pi-Token erzeugen», Anlage löschen:** nur Solarmaa-Konten (`admins`), deren Sitzung mit dem zweiten Faktor bestätigt ist. Das prüft die Datenbank, nicht die Webseite.
- Kunden und fremde Konten sehen weder Befehle noch Konfiguration.
- Es gibt genau zwei Befehle: **Update** und **Konfiguration**. Kein Befehl schreibt direkt auf ein Gerät.

### Was aus der Ferne änderbar ist

Die ganze Konfiguration, auch `[abregelung]`, `[benachrichtigung]` und `[haus]`. **Nur vor Ort** änderbar bleiben:

- `[portal]`, `[server]`, `[daten]` (sonst könnte man sich aussperren, auch den Schalter `fernwartung` selbst),
- `[abregelung] csv_pfad` (Pfad einer lokalen Datei; aus der Ferne gesetzt, liesse sich damit eine beliebige Datei des Pi einlesen),
- der Wechsel in den Demo-Modus (`quelle.typ = "demo"` bzw. das Entfernen aller Geräte bei `typ = "demo"`, `[haus] demo = true`; siehe Lücke L7).

Lokal wie aus der Ferne gilt ausserdem: `profil` ist immer der **Name** eines mitgelieferten Profils (Kleinbuchstaben, Ziffern, `_`), nie ein Pfad; und neue oberste Abschnitte, die das Programm nicht kennt, werden abgelehnt. Internet-Adressen müssen mit `https://` beginnen (`smartme.basis_url`, `easee.basis_url`) bzw. mit `http://` oder `https://` (`benachrichtigung.push.server`, `lebenszeichen_url`); `file://` und andere Schemata werden beim Speichern abgelehnt. Steht ein solcher Wert schon in einer bestehenden Datei (vor 1.6.0 erlaubt), startet der Dienst trotzdem: Push bzw. Lebenszeichen bleiben aus, smart-me/Easee melden einen Gerätefehler, und ein Alarm «Konfiguration: …» erscheint im Portal.

Geheime Werte (Passwörter, Tokens, API-Keys, ntfy-Thema, Lebenszeichen-Adresse) verlassen den Pi nie: Im Portal stehen sie als `********` und bleiben beim Speichern erhalten. Wer in einem Abschnitt etwas ändert, der ein solches verdecktes Geheimnis enthält (z. B. `host` oder `basis_url`), muss das Geheimnis neu eintippen. Das gilt auch, wenn Einträge wie `[[geraet]]` verschoben, eingefügt oder gelöscht werden (die Zuordnung läuft über die Reihenfolge). So kann niemand ein gespeichertes Passwort an eine andere Adresse schicken lassen. Mehrzeilige Zeichenketten (`'''`, `"""`) nimmt der Pi über das Portal nicht an. Steht ein Geheimnis in einer Form in der Datei, die sich nicht verdecken lässt (einfache Anführungszeichen, mehrzeilig), überträgt der Pi die Konfiguration gar nicht und schreibt eine Warnung ins Protokoll (`journalctl -u solarmaa-dash`; auch in `/api/wartung`, Feld `portal.konfig_hinweis`).

### Ablauf und Zustände

1. Im Portal die Anlage öffnen → Karte **Fernwartung** → Zwei-Faktor bestätigen.
2. «Update auslösen» oder «Konfiguration laden», bearbeiten, «Konfiguration senden» (jeweils mit Bestätigung).
3. Der Pi holt den Befehl bei seiner nächsten Meldung ab (etwa eine Minute), prüft ihn selbst und führt ihn höchstens einmal aus.
4. Das Ergebnis erscheint unter «Letzte Befehle».

| Anzeige | Bedeutung |
|---|---|
| wartet auf den Pi | angelegt, noch nicht abgeholt. Nach einer Stunde: **verfallen** |
| abgeholt, läuft | der Pi hat den Befehl. Die Nutzlast ist ab jetzt in der Datenbank gelöscht |
| erledigt | Konfiguration: der Dienst läuft nach dem Neustart mit der neuen Fassung. Update: das Update-Protokoll meldet «OK» oder «Bereits aktuell» (ab 1.7.0 nur signierte Pakete, siehe [15-update-pakete.md](15-update-pakete.md)) |
| fehler | abgelehnt oder fehlgeschlagen, mit Begründung des Pi |
| verschoben | Update nicht gestartet, weil abgeregelt wurde oder eine Freigabe ausstand (in der Datenbank Zustand «fehler» mit Text «Verschoben: …»). Später erneut senden |
| keine Quittung | abgeholt, aber seit 45 Minuten keine Antwort (Pi offline, Stromausfall). Eine späte Quittung kommt noch an |

Der Pi lehnt ab: bei ausgeschalteter Fernwartung, **während einer Abregelung** (auch im Modus `simulation`) und solange danach die Freigabe eines Wechselrichters aussteht (Zustand nach dem Start unbekannt, letzte Vorgabe unter Nennleistung oder Schreibfehler), solange ein anderer Befehl läuft, ab dem siebten Befehl in einer Stunde, bei ungültiger Konfiguration, bei einer Änderung an gesperrten Abschnitten und wenn die Konfiguration auf dem Pi seit dem Laden im Portal geändert wurde («neu laden»).

Fristen: Befehl verfällt nach 1 Stunde; fehlender Neustart wird nach 5 Minuten, fehlendes Update-Ergebnis nach 20 Minuten als Fehler quittiert. Wie lange ein Update auf einem echten Pi dauert, ist nicht gemessen.

Startet der Dienst mit einer aus der Ferne gespeicherten Konfiguration nicht, spielt er die vorherige Fassung zurück und meldet das als Fehler. Ein Fehler, der erst später im Betrieb auftritt, wird nicht automatisch zurückgesetzt. Jede vorherige Fassung liegt auf dem Pi unter `/var/lib/solarmaa-dash/config-sicherung` (`…-portal.toml`).

### Zwei-Faktor einrichten

- Supabase → **Authentication → Multi-Factor**: TOTP («Authenticator App») muss eingeschaltet sein. **Am Projekt prüfen**, von der Entwicklungsumgebung aus nicht sichtbar.
- Im Portal: Anlage öffnen → Fernwartung → «Zwei-Faktor einrichten» → QR-Code mit einer Authenticator-App scannen → Code eingeben. Bei jeder neuen Anmeldung wird der Code einmal verlangt.
- Die Ersteinrichtung ist «wer zuerst kommt»: Wer das Passwort eines Solarmaa-Kontos ohne eingerichteten Faktor kennt, kann selbst einen einrichten. Darum richten **alle** Solarmaa-Konten den Faktor ein, sobald die neue Portal-Seite veröffentlicht ist, und **bevor** auf der ersten Anlage `fernwartung = true` steht.
- Faktor verloren: in Supabase unter Authentication → Users beim Konto den Faktor entfernen, dann neu einrichten.

### Auslieferung der Stufe 3 (Reihenfolge einhalten)

1. `portal/supabase/schema.sql` im Supabase-Projekt einspielen. Die bisherige Portal-Seite und Pis mit Version 1.5.0 laufen damit unverändert weiter (geprüft mit `tests/portal/run.sh`, Abschnitt «Bestehende Datenbank hochziehen»). Ab jetzt verlangt «Neuen Pi-Token erzeugen» den zweiten Faktor.
2. Pi-Stand 1.6.0 auf `stabil`. Ein Pi 1.6.0 verträgt auch die alte Datenbank.
3. Portal-Seite veröffentlichen. Sie braucht die neue Datenbank (Spalte `fernwartung`); in umgekehrter Reihenfolge bliebe die Anlagenliste leer.
4. **Sofort danach** richten alle Solarmaa-Konten ihren zweiten Faktor ein (das geht erst mit der neuen Seite).
5. Erst dann pro Anlage `fernwartung = true` eintragen (vor Ort oder per VPN), wenn der Kunde der Fernwartung zugestimmt hat. Achtung: Der Block, den das Portal beim Anlegen zeigt, und `pi/portal-verbinden.sh` enthalten die Zeile bereits.

## Anlagedoku

Grundlage ist der Entscheid E8 in [`ENTSCHEIDE.md`](ENTSCHEIDE.md). Pro Anlage lassen sich Dokumente ablegen: Schema, Datenblatt, Foto, Protokoll, Sonstiges. Erlaubt sind PDF, JPEG, PNG und WebP bis 20 MB. Eine gemeinsame Bibliothek für mehrere Anlagen gibt es nicht.

### Wer darf was

| | Solarmaa mit Zwei-Faktor | Solarmaa ohne Zwei-Faktor | Kunde der Anlage | anderes Konto, nicht angemeldet |
|---|---|---|---|---|
| Dokumente «nur Solarmaa» sehen | ja | nein | nein | nein |
| Dokumente «auch für Kunde» sehen und herunterladen | ja | nein | ja | nein |
| hochladen, umbenennen, Sichtbarkeit ändern, löschen | ja | nein | nein | nein |

- Beim Hochladen ist «nur Solarmaa» vorgewählt. Ein Kunde sieht ein Dokument erst, wenn es fertig hochgeladen und auf «auch für Kunde» gestellt ist; ohne freigegebenes Dokument sieht er die Karte gar nicht.
- Das prüfen die Datenbank (Tabelle `dokumente`, Funktionen `dokument_…`) und die Regeln auf dem Storage-Bucket `anlagedoku`, nicht die Webseite. Der Bucket ist privat: Es gibt keine öffentlichen Adressen, jede Datei wird mit der Anmeldung abgerufen.
- Neben den erlaubenden Regeln stehen für `anlagedoku` einschränkende Regeln (`as restrictive`, für alle Rollen): Legt später jemand eine weiter gefasste Regel auf `storage.objects` an (etwa für einen anderen Bucket, aber ohne Filter auf den Bucket), bleibt `anlagedoku` trotzdem geschützt; Ändern einer Datei ist nie erlaubt.
- **Typ und Inhalt:** Die *Typangabe* einer Datei (`Content-Type`) prüfen drei Stellen: Datenbank (`dokument_anlegen` und `dokument_fertig`), Bucket (erlaubte Typen) und Webseite. Den *Inhalt* (die ersten Bytes) prüft nur die Webseite beim Hochladen; die Datenbank kann die Datei nicht lesen. Wer an der Webseite vorbei eine Datei mit falscher Typangabe hochlädt (nur Solarmaa mit Zwei-Faktor kann das), wird darum nicht aufgehalten. Abgefedert wird das bei der Anzeige: Das Portal liefert jede Datei mit dem festen Typ aus seiner eigenen Liste aus, zeigt Bilder nur als Bild (`<img>`) und lädt PDFs nur herunter. Eine Datei wird nie als HTML oder SVG im Browser geöffnet.
- Bilder werden in der Seite angezeigt, PDFs nur heruntergeladen (keine Vorschau im Browser). Der Dateiname beim Herunterladen ist bereinigt.
- **Keine Passwörter oder Zugangsdaten** in Dokumenten ablegen. Fotos können den Aufnahmeort (GPS) enthalten; das Portal entfernt ihn nicht. Wer das nicht will, entfernt die Angaben vor dem Hochladen.
- Eine Anlage mit Dokumenten lässt sich nicht löschen: zuerst alle Dokumente löschen.

### Ablauf und Zustände

1. **Hochladen:** Das Portal reserviert einen Speicherort (`dokument_anlegen`, Zustand «unvollständig»), lädt die Datei genau dorthin (`<anlage>/<dokument>.<endung>`, der Dateiname des Nutzers kommt nie in den Pfad) und meldet sie fertig (`dokument_fertig`). Die Datenbank prüft dabei Typ und Grösse der gespeicherten Datei. Eine Reservierung gilt eine Stunde.
2. **Unvollständig:** Ist das Hochladen abgebrochen (Verbindung weg, Datei abgewiesen), bleibt der Eintrag für Solarmaa als «unvollständig» stehen, mit «Fertigstellen» und «Löschen». Kunden sehen ihn nie.
3. **Löschen** (zweimal tippen): Zuerst wird das Dokument in der Datenbank zum Löschen markiert (für den Kunden sofort weg), dann die Datei im Bucket gelöscht, dann der Eintrag. Liegt die Datei noch im Bucket, lehnt die Datenbank das Entfernen des Eintrags ab («Datei noch vorhanden, erneut versuchen»); der Eintrag steht dann als «wird gelöscht» in der Liste und lässt sich erneut löschen.
4. Über die normale Schnittstelle lässt sich eine fertige Datei nicht überschreiben (keine Regel für Ändern; siehe Restrisiko «Signierte Upload-Links»). Für eine neue Fassung ein neues Dokument hochladen und das alte löschen.

### Restrisiken

- **Signierte Links:** Supabase Storage kann zeitlich begrenzte Links erzeugen (`/object/sign`). Das Portal nutzt sie nicht. Ob ein Konto, das eine Datei lesen darf, selbst einen solchen Link erzeugen kann, ist am echten Projekt nicht geprüft. Ein so erzeugter Link bliebe bis zu seinem Ablauf gültig, auch wenn das Dokument danach auf «nur Solarmaa» gestellt oder der Zugriff des Kunden entfernt wird. Darum: Was ein Kunde einmal sehen konnte, gilt als ihm bekannt.
- **Signierte Upload-Links:** Supabase Storage kann auch Links zum Hochladen erzeugen (`/object/upload/sign`, mit «upsert» auch zum Überschreiben). Die Regeln werden nur beim Erzeugen des Links geprüft, nicht beim Hochladen selbst. Ein Solarmaa-Konto mit Zwei-Faktor, das gerade einen reservierten Pfad hat, könnte sich so einen Link erzeugen und damit innerhalb der Gültigkeit des Links eine bereits fertige Datei ersetzen; `dokument_fertig` prüft dann Typangabe und Grösse nicht erneut. Das Portal nutzt solche Links nicht. Wie genau Supabase hier die Regeln anwendet, ist am echten Projekt nicht geprüft. Betroffen ist nur, wer ohnehin alle Dokumente ändern und löschen darf.
- **Zwischenspeicher:** Ob Supabase eine Datei nach dem Wechsel auf «nur Solarmaa» noch kurz aus einem Zwischenspeicher (CDN) ausliefert, ist nicht geprüft. Das Portal lädt Dateien immer mit `cache: no-store` und speichert sie mit `Cache-Control: no-store`.
- Wer eine heruntergeladene Datei hat, behält sie. Die Sichtbarkeit wirkt nur auf künftige Abrufe.

### Auslieferung der Anlagedoku (Reihenfolge einhalten)

1. `portal/supabase/schema.sql` im Supabase-Projekt einspielen (SQL Editor). Das legt die Tabelle `dokumente`, die Funktionen, den Bucket `anlagedoku` und dessen Regeln an. Die bisherige Portal-Seite läuft damit unverändert weiter (geprüft mit `tests/portal/run.sh`, Abschnitt «Eingespielte Datenbank (Stufe 3) hochziehen»).
2. Im Supabase-Dashboard kontrollieren:
   - **Storage → Buckets:** `anlagedoku` vorhanden, **nicht** «Public», Grenze 20 MB, erlaubte Typen `application/pdf`, `image/jpeg`, `image/png`, `image/webp`.
   - **Storage → Policies** (bzw. Database → Policies, Tabelle `storage.objects`): erlaubend genau `anlagedoku_lesen` (SELECT), `anlagedoku_hochladen` (INSERT), `anlagedoku_loeschen` (DELETE), alle für `authenticated`; einschränkend (restrictive) `anlagedoku_schranke_lesen`, `…_hochladen`, `…_aendern`, `…_loeschen` für `public`. Keine erlaubende UPDATE-Regel, keine weiteren Regeln für diesen Bucket.
   - Meldet der SQL Editor beim Einspielen einen Rechtefehler bei `storage.buckets` oder `create policy … on storage.objects`, **abbrechen** und melden; nicht über das Dashboard «nachbauen».
3. Dann die Portal-Seite von `stabil` veröffentlichen. Ohne neue Datenbank zeigt die neue Seite «Dokumente nicht verfügbar», der Rest läuft weiter.
4. Ein Testdokument hochladen («nur Solarmaa»), mit einem Kundenkonto prüfen, dass es nicht sichtbar ist, dann freigeben und erneut prüfen. Danach löschen.

**Grenzen des Plans:** Speicherplatz, Datenverkehr und maximale Dateigrösse des Supabase-Plans im Dashboard (Settings → Usage bzw. Billing) prüfen. Hier sind sie nicht angenommen; die Grenze von 20 MB pro Datei setzt der Bucket, falls der Plan sie zulässt.

### Datenschutz

Dokumente können Personendaten enthalten (Namen, Adressen, Fotos von Gebäuden mit Aufnahmeort). Sie liegen bei Supabase (Region des Projekts). Vor dem Einsatz mit echten Kunden: Auftragsverarbeitungsvertrag mit Supabase abschliessen (siehe «Vor dem Start mit echten Kunden»), Datenschutzerklärung um die Anlagedoku ergänzen und mit dem Kunden klären, welche Dokumente freigegeben werden. Beim Löschen einer Anlage (erst nach dem Löschen aller Dokumente möglich) bleibt nichts im Bucket zurück; ob Supabase gelöschte Dateien noch in Sicherungen hält, ist eine Frage an den Anbieter.

### Geprüft und nicht geprüft (Anlagedoku)

Geprüft, nur lokal:

- Datenbankregeln in einer lokalen Postgres-Datenbank mit nachgebildetem Storage-Schema (`tests/portal/stub.sql`): neue Datenbank, wiederholt eingespielt (auch nach Verstellen des Buckets), hochgezogen von Stufe 1 und vom eingespielten Stand der Stufe 3 (`tests/portal/test_dokumente.sql`).
- Portal-Seite im Handy-Format gegen die Attrappe (`tests/portal/run.sh --browser`): Hochladen, Vorschau, Herunterladen, Umbenennen, Sichtbarkeit, Löschen, Ablehnungen, Kunde und fremdes Konto, verspätete Antworten, Abmelden während Laden und Hochladen.

Am echten Projekt nachgesehen (14.11.2026, nur lesend):

- Spalten von `storage.buckets` und `storage.objects`; beide gehören `supabase_storage_admin`, RLS auf `storage.objects` ist an. Noch kein Bucket vorhanden.
- Auf `storage.objects` gibt es heute **keine** Regeln (Policies).
- Die Rolle `postgres` hat `BYPASSRLS` und darf `storage.objects` lesen. Damit können `dokument_fertig` und `dokument_loeschen` (security definer, Eigentümer `postgres`) die Datei im Bucket nachsehen.
- `storage.foldername`, `storage.filename`, `storage.extension` existieren.

**Nicht geprüft** (nur am echten Projekt möglich):

- Das Einspielen selbst: Einfügen in `storage.buckets` und `create policy` auf `storage.objects` als Rolle `postgres`.
- Die Storage-Schnittstelle von Supabase im Detail: Pfade (`/storage/v1/object/anlagedoku/…`, `…/object/authenticated/…`, Löschen mit `prefixes`), `x-upsert`, Statuscodes und Form der Fehler, Antwort beim Löschen, Feldnamen `size` und `mimetype` in `metadata`, ob Grenze und erlaubte Typen des Buckets durchgesetzt werden, ob Storage beim Hochladen und Löschen die Regeln wie nachgebildet anwendet.
- Zwischenspeicher (CDN) nach einem Wechsel der Sichtbarkeit; ob Kunden selbst signierte Links erzeugen können.
- Die Inhalts-Sicherheitsrichtlinie (`img-src … blob:`) auf Vercel; Herunterladen auf iOS und Android.

## Geräte im Portal (Stufe 4, Teil 1)

> **Stand (08.12.2026):** ausgeliefert am 08.12.2026 (Datenbank eingespielt, Portal aus `stabil` fd5bc5c veröffentlicht; Test-Pi meldet danach weiter). Grundlage: Entscheid E10 in [`ENTSCHEIDE.md`](ENTSCHEIDE.md). Kein neuer Pi-Stand nötig: alles kommt aus dem, was Pi 1.5.0 und 1.6.0 schon melden.

Was als `[[geraet]]` der Anlage eingetragen ist, sieht der Eigentümer (und Solarmaa) wie im Pi-Dashboard. Mieterzähler (`[[haus.einheit.zaehler]]`) kommen nicht ins Portal.

- **Jetzt:** Batterie-Kachel wie bisher (Ladestand, «ca.» bei geschätztem Ladestand, lädt/entlädt). Pro Wallbox eine Kachel mit Name, Leistung und Status; bei nur einer Wallbox heisst sie wie bisher «Auto». Weitere Verbraucher (Stecker, Wärmepumpe usw.) als Liste mit Name und Leistung («–» ohne Messwert), nur live.
- **Heute:** «Batterie geladen» und «Batterie entladen» (nur wenn der Pi die Werte meldet und eine Batterie da ist), «davon Auto» (nur wenn Energie geflossen ist).
- **Tagesverlauf:** Auto als gestrichelte Linie im bisherigen Diagramm; eigenes Diagramm «Batterie» mit Ladestand (0–100 %, rechte Achse) und Leistung um die Nulllinie (oben Entladen, unten Laden), nur wenn Batteriewerte vorhanden sind.
- **Zwei-Faktor in der Anlagenliste:** Solarmaa-Konten können den Code schon in der Liste bestätigen. Eingerichtet wird der Faktor weiterhin in der Karte «Fernwartung».

### Prüfung der Meldungen (Lücke L2)

`pi_melden()` nimmt nur noch Werte an, die Sinn ergeben, und bricht dabei nie ab (sonst erschiene die Anlage offline und Fernbefehle blieben liegen):

- Zahlen nur als JSON-Zahl im Bereich: Leistungen ±10 MW, Ladestand 0–100 %, Tageswerte 0–100 MWh. Alles andere (Text, zu gross, negativ bei Energie) wird `null`; fehlende Pflichtwerte der Tageswerte wie bisher 0, Batterie geladen/entladen bleiben `null` (= nicht gemeldet).
- Vom Momentwert wird nur gespeichert, was das Portal liest: `pv_w`, `load_w`, `grid_w`, `battery_w`, `soc`, `soc_geschaetzt`, `verbraucher` (höchstens 20; je `name` bis 60 Zeichen ohne Steuer- und Richtungszeichen, `art` nur `wallbox` oder `geraet`, `w`, `status` bis 40 Zeichen, `laedt`). Zählerstände, `sitzung_wh`, `relais` usw. fallen weg.
- `abregelung` nur als Objekt, `alarme` nur als Liste, `stoerung` und `fernwartung` nur bei `true`.
- **Neue Felder einer künftigen Pi-Version** müssen in `live_bereinigen()` bzw. `heute_bereinigen()` nachgetragen werden, sonst kommen sie im Portal nicht an (Hinweis auch in `pi/solarmaa_dash/portal.py`).
- Nicht abgedeckt: Eine Meldung, die gar kein gültiges JSON ist (z. B. `NaN` aus Python), lehnt schon Supabase ab, bevor `pi_melden()` läuft.

Neue Spalten: `messwerte.ev_w` (Auto, Summe der Wallboxen, 5-Minuten-Mittel), `tageswerte.charge_wh` und `discharge_wh`. Lesbar wie die übrigen Spalten (Kunde nur eigene Anlage).

### Auslieferung (Reihenfolge einhalten)

1. `portal/supabase/schema.sql` im Supabase-Projekt einspielen (SQL Editor). Bestand bleibt; die bisherige Seite und Pis 1.5.0/1.6.0 laufen unverändert weiter (geprüft mit `tests/portal/run.sh`, Abschnitt «Eingespielte Datenbank (Anlagedoku) hochziehen», mit echten Meldungen von 1.5.0 und 1.6.0). Der Bucket `pi-pakete` (E9) wird dabei leer mit angelegt.
2. Kontrolle: Bei einer Anlage, die sich meldet, steigt `letzter_kontakt` weiter (Table Editor → `anlagen`). Bleibt er stehen, Seite nicht veröffentlichen und melden.
3. Portal-Seite von `stabil` veröffentlichen. In umgekehrter Reihenfolge lädt die neue Seite den Verlauf ohne Auto und Batterie (Rückfall), alles andere läuft.

### Geprüft und nicht geprüft (Geräte)

- Geprüft, nur lokal: Datenbankregeln und Bereinigung (`tests/portal/test_geraete.sql`) auf neuer und hochgezogenen Datenbanken; echter Pi-Code (Demo) gegen die Attrappe (`pi_ablauf.py`); Seite im Handy-Format mit zwei Wallboxen (eine ohne Daten), HTML im Gerätenamen, ohne und mit Batterie, 320 px Breite, Datenbank ohne `ev_w` (`browser.js`).
- Nicht geprüft: echte Wallboxen und Stecker (L5), das Einspielen am echten Projekt, die Antwort von PostgREST bei fehlender Spalte (angenommen 400, wie in der PostgREST-Doku).

## Ertrag gegen Planung (PVGIS, Stufe 4, Teil 2)

> **Stand (08.12.2026):** ausgeliefert am 08.12.2026 (Datenbank eingespielt, Portal aus `stabil` a8254c0 veröffentlicht; Test-Pi meldet danach weiter). Grundlage: Entscheid E10 in [`ENTSCHEIDE.md`](ENTSCHEIDE.md). Kein Pi-Code: Das Ist kommt aus den Tageswerten, die die Pis schon melden.

Solarmaa trägt pro Anlage 12 erwartete Monatswerte (kWh) aus der eigenen PVGIS-Planung ein. Es gibt keinen automatischen Abruf bei PVGIS. Ein Satz Werte gilt für alle Jahre.

- **Karte «Ertrag gegen Planung»** in der Anlage: Jahresauswahl (vom ersten Jahr mit Daten bis heute), Diagramm (Balken = Ist, Strich = Erwartung) und Tabelle mit Monat, Erwartet, Ist, Abweichung in % und «Tage mit Daten» (Tage mit Daten / Tage seit Monatsanfang bzw. seit der Anbindung, bis gestern). Darunter die Jahreszeile «<Jahr> bis gestern» (laufendes Jahr) bzw. «<Jahr>» (vergangene Jahre).
- **Ist** = Summe der vom Pi gemessenen Tagesproduktion (`tageswerte.pv_wh`), nur bis gestern; «heute» gilt in Europe/Zurich. Fester Hinweis in der Karte: Abregelung bei negativen Preisen und Messausfälle senken den Wert.
- **Nur Tage mit Daten vergleichen:** Pro Monat wird das Ist mit dem Teil der Erwartung verglichen, der auf die Tage mit Daten fällt: Monatserwartung × Tage mit Daten / Tage des Monats. Fehlende Tage (Messausfall, laufender Monat, Monat der Anbindung) drücken die Abweichung damit nicht nach unten. Ist der Monat nicht vollständig mit Daten belegt, trägt er einen Stern («* Nicht an allen Tagen Daten (Monat noch nicht vorbei oder Messlücken): verglichen wird nur mit dem Teil der Erwartung, der auf die Tage mit Daten fällt.»).
- **Lücken:** Hat ein Monat an weniger als 90 % seiner Tage Daten (gezählt bis gestern und ab der Anbindung), steht «Lücken» statt einer Abweichung, und er wird nicht bewertet («An zu vielen Tagen fehlen Messdaten, darum keine Bewertung.»). Als Erwartung steht dann der Wert für alle Tage seit der Anbindung bis gestern, damit sichtbar bleibt, wie viel fehlt. Monate vor der Anbindung zeigen «keine Daten», nie 0 %.
- **Laufender Monat:** wird erst ab dem 10. bewertet (Datum in Europe/Zurich). Vorher steht die Abweichung grau da, aber nie «auffällig».
- **Mindestens 9 Tage mit Daten:** Jeder Monat wird erst ab 9 Tagen mit Daten bewertet (gleicher Gedanke wie beim laufenden Monat), vor allem der Monat der Anbindung: Wer am 31.10. angebunden wird, bekommt für Oktober mit einem Tag keine Bewertung. Darunter steht die Abweichung grau, nie «auffällig», und der Monat zählt nicht zur Jahreszeile. Die 90-%-Regel gilt zusätzlich.
- **Auffällig:** wenn die auf ganze Prozent gerundete Abweichung unter −15 % liegt (also ab «−16 %»; «−15 %» ist nicht auffällig). Gerundet wird kaufmännisch, halbe Prozent weg von null, genau wie angezeigt. Die Zahl ist rot, unter der Tabelle steht ein Hinweis mit Monaten und Jahr; Kunden lesen zusätzlich «Solarmaa prüft das.».
- **Jahreszeile:** zählt nur die bewerteten Monate zusammen (ohne Monate mit Lücken, ohne Monate vor der Anbindung, ohne grau angezeigte Monate: laufender Monat vor dem 10., Monate mit weniger als 9 Tagen mit Daten): Summe Ist gegen Summe der anteiligen Erwartungen dieser Monate, Tage ebenso summiert. Grund: Die Jahreszeile soll dasselbe aussagen wie die Monate darüber; ein Monat ohne Daten soll sie weder senken noch heben. Beispiel: Alle Monate liefern 99 % der Erwartung, Juli hat keine Daten → Juli «Lücken», Jahr −1 %, nicht auffällig. Gibt es noch keinen bewerteten Monat (z. B. am 5. Januar), steht «keine Bewertung».
- **Eintragen:** Das Formular zeigt die Werte in der Schreibweise des Portals (Tausender mit Apostroph, Dezimalpunkt, z. B. 1'000.5) und nimmt Dezimalpunkt oder -komma und Tausender mit Apostroph oder Leerzeichen an. «1.234» (Punkt, drei Stellen, ohne Apostroph) lehnt es als mehrdeutig ab, ausser es ist der unverändert angezeigte gespeicherte Wert. Leere Felder: «Bitte alle 12 Monate ausfüllen (0 ist erlaubt).»; negative Werte: «Juli: Der Wert darf nicht negativ sein.». Liegt ein Wert unter 10 % oder über dem 10-Fachen des Durchschnitts der 12 Werte, fragt das Portal nach («Juli: 1.2 kWh – wirklich so speichern?»); erst ein zweites Tippen auf «Ja, so speichern» speichert. Jede Änderung im Formular nimmt die Rückfrage zurück.
- **Wer sieht was:** Kunden sehen den Vergleich ihrer Anlage, aber kein Formular; ohne eingetragene Werte sehen sie die Karte nicht. Solarmaa sieht die Karte immer; Eintragen, Ändern und «Werte löschen» nur mit Zwei-Faktor (sonst ein Hinweis).
- **Datenbank:** Tabelle `pvgis_erwartung` (eine Zeile pro Anlage, `kwh` mit genau 12 Werten von 0 bis 10 000 000 kWh, wird mit der Anlage gelöscht; `geaendert_von` für niemanden per REST lesbar). Schreiben nur über `pvgis_setzen()` und `pvgis_loeschen()` (Solarmaa mit Zwei-Faktor, die Funktionen prüfen das selbst). `pvgis_vergleich(anlage, jahr)` liefert pro Monat Erwartung, Ist, Tage mit Daten, Tage bis gestern, Tage des Monats und Tage seit der Anbindung sowie das erste Datum mit Daten; Kunden nur für die eigene Anlage, sonst niemand. Bewertet wird in der Seite.
- **Rückfall:** Kennt die Datenbank `pvgis_vergleich()` noch nicht (404), blendet die Seite die Karte aus; alles andere läuft.

### Auslieferung (Reihenfolge einhalten)

1. `portal/supabase/schema.sql` im Supabase-Projekt einspielen (SQL Editor). Neu sind nur die Tabelle `pvgis_erwartung` mit ihrer Leseregel und vier Funktionen; Bestand, bisherige Seite und Pis laufen unverändert weiter (geprüft mit `tests/portal/run.sh`, Abschnitt «Eingespielte Datenbank (Stufe 4, Teil 1) hochziehen», auf dem seit 08.12.2026 eingespielten Stand fd5bc5c).
2. Kontrolle: Bei einer Anlage, die sich meldet, steigt `letzter_kontakt` weiter (Table Editor → `anlagen`). Bleibt er stehen, Seite nicht veröffentlichen und melden.
3. Portal-Seite von `stabil` veröffentlichen. In umgekehrter Reihenfolge fehlt nur die Karte (Rückfall, siehe oben).
4. Pro Anlage die 12 Monatswerte aus der PVGIS-Planung eintragen (Solarmaa-Konto mit Zwei-Faktor).

### Geprüft und nicht geprüft (PVGIS)

- Geprüft, nur lokal: Rechte, Prüfung der Werte (11/13 Werte, negativ, über 10 GWh, null, NaN, Text, zweidimensional) und Rechnung (Jahreswechsel, Februar im Schaltjahr, Monat mit Lücken, Jahr vor der Anbindung, laufender Monat, Tag in der Zukunft) in `tests/portal/test_pvgis.sql` auf neuer und allen hochgezogenen Datenbanken; Seite im Handy-Format (auch 320 px) mit Eingabe, Ablehnungen, Rückfrage bei ungewöhnlichen Werten, Anzeige, Rechnung mit nachgebildeten Antworten und festem «heute» (Grenze −15/−16 %, Lücken, anteilige Erwartung, laufender Monat am 5. und am 10., Anbindungsmonat mit 1, 4 und 9 Tagen, Testerbeispiel Juli ohne Daten), Jahreswechsel, Kunde ohne Formular, Rückfall, verspäteten Antworten und Abmelden während des Ladens (`browser.js`).
- Nicht geprüft: das Einspielen am echten Projekt; wie PostgREST eine JSON-Liste in `numeric[]` umwandelt (nach Doku angenommen: Liste von Zahlen geht, Text scheitert mit 400; die Attrappe bildet das nach); ob die Tagessummen der Pis über Monate vollständig genug für eine Bewertung sind (Messausfälle erscheinen als «Lücken»).

## Wartung (Stufe 4, Teil 3)

> **Stand (08.12.2026):** auf dem Entwicklungs-Branch, noch nicht ausgeliefert. Grundlage: Entscheid E10 in [`ENTSCHEIDE.md`](ENTSCHEIDE.md) und Tins Antworten vom 08.12.2026 (Kunde sieht Arbeiten ohne interne Bemerkung, pro Arbeit «nur Solarmaa» stellbar; 30 Tage Vorlauf; keine Standardintervalle; keine E-Mail). Kein Pi-Code. Nicht zu verwechseln mit der Seite «Wartung» auf dem Pi (Updates, Konfiguration).

Pro Anlage erfasst Solarmaa Wartungsarbeiten mit Name, Intervall in Monaten und dem Datum, an dem sie zuletzt erledigt wurden. Das Portal zeigt, wann sie wieder fällig sind.

- **Fällig am** = letzte Ausführung plus Intervall, gerechnet in der Datenbank (nie in der Seite). Gibt es den Tag im Zielmonat nicht, gilt der letzte Tag des Monats: 31.01. + 1 Monat = 28.02. (im Schaltjahr 29.02.), 29.02. + 12 Monate = 28.02.
- **Status** (Pille in der Liste), «heute» in Europe/Zurich:
  - «überfällig» (rot): fällig am liegt vor heute;
  - «bald fällig» (orange): fällig heute oder in den nächsten 30 Tagen;
  - «ok»: später;
  - «ohne Datum» (grau): noch nie erledigt oder Datum unbekannt.
- **Karte «Wartung»** in der Anlage: pro Arbeit Name, Pille, «zuletzt …», Intervall («jeden Monat», «alle 12 Monate») und «fällig am …». Reihenfolge: ohne Datum zuerst, dann nach Fälligkeit. Darunter: «Fällig am: letzte Ausführung plus Intervall. ‹Bald fällig›: in den nächsten 30 Tagen.» Erfolgsmeldungen («… erfasst.», «… als erledigt eingetragen …», «… gelöscht.») stehen oben in der Karte und werden nach dem Speichern in den Sichtbereich geholt (ohne Animation bei «Bewegung reduzieren»).
- **Solarmaa mit Zwei-Faktor:** «Neue Arbeit» (Vorschläge «Anlagecheck» und «Reinigung» füllen nur den Namen; Intervall bewusst ohne Vorgabe), pro Arbeit «Erledigt», «Bearbeiten», «Verlauf».
  - «Erledigt»: Datum vorbelegt mit heute, änderbar, nicht in der Zukunft; optionale Bemerkung (höchstens 500 Zeichen, nur für Solarmaa). Erst ein zweites Tippen auf «Wirklich eintragen: erledigt am …?» trägt ein; jede Änderung im Formular nimmt die Rückfrage zurück. Ein nachgetragenes älteres Datum steht im Verlauf, verschiebt «zuletzt» aber nicht nach hinten (es gilt das spätere Datum).
  - «Bearbeiten»: Name, Intervall, «zuletzt erledigt am» (frei korrigierbar oder leer, nie in der Zukunft) und «Sichtbar für» («auch für Kunde» ist Standard, «nur Solarmaa»). «Löschen» (zweistufig) entfernt die Arbeit samt Verlauf.
  - «Verlauf»: alle Einträge «erledigt» mit Datum und Bemerkung, neueste zuerst (höchstens 100); zweites Tippen klappt ihn zu.
- **Solarmaa ohne Zwei-Faktor:** sieht nur die Arbeiten, die auch der Kunde sieht; interne Arbeiten («nur Solarmaa») erst mit Zwei-Faktor, wie interne Dokumente (E8). Keine Knöpfe, kein Verlauf. Hinweis: «Erfassen, «Erledigt», Bearbeiten und Verlauf erst nach der Zwei-Faktor-Bestätigung (unten bei «Fernwartung»).», bei vorhandenen internen Arbeiten ergänzt um «Weitere interne Arbeiten nach der Zwei-Faktor-Bestätigung sichtbar.». Ob es interne Arbeiten gibt, verrät die Datenbank nur als Ja/Nein (keine Zahl, keine Namen): Das genügt für den Hinweis.
- **Kunde:** sieht nur die Arbeiten seiner Anlage, die nicht auf «nur Solarmaa» stehen, mit Name, Status, zuletzt und fällig am; nur lesen. Bemerkungen und wer erledigt hat, sieht er nie, auch nicht, ob es interne Arbeiten gibt. Ist eine Arbeit überfällig oder bald fällig, steht darüber «Solarmaa plant diese Arbeiten und meldet sich für einen Termin.». Ohne sichtbare Arbeit keine Karte.
- **Anlagenliste (nur Solarmaa):** pro Anlage eine Pille «n Wartungen fällig» (orange) bzw. «…, davon m überfällig» oder «n Wartungen überfällig» (rot) für überfällige und bald fällige Arbeiten, daneben eine eigene graue Pille «n ohne Datum» (eine Arbeit ohne Datum soll auffallen, bis ihr Datum erfasst ist, ist aber nicht «fällig»). Oben dasselbe zusammengezählt. Aufgefrischt im Takt der Liste (30 s). Zwei-Faktor ist dafür nicht nötig: Es kommen nur Zahlen pro Anlage heraus (interne Arbeiten mitgezählt). Scheitert die Abfrage (ausser 404), steht oben «Wartungsstand konnte nicht geladen werden», damit es nicht nach «nichts fällig» aussieht.
- **Keine E-Mail** (Entscheid vom 08.12.2026): Hinweise vorerst nur im Portal. Später, wenn ein SMTP-Konto festgelegt ist.
- **Datenbank:** Tabellen `wartung_arbeiten` (Name 1–80 Zeichen ohne Steuer- und Richtungszeichen, Intervall 1–120 Monate, letztes Datum oder leer, `sichtbar_kunde`) und `wartung_verlauf` (Datum, Bemerkung, `erledigt_von` = E-Mail des Kontos). Beide werden mit der Anlage gelöscht; RLS an, keine Regel, keine Rechte: für niemanden per REST lesbar. Alles läuft über Funktionen, die die Rechte selbst prüfen:
  - `wartung_liste(anlage)`: Kunde nur eigene Anlage und nur sichtbare Arbeiten, Solarmaa jede Anlage, interne Arbeiten nur mit Zwei-Faktor (sonst nur `intern_verborgen` = wahr/falsch); liefert `heute`, Fälligkeit und Status, nie Bemerkung oder Person;
  - `wartung_setzen(id oder null, anlage, name, intervall, letztes, sichtbar)`, `wartung_loeschen(id)`, `wartung_erledigt(id, datum, bemerkung)`, `wartung_verlauf(arbeit)`: nur Solarmaa mit Zwei-Faktor; der Verlauf ohne `erledigt_von` (steht nur in der Datenbank);
  - `wartung_faellig(tage_voraus = 30)`: nur Solarmaa; Anzahl überfällig, bald, ohne Datum pro Anlage.
- **Rückfall:** Kennt die Datenbank `wartung_liste()` noch nicht (404), fehlt die Karte; fehlt `wartung_faellig()` (404), fehlen nur die Pillen in der Liste, ohne Hinweis. Alles andere läuft.

### Auslieferung (Reihenfolge einhalten)

1. `portal/supabase/schema.sql` im Supabase-Projekt einspielen (SQL Editor). Neu sind nur die zwei Tabellen und zehn Funktionen; Bestand, bisherige Seite und Pis laufen unverändert weiter (geprüft mit `tests/portal/run.sh`, Abschnitt «Eingespielte Datenbank (Stufe 4, Teil 2) hochziehen», auf dem seit 08.12.2026 eingespielten Stand a8254c0).
2. Kontrolle: Bei einer Anlage, die sich meldet, steigt `letzter_kontakt` weiter (Table Editor → `anlagen`). Bleibt er stehen, Seite nicht veröffentlichen und melden.
3. Portal-Seite von `stabil` veröffentlichen. In umgekehrter Reihenfolge fehlen nur Karte und Pillen (Rückfall, siehe oben).
4. Pro Anlage die Arbeiten erfassen (Solarmaa-Konto mit Zwei-Faktor).

### Geprüft und nicht geprüft (Wartung)

- Geprüft, nur lokal: Rechte (Kunde, fremdes Konto, nicht angemeldet, Solarmaa ohne und mit Zwei-Faktor, interne Arbeiten erst mit Zwei-Faktor), Prüfung der Eingaben (Name, Intervall, Datum in der Zukunft und vor 2000, Bemerkung), Fälligkeit (31.01. + 1 Monat, 29.02. + 12 Monate, ohne Datum, Grenzen heute / 30 / 31 Tage), «erledigt» mit älterem Datum, Kunde mit zwei Anlagen, Löschen mit der Anlage in `tests/portal/test_wartung.sql` auf neuer und allen hochgezogenen Datenbanken; Seite im Handy-Format (auch 320 px) mit Anlegen, Eingabeprüfung, Erledigt (zweistufig), Pille wechselt, Verlauf mit HTML in der Bemerkung, Bearbeiten, Löschen, Meldung im Sichtbereich, Zählung in der Liste (fällig und ohne Datum getrennt, Hinweis bei Fehler 500), interne Arbeiten ohne Zwei-Faktor verborgen, Kunde nur lesen mit Termin-Hinweis, Rückfall, verspäteter Antwort beim Anlagenwechsel und Abmelden während des Ladens (`browser.js`).
- Nicht geprüft: das Einspielen am echten Projekt; wie PostgREST `null` für `p_id` und ein Datum als Text (`"2026-12-08"`) an die Funktion übergibt (nach Doku angenommen: `null` wird SQL-null, Datum als ISO-Text; die Attrappe bildet das nach); die Datumsauswahl (`<input type="date">`) auf echten iPhones und Android-Geräten (nur Chromium im Handy-Format).

## Nachrichten (Stufe 4, Teil 4)

> **Stand (08.12.2026):** auf dem Entwicklungs-Branch, noch nicht ausgeliefert. Grundlage: Entscheid E10 in [`ENTSCHEIDE.md`](ENTSCHEIDE.md) und Tins Antworten vom 08.12.2026 (F12: Solarmaa liest und antwortet nur mit Zwei-Faktor, Kunden ohne; F13: höchstens 4000 Zeichen, 10 pro Stunde und 30 pro Tag pro Konto und Anlage, keine Anhänge; F14: alle Kundenkonten einer Anlage sehen alle Nachrichten, Absender Solarmaa nur «Solarmaa»; F15: unbegrenzt aufbewahrt, kein Löschen im Portal; F17: zuerst ohne E-Mail). Kein Pi-Code.

Pro Anlage ein Verlauf zwischen den Kundenkonten der Anlage und Solarmaa.

- **Karte «Nachrichten»** in der Anlage (unter «Letzte 30 Tage»): oben «n neue Nachrichten» bzw. «Keine neuen Nachrichten» und der Knopf «Nachrichten öffnen». Erst das Öffnen lädt den Verlauf (die neuesten 50, ältere über «Ältere Nachrichten laden») und markiert die gezeigten Nachrichten der Gegenseite als gelesen; neue sind im Verlauf mit «neu» markiert, solange die Karte offen ist. Bei offener Karte lädt der Verlauf im 30-s-Takt der Anlage neu.
- **Anzeige:** pro Nachricht Absender, Datum und Zeit, Text. Der Text kommt nur als reiner Text ins Dokument (Zeilenumbrüche bleiben, kein HTML, keine automatischen Links). Absender für Kunden: «Solarmaa» (nie die E-Mail des Solarmaa-Kontos), «Sie» für eigene Nachrichten, die E-Mail eines anderen Kundenkontos derselben Anlage. Für Solarmaa: «Sie», sonst die E-Mail (bei Solarmaa-Konten mit «Solarmaa» davor). Ist keine E-Mail gespeichert, steht «Kunde» (bzw. «Solarmaa»).
- **Schreiben:** Eingabefeld mit Zähler («0 / 4’000 Zeichen», ab 3’800 orange). Gezählt wird wie in der Datenbank (`char_length`, also Zeichen: ein Emoji zählt eins, nicht zwei wie bei `maxlength`). Was über 4’000 Zeichen hinausgeht (z. B. ein eingefügter langer Text), schneidet die Seite ab, und zwar vom eben eingefügten Text an der Cursorposition (was schon im Feld stand, bleibt), und zeigt «Höchstens 4’000 Zeichen – der Rest des eingefügten Textes wurde nicht übernommen.». «Senden» ist gesperrt, solange eine Nachricht unterwegs ist (kein Doppelversand). Leere Nachrichten sendet die Seite gar nicht. Unter dem Feld steht für Kunden «Ihre Nachricht geht an Solarmaa. Die Antwort erscheint hier; Sie erhalten keine E-Mail.» (bewusst ohne Reaktionszeit), für Solarmaa «Der Kunde erhält keine E-Mail; er sieht die Antwort hier im Portal.». Ein Entwurf gehört zur Anlage, in der er geschrieben wurde: Beim Wechsel der Anlage, beim Zurück zur Liste und beim Abmelden wird er verworfen; eine laufende Nachricht geht immer an diese Anlage, nie an die danach geöffnete.
- **Text in der Datenbank:** Zeilenende `\r\n` und `\r` werden `\n`, ein Tabulator wird ein Leerzeichen; die übrigen Steuerzeichen und die Richtungszeichen (U+200E/F, U+202A–202E, U+2066–2069) werden **entfernt**, nicht abgelehnt: Sie sind unsichtbar und kommen beim Einfügen aus anderen Programmen mit, eine Ablehnung verstünde ein Kunde nicht. Danach Leerzeichen und Zeilenumbrüche am Anfang und Ende weg. Erlaubt sind dann 1 bis 4000 Zeichen. Ein Text über 20’000 Zeichen wird schon vor dem Bereinigen mit derselben Meldung «zu lang» abgelehnt.
- **Grenzen:** höchstens 10 Nachrichten pro Stunde und 30 in 24 Stunden pro Konto und Anlage (gleitend gezählt, gilt auch für Solarmaa). Darüber: «Sie haben in der letzten Stunde schon 10 Nachrichten gesendet. Bitte später erneut senden; Ihr Text bleibt stehen.» bzw. «Sie haben in den letzten 24 Stunden schon 30 Nachrichten gesendet. …»; der Entwurf bleibt stehen.
- **Gelesen** gilt pro Seite, nicht pro Konto: Liest ein Kundenkonto die Antwort, ist sie für alle Kundenkonten der Anlage gelesen; liest ein Solarmaa-Konto, für ganz Solarmaa.
- **Anlagenliste:** pro Anlage die Pille «n neue Nachrichten», oben zusammengezählt (bei mehr als einer Anlage). Für Kunden: Nachrichten von Solarmaa; für Solarmaa mit Zwei-Faktor: Nachrichten von Kunden. Solarmaa ohne Zwei-Faktor sieht keine Pille (Lesen nur mit Zwei-Faktor, F12); nach der Bestätigung in der Liste erscheinen sie sofort. Scheitert die Abfrage (ausser 404), steht oben «Neue Nachrichten konnten nicht geprüft werden».
- **Solarmaa ohne Zwei-Faktor:** statt Verlauf der Hinweis «Nachrichten lesen und beantworten erst nach der Zwei-Faktor-Bestätigung (unten bei «Fernwartung»).».
- **Keine E-Mail** (Entscheid vom 08.12.2026): Wer eine Nachricht erhält, sieht sie erst beim nächsten Besuch im Portal. Ein E-Mail-Hinweis folgt, wenn ein SMTP-Konto festgelegt ist.
- **Kein Löschen** im Portal. Nachrichten werden mit der Anlage gelöscht. Wird ein Kundenkonto aus der Anlage entfernt, sieht es die Nachrichten nicht mehr; seine Nachrichten bleiben mit seiner E-Mail im Verlauf. Wird ein Konto in Supabase gelöscht, bleiben seine Nachrichten ohne Verweis auf das Konto, mit der damals gespeicherten E-Mail.
- **Datenbank:** Tabelle `nachrichten` (Anlage, `von_solarmaa`, Autor und dessen E-Mail, Text, erstellt, `gelesen_solarmaa_am`, `gelesen_kunde_am`); RLS an, keine Regel, keine Rechte: für niemanden per REST lesbar. Alles läuft über Funktionen, die die Rechte selbst prüfen (Kunde: Mitglied der Anlage; Solarmaa: mit Zwei-Faktor; nicht angemeldet: nichts):
  - `nachricht_senden(anlage, text)`: prüft und bereinigt den Text, zählt die Grenzen unter einer Sperre pro Konto und Anlage (gleichzeitige Aufrufe überspringen sie nicht); gibt `id` und `erstellt` zurück;
  - `nachrichten_liste(anlage, vor = null, anzahl = 50, vor_id = null)`: neueste zuerst (sortiert nach Zeit und id), höchstens 50, mit `absender`, `eigene`, `neu` und `mehr` (es gibt ältere); nie die E-Mail eines Solarmaa-Kontos für Kunden. «Ältere Nachrichten laden» gibt Zeit **und** id der ältesten gezeigten Nachricht mit; geschnitten wird nach diesem Paar, damit bei gleicher Zeit an der Seitengrenze keine Nachricht fehlt. Ohne `vor_id` nur nach der Zeit. Es gibt nur diese eine Funktion (keine Überladung); die Fassung mit drei Parametern entfernt `schema.sql` beim Einspielen;
  - `nachrichten_gelesen(anlage, bis = null)`: markiert die Nachrichten der Gegenseite für die eigene Seite als gelesen, nur bis `bis` (die neueste angezeigte), damit eine eben eingetroffene, noch nicht gezeigte Nachricht neu bleibt. (Der Plan sah nur `anlage` vor; `bis` ist zusätzlich und darf fehlen.)
  - `nachrichten_ungelesen()`: Zahl pro Anlage für die Liste.
- **Rückfall:** Kennt die Datenbank die Funktionen noch nicht (404), fehlen Karte und Pillen, ohne Hinweis. Alles andere läuft.

### Datenschutz (Nachrichten)

Nachrichten sind Personendaten (Inhalt, E-Mail der Absender, Zeitpunkte) und können weitere enthalten, die Kunden hineinschreiben. Sie liegen in der Supabase-Datenbank, unbegrenzt bis zum Löschen der Anlage. Voraussetzung vor dem Einsatz mit echten Kunden: Auftragsverarbeitungsvertrag mit Supabase (siehe «Vor dem Start mit echten Kunden») und ein Satz in der Datenschutzerklärung (Zweck, Aufbewahrung bis zum Ende der Betreuung der Anlage, Löschen auf Anfrage durch Solarmaa direkt in der Datenbank). Keine Daten an Dritte, kein KI-Assistent (E10). Kunden sollten keine Passwörter oder Zugangsdaten in Nachrichten schreiben.

### Auslieferung (Reihenfolge einhalten)

1. `portal/supabase/schema.sql` im Supabase-Projekt einspielen (SQL Editor). Neu sind nur die Tabelle `nachrichten` und sechs Funktionen (zwei davon für niemanden freigegeben); Bestand, bisherige Seite und Pis laufen unverändert weiter (geprüft mit `tests/portal/run.sh` auf allen eingespielten Ständen, auch a8254c0).
2. Kontrolle: Bei einer Anlage, die sich meldet, steigt `letzter_kontakt` weiter. Bleibt er stehen, Seite nicht veröffentlichen und melden.
3. Portal-Seite von `stabil` veröffentlichen. In umgekehrter Reihenfolge fehlen nur Karte und Pillen (Rückfall).
4. Kunden informieren, dass sie Solarmaa im Portal schreiben können und es (noch) keine E-Mail-Benachrichtigung gibt; Solarmaa schaut regelmässig mit Zwei-Faktor in die Anlagenliste.

### Geprüft und nicht geprüft (Nachrichten)

- Geprüft, nur lokal: Rechte (Kunde eigene Anlage ja, fremde nein; Solarmaa ohne Zwei-Faktor weder lesen noch schreiben noch gelesen markieren; nicht angemeldet nichts; Tabelle für niemanden lesbar), Text (leer, nur Leerzeichen, nur Steuerzeichen, 4001 Zeichen, 4000 nach dem Bereinigen, über 20’000 vor dem Bereinigen, Steuer- und Richtungszeichen, Zeilenenden), Grenzen pro Stunde und 24 Stunden (pro Konto, pro Anlage, auch Solarmaa, Meldungstext), gelesen/ungelesen je Seite mit `bis`, Absender (Solarmaa-E-Mail nie für Kunden; ohne E-Mail «Kunde»), zwei Kundenkonten derselben Anlage, Blättern (auch gleiche Zeit an der Seitengrenze, alter Aufruf ohne `vor_id`, genau eine Funktion), entferntes Mitglied, gelöschtes Konto, Löschen mit der Anlage in `tests/portal/test_nachrichten.sql` auf neuer und allen hochgezogenen Datenbanken; Seite im Handy-Format (390 und 320 px, langes Wort) mit Schreiben, Zähler (ab 3’800 markiert, Emoji als ein Zeichen, Kürzen mit Hinweis über 4’000), HTML, `<img onerror>` und `javascript:` als Text, Doppelklick (eine Anfrage), Kunde schreibt → Solarmaa sieht «neu» nach der Zwei-Faktor-Bestätigung in der Liste → antwortet → Kunde sieht «neu» mit Absender «Solarmaa», Entwurf beim Wechsel verworfen, Senden während des Anlagenwechsels (landet in der richtigen Anlage), Abmelden während des Sendens, Grenze mit Meldung, «Ältere Nachrichten laden» mit 53 Nachrichten und gleicher Zeit an der Seitengrenze, fehlender Absender, Rückfall; PVGIS-Diagramm wird nach einer Grössenänderung neu gezeichnet (`browser.js`).
- Nicht geprüft: das Einspielen am echten Projekt; wie PostgREST `p_vor`/`p_bis` als Zeit-Text übergibt (nach Doku angenommen; die Attrappe wandelt den Text in `timestamptz`); ob die eingeblendete Tastatur auf echten iPhones und Android-Geräten den Senden-Knopf verdeckt (nur Chromium im Handy-Format, ohne Bildschirmtastatur); die gleichzeitige Grenze unter Last (Sperre nur mit einzelnen Aufrufen geprüft).

## Vor dem Start mit echten Kunden

- Supabase: bezahlten Plan prüfen (Sicherungen, kein Stilllegen bei Inaktivität), Region bestätigen.
- Auftragsverarbeitungsverträge mit Supabase und Vercel abschliessen, Datenschutzerklärung ergänzen.
- Eigenen E-Mail-Versand (SMTP) in Supabase hinterlegen: Der eingebaute Versand ist stark begrenzt und nur zum Testen gedacht.
- Zwei-Faktor-Anmeldung für **alle** Solarmaa-Konten einrichten, bevor Stufe 3 eingespielt wird (siehe «Auslieferung der Stufe 3»).
- Auftragsverarbeitung: Bei eingeschalteter Fernwartung liegt die maskierte Konfiguration der Anlage in Supabase (IP-Adressen im Hausnetz, Benutzernamen, E-Mail-Adressen, Namen der Einheiten; keine Passwörter).
- Anlagedoku: Dokumente und Fotos liegen in Supabase Storage (siehe «Anlagedoku → Datenschutz»).
- Nachrichten: Inhalte und E-Mail-Adressen liegen in der Supabase-Datenbank (siehe «Nachrichten → Datenschutz»).

## Geprüft und nicht geprüft

Geprüft (alles lokal, siehe [`tests/portal/README.md`](../tests/portal/README.md)):

- Datenbankstruktur und Zugriffsregeln der Stufen 1 und 3 in einer lokalen Postgres-Datenbank, als neue Datenbank, wiederholt eingespielt und als Upgrade vom Stand der Stufe 1 (`tests/portal/run.sh`).
- Ablauf Pi ↔ Portal mit dem echten Pi-Code gegen eine Supabase-Attrappe: abholen, ausführen, quittieren, Konfiguration hochladen; neuer Pi an alter Datenbank.
- Portal-Seite im Handy-Format gegen die Attrappe: Zwei-Faktor einrichten und bestätigen, Konfiguration laden und senden, Update, Ablehnungen, Rollen, Abmelden (`tests/portal/run.sh --browser`).
- Regeln des Pi für Fernbefehle als Unittests (`tests/test_fernwartung.py`), Geräte und Update-Lauf simuliert.

Nicht geprüft (nur an der echten Umgebung möglich):

- Das echte Supabase-Projekt: Login, Einladungs- und Passwort-Links. Geprüft am 14.11.2026 nur: Struktur fehlerfrei eingespielt, RLS auf allen Tabellen, Ausführrechte wie vorgesehen, Anlagenabfrage des Portals als Solarmaa-Konto liefert die Anlage samt Spalte `fernwartung`, `hat_2fa()` ohne zweiten Faktor falsch.
- Die **Zwei-Faktor-Schnittstelle von Supabase** (`/auth/v1/factors`, `…/challenge`, `…/verify`, Faktorenliste in `/auth/v1/user`, Feldnamen `totp.qr_code`, `totp.secret`, `challenge_id`): nach der Dokumentation der Auth-API gebaut, gegen eine Attrappe geprüft. Ebenso, ob TOTP im Projekt eingeschaltet ist und ob die Stufe `aal2` eine Token-Erneuerung übersteht.
- PostgREST im Detail (Antwort auf Funktionen ohne Rückgabewert, HTTP-Status bei abgelehnten Aufrufen) und die Inhalts-Sicherheitsrichtlinie auf Vercel mit dem QR-Bild.
- Fernwartung an einem echten Pi: Update über die systemd-Path-Unit, Dauer, Lesbarkeit des Update-Protokolls, Neustart und Rückfall unter systemd, Übergang 1.5.0 → 1.6.0, Zusammenspiel mit einer echten Abregelung.
