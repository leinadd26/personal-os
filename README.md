# Personal OS

Native SwiftUI-App für iPad und iPhone. Aktueller Stand: der iPad-Planer mit Heute, Morgen und Monatskalender sowie die Bibliothek mit Aktivitäten, Workspaces und Tagesvorlagen. Alles wird auf dem Gerät gespeichert.

- Mindestversion: iPadOS / iOS 26.0
- Build: Xcode 27.2 auf dem GitHub-Runner `xcode-27` (ARM64)
- Bundle-ID: `com.leinadd26.personalos` (nicht ändern, sonst wird aus dem Update eine zweite App)

## Auf dem iPad installieren

1. Auf GitHub: **Actions → Build unsigned IPA → Run workflow**.
2. Nach dem Lauf das Artifact `PersonalOS-unsigned-ipa-…` laden und entpacken.
3. `PersonalOS-unsigned.ipa` in Sideloadly öffnen, iPad auswählen, starten.
4. Auf dem iPad, falls nötig: Entwicklermodus aktivieren und dem Entwicklerprofil vertrauen.

Für Updates in Sideloadly immer dieselbe Apple-ID und dieselbe Bundle-ID-Einstellung verwenden. Mit kostenloser Apple-ID läuft die Signatur nach 7 Tagen ab und muss erneuert werden.

## Screenshots

**Actions → iPad screenshots and tests → Run workflow**. Der Lauf testet die App im iPad-Simulator und liefert Screenshots für leer, gefüllt, Overview und Kalender, jeweils hell und dunkel, quer und hoch, dazu die Bibliothek sowie Swipe-, Drop-, Vorlagen- und Symbolzustände.

## Struktur

| Ordner | Inhalt |
| --- | --- |
| `PersonalOS/App` | Einstieg, Navigation, Startzustände für Tests |
| `PersonalOS/DesignSystem` | Maße, Farben, Animationen, Auswahlmenü |
| `PersonalOS/Models` | Plan, Blöcke, Anker, Kalendertage, Vorlagen, Speicherung, Beispieldaten |
| `PersonalOS/Features/Planner` | Navigation und Datumslogik |
| `PersonalOS/Features/Planner/Day` | Tagesplan mit Store, Timeline, Blöcken, Palette |
| `PersonalOS/Features/Planner/Calendar` | Monatsansicht |
| `PersonalOS/Features/Library` | Aktivitäten, Workspaces, Vorlagen, Archiv |
| `PersonalOSTests`, `PersonalOSUITests` | Planlogik; Gesten und Screenshots |

Neue Dateien in diesen Ordnern gehören automatisch zum Target. Designentscheidungen und Grenzen: [docs/DESIGN.md](docs/DESIGN.md).
