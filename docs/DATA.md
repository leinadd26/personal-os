# Datenaufbau

Die App arbeitet immer mit den Dateien auf dem Gerät. Der Abgleich über Supabase läuft daneben im Hintergrund. Ohne Netz oder Anmeldung funktioniert alles weiter.

## Vier getrennte Bereiche

| Bereich | Schnittstelle | Auf dem Gerät | Schreibt | Tabelle |
| --- | --- | --- | --- | --- |
| Planung | `PlanStorage` | `Plans/2026-12-26.json` | iPad | `day_plans` |
| Ausführung | `RunStorage` | `Runs/2026-12-26.json` | iPhone | `day_runs` |
| Bibliothek | `LibraryStorage` | `Library/library.json` | iPad | `activities`, `workspaces`, `templates` |
| To-dos und Routinen | `TodoStorage` | `Todos/todos.json` | beide | `todos`, `routines`, `routine_completions` |

Weil jede Zeile der ersten drei Bereiche nur von einer Geräteart geschrieben wird, bleiben Konflikte dort die Ausnahme. To-dos und Routinen dürfen beide Geräte ändern, siehe unten. Den Beispieltag `Runs/example.json` und unveränderte mitgelieferte Einträge der Bibliothek überträgt die App nie.

## IDs

- **To-dos, Routinen:** UUID.
- **Erledigte Termine einer Routine:** `<Routine>_<Datum>`. Beide Geräte bilden denselben Schlüssel, deshalb gibt es jeden Termin nur einmal.
- **Tage:** das Datum, `2026-12-26`. Auch nach Mitternacht das ursprüngliche Datum.
- **Blöcke, Anker, Ausführungen, Abschlüsse:** UUID.
- **Aktivitäten, Workspaces, Vorlagen:** Text-ID. Namen sind nie der Schlüssel.

## Abgleich (`PersonalOS/Sync`)

- `SyncBackend` ist die Schnittstelle zum Server, `SupabaseBackend` die echte, `MemoryBackend` die für Tests.
- `SyncLane` gleicht eine Tabelle ab. Sie merkt sich pro Zeile den Stand, auf den sich beide Seiten zuletzt geeinigt haben. Alles, was lokal davon abweicht, ist noch offen. Deshalb gibt es keine Warteschlange, die verloren gehen könnte.
- `SyncStore` entscheidet, wann abgeglichen wird: beim Start, bei der Rückkehr in die App, sobald das Netz wieder da ist, nach lokalen Änderungen und wenn Realtime eine Änderung meldet. Realtime ist nur der Anlass; gelesen wird immer neu.

Jeder Durchgang liest erst und schreibt dann. Geschrieben wird nur, wenn die Zeile noch die bekannte Revision hat. Geht die Antwort verloren, erkennt die App ihre eigene Änderung wieder. Hat jemand anderes geändert, bleiben beide Stände erhalten und die Einstellungen fragen nach.

Übertragen wird nur ein bestätigter Plan. Ein Entwurf bleibt auf dem iPad, die zuletzt bestätigte Fassung liegt daneben in `DayEntry.confirmed`.

## To-dos und Routinen

Sie kennen weder Pläne noch Ausführungen. Deshalb kann keine Planung, keine Vorlage und kein Beispieltag sie verändern, und sie werden auch ohne bestätigten Plan sofort übertragen.

- **Offener Termin:** Gespeichert sind nur die Regel und was abgehakt wurde. Der offene Termin wird daraus berechnet, also gibt es höchstens einen pro Routine. Spätere Termine sind nur eine Vorschau.
- **Fester Zeitplan:** Alle Termine zählen ab dem Start. Nach verspäteter Erledigung folgt der erste reguläre Termin nach dem Erledigungstag. Ein Monatstermin am 31. fällt in kurzen Monaten auf den letzten Tag und danach wieder auf den 31.
- **Nach Erledigung:** Der nächste Termin zählt ab dem Tag, an dem wirklich abgehakt wurde.
- **Änderung des Rhythmus:** zählt vom gerade offenen Termin weiter (`Schedule.series`).
- **Gleichzeitige Änderungen:** werden Feld für Feld zusammengeführt (`SyncValue.merged`), beim selben Feld gilt die spätere. Haben beide abgehakt, gilt der frühere Zeitpunkt. Es gibt deshalb keine Rückfrage.
- **Löschen:** Die Zeile bleibt mit einer Markierung, damit auch das andere Gerät davon erfährt.
- **Kontowechsel:** Jedes Konto hat ein eigenes Buch auf dem Gerät.

Die Tabellen kommen mit `supabase/migrations/20261229_personal_os_todos_v1.sql` dazu. Fehlen sie, bleiben To-dos und Routinen auf dem Gerät, die Einstellungen weisen darauf hin, und alles andere gleicht sich weiter ab.

