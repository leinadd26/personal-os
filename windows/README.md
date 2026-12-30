# Personal OS · Windows Companion

Phase 13.1: eine portable Tray-App, die Fenster auf den Monitoren dieses PCs speichert, anordnet und den Desktop davor wiederherstellt. Ohne Konto und ohne Netzwerk.

| Ordner | Inhalt |
|---|---|
| `Core` | Regeln ohne Windows: Layoutberechnung, Monitore, Zuordnung, Sitzung, Speicherung |
| `App` | WPF-Oberfläche (`Panel`) und Win32-Anbindung (`Native`) |
| `Tests` | Regeln mit gedachtem Schreibtisch, echte Testfenster, Oberfläche, fertige EXE |
| `TestWindows` | Harmlose Fenster für die Tests |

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

**`IDesktop` kann nichts schließen.** Es gibt dort kein Schließen, kein Beenden und keine Wiedergabe.

**Autostart nur für den angemeldeten Benutzer.** Beim ersten Öffnen trägt sich die App unter `HKCU\…\Run` ein, danach entscheidet nur noch der Schalter im Tray-Menü oder Windows selbst. Aus einem temporären Ordner heraus (direkt aus dem ZIP) wird nichts eingetragen.

**Neue Versionen übernehmen selbst.** Liegt am Platz der laufenden EXE eine andere, startet die App diese und beendet sich, aber nie bei offenem Fenster oder während einer Aktion. `ablegen.sh <zip> <Ordner>` legt einen Build so ab. Es wird nichts heruntergeladen.

**Hängende Programme halten nichts auf.** Jedes Fenster wird vorher kurz angesprochen und danach asynchron bewegt. Ob es dort steht, wird nachgemessen.

## Vorbereitet für später

- **13.2 Fernsteuerung:** Alle Aktionen sind Befehle (`Core/Commands.cs`) mit Workspace-ID, erwarteter Revision und erwarteter Sitzung und laufen durch `CompanionService.Execute`. Dort werden veraltete Befehle, gesperrter PC und parallele Aktionen abgewiesen. Es fehlen noch: Anfrage-ID mit dauerhafter Doppelprüfung, Annahmefrist und Freigabe des PCs.
- **Vorschau auf anderen Geräten:** `LayoutPreview` enthält nur Monitore, relative Rechtecke und Programmnamen. Die Oberfläche zeichnet bereits daraus. Titel, Pfade, Fensterkennungen und Desktop-Sicherung bleiben am PC.
- **Supabase:** Workspaces haben eine feste ID und eine Revision. Die Verknüpfung mit vorhandenen Workspaces muss bewusst geschehen, nie über den Namen.
- **13.3 Chrome und Startziele:** `SavedWindow` ist der Ort für Adresse oder Projekt. Die Datei ist versioniert.

## Einschränkungen

- Fenster müssen bereits geöffnet sein. Tabs und Projekte werden nicht wiederhergestellt.
- Fenster mit Administratorrechten lassen sich nicht verschieben, das wird gemeldet.
- Fenster auf anderen virtuellen Desktops gelten als nicht geöffnet.
- Die EXE ist nicht signiert, deshalb warnt SmartScreen beim ersten Start.
