# Personal OS · Windows Companion

Phase 13.3: eine portable Tray-App, die Fenster auf den Monitoren dieses PCs speichert, anordnet und den Desktop davor wiederherstellt. Auf Wunsch mit dem Personal-OS-Konto verbunden: Dann zeigt das iPad die Anordnungen und das iPhone kann sie starten, wechseln und beenden. Ohne Konto geht alles andere genauso, auch ohne Netzwerk.

| Ordner | Inhalt |
|---|---|
| `Core` | Regeln ohne Windows: Layoutberechnung, Monitore, Zuordnung, Sitzung, Speicherung |
| `Core/Cloud` | Anmeldung, Freigabe, Vorschauen, Status und Anfragen über Supabase |
| `App` | WPF-Oberfläche (`Panel`) und Win32-Anbindung (`Native`) |
| `Tests` | Regeln mit gedachtem Schreibtisch, echte Testfenster, Oberfläche, fertige EXE |
| `TestWindows` | Harmlose Fenster für die Tests |
| `CloudTests` | Derselbe Cloud-Client gegen ein lokales Supabase, siehe Workflow „Cloud Tests“ |

## Bauen und testen

Benötigt das .NET 10 SDK unter Windows 11.

    dotnet test Tests/Tests.csproj
    dotnet publish App/App.csproj -c Release -r win-x64 -o artifacts/PersonalOS

Mit `SHOTS=<Ordner>` speichern die Tests Bilder jedes Zustands. `E2E_EXE=<Pfad>` prüft die fertige EXE und minimiert dabei alle anderen Fenster, deshalb nur auf einem freien Desktop. Der Workflow „Build Windows Companion“ macht alles davon und liefert das ZIP.

## Entscheidungen

**Koordinaten sind Anteile am Arbeitsbereich.** Gerechnet wird in echten Pixeln, links vom Hauptmonitor also mit negativem X. Gespeichert wird der sichtbare Rahmen ohne den unsichtbaren Rand, den Windows um Fenster legt. Gerundet werden Kanten, nicht Größen, damit sich halbe Fenster weiter berühren.

**Monitore haben keine Nummer.** Erkannt wird zuerst das Gerät über seinen Pfad, dann dasselbe Modell und zuletzt ein Monitor auf derselben Seite des Hauptmonitors. Die Namen kommen aus der Anordnung auf dem Tisch.

**Zuordnen statt raten.** Sicher ist nur dasselbe Fenster, ein eindeutiger Titel oder das einzige Fenster eines Programms. Alles andere wird gefragt und danach gemerkt, solange das Fenster offen ist. Fensterkennungen gelten nur mit Prozess und dessen Startzeit.

**Der Rückweg liegt auf der Platte, bevor sich etwas bewegt.** Ein Wechsel behält die Sicherung vor dem ersten Start. Kein Start und kein erneutes Anwenden überschreibt sie. Gibt es nach einem Neustart keines der Fenster von vorher mehr, bietet das Beenden nur noch das Beibehalten an.

**Nach einem Neustart oder Update wird verglichen, nicht gehandelt.** Die Sitzung merkt sich, wie die Fenster nach dem Start wirklich standen (`Session.Arranged`). Weicht der Desktop davon ab (`Core/Review.cs`), zeigt die Oberfläche „Anordnung geändert“ und bietet „Erneut anwenden“ an, das denselben geprüften `StartCommand` nutzt. Es zählen nur Fenster des Workspace.

**Bearbeiten ändert nur, was angefasst wurde** (`App/Panel/EditorPages.cs`, `CompanionService.Edit`). Der Editor schickt je Fenster mit, ob Platz oder Seite neu sind. Alles andere bleibt, wie es beim Speichern ist, nicht wie es beim Öffnen des Editors war. Eine andere Seite erhöht die Revision nicht, denn die Anordnung ist dieselbe. Ein am PC geänderter Name geht zuerst in die Bibliothek (`Workspace.IsRenamed`), danach hat sie wieder das Sagen.

**Projekt und Seite** (`Core/Contents.cs`) bleiben auf diesem PC. Das Projekt steht im Titel von Visual Studio Code, die Adresse dazu in dessen eigener Projektliste (`App/Native/Projects.cs`, nur gelesen). Eine Seite gibt es nur, wenn sie gewählt wurde. Tablisten aus älteren Versionen werden weiter geöffnet, aber nicht mehr angelegt.

**Der Weg zu Chrome** (`App/Native/ChromeLink.cs`, `Chrome-Erweiterung/`): Chrome startet `PersonalOS.exe` ein zweites Mal ohne Fenster (Native Messaging), beide sprechen über Pipes, die nur dieser Benutzer öffnen kann. Der Companion fragt nach Tabs oder zeigt eine Seite, die Erweiterung meldet Lernfortschritt. Was sie nicht loswird, behält sie und schickt es später.