**Erinnerungen** (`Reminders`) plant nur das iPhone, lokal. Nach jeder Änderung vergleicht es, was beim System wartet, mit dem, was offen ist. Eine am iPad gesetzte Uhrzeit gilt erst, wenn das iPhone sie empfangen hat; solange die App dort ruht oder beendet ist, passiert das erst beim nächsten Öffnen.

## Zeiten eines Plans

Gespeichert sind nur die Eingaben, beide freiwillig:

| Feld | Bedeutung |
| --- | --- |
| `Anchor.start` | Wunschbeginn der folgenden Phase als Uhrzeit, `"13:00"`. Nach Mitternacht mit dem Folgetag, `"00:30+1"`. |
| `ActivityBlock.bufferMinutes` | Planungspuffer eines Sportblocks. Fehlt er, gelten 2 Stunden. |

Ältere Pläne und Vorlagen haben beide Felder nicht und werden unverändert gelesen und geschrieben. Die Tabellen brauchen keine Änderung. In einer Vorlage stehen dieselben Uhrzeiten, beim Anwenden entsteht eine unabhängige Kopie.

Alles andere rechnet `DayForecast` auf dem Gerät aus Plan, Ausführung und Uhrzeit aus: die Zeiten unter den Blöcken, den frühesten und den tatsächlichen Beginn an den Ankern. Nichts davon wird gespeichert oder übertragen. Beide Geräte kommen zum selben Ergebnis, weil sie dieselben Eingaben haben.

- Eine Phase beginnt zum späteren Zeitpunkt aus Wunsch und Ende der vorigen Phase. Der Wunsch selbst ändert sich dabei nie.
- Jede Pause zählt einmal, über einen Anker hinweg keine.
- Solange der Tag läuft, gelten wirklicher Beginn und Abschluss. Offenes liegt nie in der Vergangenheit.
- Ohne Wunschzeit und ohne begonnene Ausführung gibt es keine Zeiten.

## Umplanen während der Ausführung

`DayRun.adopt` übernimmt einen neuen Plan in einen begonnenen Tag:

- Erledigte Blöcke und der laufende Block bleiben mit Dauer und Messung, auch wenn der neue Plan sie nicht mehr enthält.
- Eine laufende Pause behält ihre Zeit. Danach ist der nächste Block nur bereit.
- Alles, was noch nicht begonnen hat, folgt dem neuen Plan, ebenso die Wunschzeiten und der Sportpuffer.
- Haben beide Pläne nichts gemeinsam, bleibt der Tag, wie er ist, bis die Frage in den Einstellungen beantwortet ist.

## PC und Fernsteuerung (`PCStore`, `supabase/migrations/20261230_personal_os_pc_v1.sql`)

Drei eigene Tabellen neben den vorhandenen: `pc_devices` (verbundene PCs und ihr Zustand), `pc_previews` (freigegebene Anordnungen) und `pc_commands` (Anfragen). Lesen darf nur das eigene Konto, geschrieben wird nur über Funktionen.

- **Eigener Weg.** Der PC läuft nicht durch den Abgleich oben, und sein Kanal ist getrennt. Fehlt die Erweiterung in der Datenbank, sagen Karte und Bibliothek das, alles andere arbeitet weiter. Ältere Apps merken von den Tabellen nichts.
- **Frische.** Der PC meldet sich regelmäßig, das Alter rechnet der Server. Nach 40 Sekunden Stille gilt er als offline. Kann das iPhone selbst 30 Sekunden nicht lesen, ist der Status unbekannt. Gesteuert wird nur bei frischem „Bereit“.
- **Eine Anfrage** nennt PC, Aktion, Workspace, Revision und die Sitzung, die beim Tippen galt. Sie gilt 10 Sekunden ab dem Tippen und hat eine ID, die der Server nur einmal annimmt. Geht die Antwort verloren, fragt das iPhone nach dieser ID und sendet nie ein zweites Mal. Danach zählt nur, was der PC wirklich meldet.
- **Auf dem Gerät** liegt je Konto nur die letzte Übersicht (`Sync/<Konto>/pcs.json`), damit Anordnungen auch ohne Verbindung sichtbar sind.
- **IDs.** Die Anordnung hängt an der ID des Workspace in der Bibliothek. Umbenennen ändert daran nichts, auch am PC: Er ändert dann nur den Namen im Eintrag, mit derselben Revisionsprüfung wie die Geräte. `WorkspaceSetup` mit den Beispielfenstern bleibt in gespeicherten Bibliotheken lesbar, wird aber nicht mehr gezeigt.

## Zugang

Anmeldung mit einem Konto über Supabase Auth, die Sitzung liegt im Schlüsselbund. Im Code steht nur der öffentliche Publishable Key; ohne Anmeldung gibt er nichts frei.
