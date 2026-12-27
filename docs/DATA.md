# Datenaufbau

Die App arbeitet immer mit den Dateien auf dem Gerät. Der Abgleich über Supabase läuft daneben im Hintergrund. Ohne Netz oder Anmeldung funktioniert alles weiter.

## Drei getrennte Bereiche

| Bereich | Schnittstelle | Auf dem Gerät | Schreibt | Tabelle |
| --- | --- | --- | --- | --- |
| Planung | `PlanStorage` | `Plans/2026-12-26.json` | iPad | `day_plans` |
| Ausführung | `RunStorage` | `Runs/2026-12-26.json` | iPhone | `day_runs` |
| Bibliothek | `LibraryStorage` | `Library/library.json` | iPad | `activities`, `workspaces`, `templates` |

Weil jede Zeile nur von einer Geräteart geschrieben wird, bleiben Konflikte die Ausnahme. Den Beispieltag `Runs/example.json` und unveränderte mitgelieferte Einträge der Bibliothek überträgt die App nie.

## IDs

- **Tage:** das Datum, `2026-12-26`. Auch nach Mitternacht das ursprüngliche Datum.
- **Blöcke, Anker, Ausführungen, Abschlüsse:** UUID.
- **Aktivitäten, Workspaces, Vorlagen:** Text-ID. Namen sind nie der Schlüssel.

## Abgleich (`PersonalOS/Sync`)

- `SyncBackend` ist die Schnittstelle zum Server, `SupabaseBackend` die echte, `MemoryBackend` die für Tests.
- `SyncLane` gleicht eine Tabelle ab. Sie merkt sich pro Zeile den Stand, auf den sich beide Seiten zuletzt geeinigt haben. Alles, was lokal davon abweicht, ist noch offen. Deshalb gibt es keine Warteschlange, die verloren gehen könnte.
- `SyncStore` entscheidet, wann abgeglichen wird: beim Start, bei der Rückkehr in die App, sobald das Netz wieder da ist, nach lokalen Änderungen und wenn Realtime eine Änderung meldet. Realtime ist nur der Anlass; gelesen wird immer neu.

Jeder Durchgang liest erst und schreibt dann. Geschrieben wird nur, wenn die Zeile noch die bekannte Revision hat. Geht die Antwort verloren, erkennt die App ihre eigene Änderung wieder. Hat jemand anderes geändert, bleiben beide Stände erhalten und die Einstellungen fragen nach.

Übertragen wird nur ein bestätigter Plan. Ein Entwurf bleibt auf dem iPad, die zuletzt bestätigte Fassung liegt daneben in `DayEntry.confirmed`.

## Umplanen während der Ausführung

`DayRun.adopt` übernimmt einen neuen Plan in einen begonnenen Tag:

- Erledigte Blöcke und der laufende Block bleiben mit Dauer und Messung, auch wenn der neue Plan sie nicht mehr enthält.
- Eine laufende Pause behält ihre Zeit. Danach ist der nächste Block nur bereit.
- Alles, was noch nicht begonnen hat, folgt dem neuen Plan.
- Haben beide Pläne nichts gemeinsam, bleibt der Tag, wie er ist, bis die Frage in den Einstellungen beantwortet ist.

## Zugang

Anmeldung mit einem Konto über Supabase Auth, die Sitzung liegt im Schlüsselbund. Im Code steht nur der öffentliche Publishable Key; ohne Anmeldung gibt er nichts frei.
