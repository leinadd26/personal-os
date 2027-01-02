# Personal OS

Native SwiftUI-App für iPad und iPhone. Aktueller Stand: auf dem iPad der Planer mit Heute, Morgen und Monatskalender sowie die Bibliothek mit Aktivitäten, Workspaces, Tagesvorlagen und Routinen; auf dem iPhone die Tagesausführung, im Hochformat als Tagesverlauf, im Querformat als Vollbild. To-dos gibt es auf beiden Geräten, unabhängig vom Plan. Beide Geräte gleichen sich über ein privates Konto ab und funktionieren auch ohne Netz. Auf dem iPhone zeigen Sperrbildschirm und Dynamic Island den laufenden Block.

- Mindestversion: iPadOS / iOS 26.0
- Build: Xcode 27.2 auf dem GitHub-Runner `xcode-27` (ARM64)
- Bundle-ID: `com.leinadd26.personalos` (nicht ändern, sonst wird aus dem Update eine zweite App)

## Auf iPad und iPhone installieren

1. Auf GitHub: **Actions → Build unsigned IPA → Run workflow**.
2. Nach dem Lauf das Artifact `PersonalOS-unsigned-ipa-…` laden und entpacken.
3. `PersonalOS-unsigned.ipa` in Sideloadly öffnen, iPad oder iPhone auswählen, starten.
4. Auf dem Gerät, falls nötig: Entwicklermodus aktivieren und dem Entwicklerprofil vertrauen.

Für Updates in Sideloadly immer dieselbe Apple-ID und dieselbe Bundle-ID-Einstellung verwenden. Mit kostenloser Apple-ID läuft die Signatur nach 7 Tagen ab und muss erneuert werden.

## Zeiten im Tagesplan

Auf dem iPad lässt sich rechts an jedem Anker wählen, wann die folgende Phase beginnen soll. Daraus rechnet die App für jeden Block ein ungefähres Zeitfenster aus, auch in Vorlagen. Sport zählt mit einem Puffer, den man am Block ändert (sonst 2 Stunden). Die Zeiten dienen nur der Orientierung: Auf dem iPhone startet und endet weiterhin alles von Hand.

## Beispieltag auf dem iPhone

Ohne fertig geplanten Tag zeigt das iPhone „Heute ist nichts geplant“. **Beispieltag ausprobieren** startet einen Testtag, der getrennt gespeichert wird. Über „Beispieltag“ unter dem Datum lässt er sich neu beginnen oder schließen. Die erste Pause dauert 1 Minute und der letzte Block 2 Minuten, damit das Überziehen schnell zu sehen ist.

## Neues To-do über die Aktionstaste

**Einstellungen → Aktionstaste → Steuerelement → Personal OS „Neues To-do“.** Dasselbe Steuerelement gibt es im Kontrollzentrum (halten → „Steuerelement hinzufügen“) und unten auf dem Sperrbildschirm (halten → „Anpassen“).

## Datenbank erweitern

To-dos und Routinen brauchen drei zusätzliche Tabellen. Einmal `supabase/migrations/20261229_personal_os_todos_v1.sql` im SQL-Editor des Projekts ausführen und die App auf beiden Geräten neu öffnen.

## Screenshots

**Actions → iPad screenshots and tests → Run workflow**. Der Lauf testet die App im iPad-Simulator und liefert Screenshots für leer, gefüllt, Overview und Kalender, jeweils hell und dunkel, quer und hoch, dazu die Bibliothek, das iPhone sowie Swipe-, Drop-, Vorlagen- und Symbolzustände.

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
| `PersonalOS/Features/Todos` | To-dos, Schnelleingabe, Pille, Erinnerungen |
| `PersonalOS/Features/Run` | Tagesausführung auf dem iPhone |
| `PersonalOSTests`, `PersonalOSUITests` | Planlogik; Gesten und Screenshots |

Neue Dateien in diesen Ordnern gehören automatisch zum Target. Designentscheidungen und Grenzen: [docs/DESIGN.md](docs/DESIGN.md). Datenaufbau und Abgleich: [docs/DATA.md](docs/DATA.md).
