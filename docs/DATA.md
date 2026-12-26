# Datenaufbau

Alles liegt heute nur auf dem Gerät. Der Aufbau ist so gewählt, dass später ein Abgleich, etwa über Supabase, dazukommen kann, ohne die Oberfläche zu ändern. In der App gibt es noch kein Backend, keine Anmeldung und keine Netzwerkzugriffe.

## Drei getrennte Bereiche

| Bereich | Schnittstelle | Heute auf dem Gerät |
| --- | --- | --- |
| Planung | `PlanStorage` | `Plans/2026-12-26.json` |
| Ausführung | `RunStorage` | `Runs/2026-12-26.json`, Beispieltag `Runs/example.json` |
| Bibliothek | `LibraryStorage` | `Library/library.json` |

`AppStorages` in `Models/Storage.swift` ist die einzige Stelle, die festlegt, woher die Daten kommen. Views kennen nur `PlannerStore`, `RunStore` und `LibraryStore`, die Stores nur die Schnittstellen.

## IDs

- **Tage:** das Datum, `2026-12-26`. Auf jedem Gerät gleich, unabhängig von der Zeitzone.
- **Blöcke, Anker, Ausführungen, Abschlüsse:** UUID, auf dem Gerät erzeugt.
- **Aktivitäten, Workspaces, Vorlagen:** Text-ID. Die mitgelieferten haben feste IDs, eigene eine UUID. Namen sind nie der Schlüssel.

Ein Abschluss nennt die ID seines Blocks. Zusätzlich speichert die Ausführung den Plan, wie er beim ersten Start war.

## Für den Abgleich noch offen

- Die lokalen Dateien bleiben sinnvollerweise die Quelle der Oberfläche; der Abgleich gleicht sie im Hintergrund ab. So funktioniert die App auch ohne Netz.
- Die Stores lesen beim Start. Für Änderungen von anderen Geräten brauchen sie einen Weg, neu zu laden.
- Zu entscheiden: was gilt, wenn zwei Geräte denselben Tag ändern, und wie Löschungen übertragen werden. Pläne tragen noch keinen Änderungszeitpunkt, Ausführungen schon (`changedAt`).
- Der Beispieltag wird nie abgeglichen.