**Chrome-Fenster werden nicht geraten** (`Browser.Assign`). Chrome kennt keine Fensterkennungen von Windows. Es zählt derselbe Platz zusammen mit dem Titel, oder ein Platz, an dem nur ein Fenster steht. Nie der Titel allein, die Zahl der Tabs oder die Reihenfolge. Beim Start wird die Seite erst gezeigt, wenn alle Fenster stehen. Bleibt es unklar, wird das gemeldet.

**Das Lesezeichen kennt keinen Kursanbieter.** Verknüpft ist ein Tab, keine Website. Gezählt wird nur, solange er vorn ist, Chrome den Fokus hat und jemand am PC sitzt (`settle` in `hintergrund.js`). Die Stelle ist ein Absatz mit seinem Abstand zum oberen Rand, die Scrollhöhe nur der Ersatz. Andere Herkunft, Anmeldeseiten und Fehlerseiten werden nie übernommen; der Companion prüft das noch einmal (`Record`).

`RealContentTests` prüfen alles mit den echten Programmen, wenn `CODE_EXE`, `CHROME_EXE` (Chromium) und `EXTENSION` gesetzt sind. Dort sind die zwei Minuten Sekunden, und der Zugriff auf die Testseite ist schon erteilt.

**`IDesktop` kann nichts schließen.** Es gibt dort kein Schließen, kein Beenden und keine Wiedergabe.

**Ein Start öffnet, was fehlt** (`Core/Opening.cs`, `App/Native/Programs.cs`). Geöffnet wird nur, was beim Speichern auf diesem Desktop stand, mit dem gespeicherten Projekt oder der gewählten Seite und nie als Administrator. Von außen kommt weiterhin nur die ID des Workspace. Erst wenn alles andere geklärt ist, wird etwas geöffnet; gewartet wird höchstens 30 Sekunden. Fenster, die sich danach selbst verschieben oder einem anderen Platz machen (Ladefenster), werden verfolgt. Beim Wiederherstellen des Desktops bleiben sie offen und werden minimiert.

**Autostart nur für den angemeldeten Benutzer.** Beim ersten Öffnen trägt sich die App unter `HKCU\…\Run` ein, danach entscheidet nur noch der Schalter im Tray-Menü oder Windows selbst. Aus einem temporären Ordner heraus (direkt aus dem ZIP) wird nichts eingetragen.

**Neue Versionen übernehmen selbst.** Liegt am Platz der laufenden EXE eine andere, startet die App diese und beendet sich, aber nie bei offenem Fenster oder während einer Aktion. `ablegen.sh <zip> <Ordner>` legt einen Build so ab. Es wird nichts heruntergeladen.

**Hängende Programme halten nichts auf.** Jedes Fenster wird vorher kurz angesprochen und danach asynchron bewegt. Ob es dort steht, wird nachgemessen.

**Verbinden ist eine Entscheidung am PC.** Nach der Anmeldung wird die Freigabe eigens erklärt und erteilt. Gleiche Namen werden gefragt („Mit vorhandenem Workspace verknüpfen“ oder „Separat anlegen“), nie von selbst verbunden. Trennen nimmt Freigabe, Status und geteilte Vorschauen zurück; Workspaces bleiben auf beiden Seiten.

**Es geht nur hinaus, was die Vorschau braucht:** Monitore, Rechtecke als Anteile und Programmnamen. Titel, Pfade, Adressen, Fensterkennungen und die Desktop-Sicherung bleiben hier. Der Server lehnt alles andere ab.

**Eine Anfrage wird höchstens einmal ausgeführt.** Der PC holt sie mit seiner eigenen Anmeldung ab, prüft Frist, Revision und Sitzung und führt sie über denselben `CompanionService.Execute` aus wie ein Klick. Was abgelaufen ist oder während einer Unterbrechung kam, wird nie nachgeholt. Gesperrt bewegt sich nichts.

**Die Anmeldung liegt verschlüsselt vor** (DPAPI, nur für diesen Windows-Benutzer). Das Passwort wird nicht gespeichert.

## Einschränkungen

- Projekte gibt es nur für Visual Studio Code, Seiten und Lesezeichen nur für Google Chrome mit der Erweiterung. Andere Programme zeigen, was sie beim Öffnen selbst zeigen.
- Wechselt ein Kurs die Domain, muss der Tab neu gewählt werden.
- Wer länger als eine Minute weder Maus noch Tastatur berührt, etwa bei einem Video, gilt als nicht am PC. Diese Zeit zählt nicht.
- Fenster mit Administratorrechten lassen sich nicht verschieben, das wird gemeldet.
- Fenster auf anderen virtuellen Desktops gelten als nicht geöffnet.
- Die EXE ist nicht signiert, deshalb warnt SmartScreen beim ersten Start.
