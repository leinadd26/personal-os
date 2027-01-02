# Designentscheidungen und Einschränkungen

## Entscheidungen

**Glas nur für Bedienung.** Navigation, Palette, Finish-Button und Undo sind Liquid Glass. Die Blöcke sind Inhalt und bleiben matte, neutrale Flächen; ihre Art zeigt das farbige Symbol. So bleibt klar, was Werkzeug und was Plan ist.

**Der Faden.** Eine feine vertikale Linie verbindet Anker und Blöcke; ihre Symbole liegen alle auf dieser Achse. In einer Pause ist der Faden unterbrochen.

**Pausen sind abgeleitet, nicht gespeichert.** Ein Block kennt nur die Länge der Pause nach ihm. Ob sie erscheint, ergibt sich aus der Reihenfolge. Sortieren, Löschen und Duplizieren können deshalb keine falschen Pausen hinterlassen. Beim Umordnen wandert eine geänderte Pausenlänge mit dem Block davor.

**Native `List`.** Swipe, Full-Swipe, Umordnen und Einfügelücke stammen vom System, ohne eigene Schwellenwerte.

**Pausen beim Ziehen.** Während ein Block umsortiert wird, sind die Pausen ausgeblendet: Sie gehören zur alten Reihenfolge und stünden sonst allein. Nach dem Ablegen blenden sie an der neuen Stelle wieder ein. Technisch sind auch Pausen und Ablageflächen verschiebbar, weil das System sonst viele Ablagen daneben verweigert; am Plan ändert das nichts.

**Zeiten zur Orientierung.** Rechts an jedem Anker steht, wann die folgende Phase beginnt, unter jedem Block leise „ca. 09:00 – 10:30“. Nichts startet oder sperrt sich deshalb. Ein Block behält mit und ohne Zeit dieselbe Höhe, damit beim Rechnen nichts springt. Der Hinweis über einem Anker nennt beim Planen den frühesten Beginn und die freie Zeit, in der Übersicht nur, was am Tag zählt. Passt ein Wunsch nicht, steht dort „Auf 13:15 verschoben · Wunschzeit 13:00“. Während des Umordnens ist er ausgeblendet.

**Wunschzeit mit „Übernehmen“.** Das Rad zeigt den errechneten Beginn. Würde schon das Öffnen oder Drehen zählen, ersetzte es unbemerkt den ursprünglichen Wunsch. Früher als das Ende der vorigen Phase springt das Rad zurück.

**Abstand zur Palette.** Die Palette steht 108 pt rechts der Timeline, damit ein zum Duplizieren geöffneter Block sie nicht berührt.

**Navigation als `TabView`.** iPadOS zeichnet daraus die schwebende Glaspille, das iPhone eine Tab-Leiste. Weitere Seiten sind später weitere Tabs.

**Heute, Morgen, Kalender als leise Textziele.** Sie stehen oben links im Planer, nur die Auswahl hat eine Fläche. Eine Leiste neben der Timeline schied aus: Auf 11 Zoll bliebe dafür nur Platz, wenn die Timeline schmaler würde oder nach links gewischte Blöcke darüberführen. Die Ziele behalten auf jeder Seite denselben Ort.

**Abstand unter den Zielen.** Der Tag beginnt deutlich unter der Navigation, im Hochformat mit mehr Luft als im Querformat. Titel und Buttons bleiben immer in einer Flucht mit ihr; nach „Finish planning“ rückt nur die Timeline in die Mitte.

**Ein Store pro Tag.** `DayStore` gehört zu genau einem Datum, `PlannerStore` entscheidet nur, welcher Tag zu sehen ist. Undo, offene Namen, Menüs und Rückfragen können deshalb keinen anderen Tag treffen, auch nicht um Mitternacht.

**Kalendertage statt Zeitpunkte.** Pläne hängen an einem `CalendarDay` (Jahr, Monat, Tag). Reisen und Zeitumstellung verschieben sie nicht.

**Entwurf erst ab der ersten Änderung.** Ansehen speichert nichts. Ist ein Tag wieder im Ausgangszustand, verschwindet auch sein Entwurf. Fertig geplant ist ein Tag erst durch „Finish planning“; das sagt nichts über die Ausführung.

**Kalenderzellen.** Alle Zellen haben eine feste, gleiche Größe und zeigen, was hineinpasst: drei, zwei oder eine Gruppe, sonst die Blockzahl. Die Anzahl steht vor dem Namen, damit lange Namen sie nicht abschneiden. Haken: geplant. Stift: Entwurf. Gefüllter Kreis: heute.

**Ankersymbol als Popover.** Ein Menü öffnet sich auch beim Halten und würde das Verschieben am Symbol blockieren.

**Gewählte Werte im Dark Mode** sind fast so hell wie Titel, Platzhalter bleiben zurückhaltend (`Color.chosenValue`).

**Eine Seite, zwei Zustände.** Timeline, Blöcke und Button bleiben beim Wechsel dieselben Views. Eine einzige Spring bewegt Breite, Position, Palette und Button. Eine offen gewischte Zeile schließt sich dabei, und ein gerade getippter Name wird übernommen.

**Sprache.** Oberfläche deutsch; „Finish planning“ und „Edit plan“ wörtlich aus der Vorgabe.

**Eine Planseite für Tage und Vorlagen.** `PlanPage` zeigt Timeline, Palette und Undo, `DayStore` enthält die Logik. Eine Vorlage ist derselbe Plan ohne Datum: angesehen im Zustand Overview, bearbeitet im Zustand Planning. Beim Bearbeiten verschwindet nur die Liste links; beide Navigationsebenen gehören nicht zur Seite und bewegen sich deshalb nie.

**Ein Wert für die Buttons oben rechts.** Beim Wechsel zwischen Planung und Übersicht folgen Titel und Symbol beider Buttons demselben laufenden Animationswert (`Morph`), die Breite animiert das System mit derselben Feder. In der Mitte tauschen die Beschriftungen den Platz, deshalb ist immer genau eine zu sehen. „Vorlagen“ und „…“ sind ein einziges Menü, das seine Form ändert. So bleibt nichts stehen, auch wenn der Wechsel mittendrin umkehrt.

**Verknüpft über IDs.** Blöcke merken sich die ID einer Aktivität oder eines Workspace und zeigen deren heutigen Namen. Archivieren ändert keine Zuweisung, Archiviertes fehlt nur in der Auswahl. Tage und Vorlagen teilen nie Einträge, beim Übernehmen wird alles kopiert.

**Ein Entwurf pro Bibliothek.** Änderungen an einer Vorlage liegen bis zum Speichern getrennt daneben, auch auf dem Gerät. Sie überstehen deshalb Tabwechsel und Neustart. Wird dieselbe Vorlage aus dem Planer ersetzt, nennt die Rückfrage den offenen Entwurf.

**Namen sind je Liste eindeutig**, auch gegenüber dem Archiv. So gibt es beim Reaktivieren und in Rückfragen keine Verwechslung.

**iPhone: ein Zustand, zwei Ansichten.** `DayRun` beschreibt, wo der Tag steht. Hochformat und Querformat zeigen denselben Stand; Drehen löst nichts aus. Ob iPhone oder iPad entscheidet das Gerät, nicht die Fensterbreite.

**Der Anker gehört zum wartenden Block.** Steht er direkt davor, nennt ihn die Karte. In den Verlauf darüber kommt er erst mit dem Start, sonst stünde er doppelt da.

**„Zum Block“ nur bei Bedarf.** Der Rückweg erscheint, wenn mehr als die Hälfte der aktuellen Karte aus dem Bild ist, und verschwindet erst wieder, wenn drei Viertel zu sehen sind. Ziehen über das Seitenende hinaus zählt nicht. Beschriftungen, die sich an einer Stelle ablösen, blenden nacheinander statt übereinander (`takingTurns`).

**Zeit aus Zeitpunkten.** Gespeichert werden Beginn und bereits erfasste Dauer, nie ein laufender Zähler. Hintergrund, Sperre und Neustart verlieren deshalb nichts.

**Mehrfachtipps zählen als einer.** Der Button des nächsten Schritts liegt an derselben Stelle. Tipps im Abstand unter 0,5 Sekunden gelten als eine Serie und lösen nur einen Schritt aus.

**Mitternacht.** Ein laufender Block und eine laufende Pause bleiben bei ihrem Tag. Wird danach noch daran gearbeitet, wartet auch der nächste Block dieses Tages; „Zum heutigen Tag“ wechselt bewusst. Am nächsten Morgen beginnt das iPhone mit dem neuen Tag. Unerledigtes wandert nie mit.

**Der begonnene Plan gilt.** Mit dem ersten Start wird der Plan mit der Ausführung gespeichert. Spätere Planänderungen verschieben keinen laufenden Tag.

**Erster Start: eine Szene, drei Schritte.** Fokus, Pause und Sport kommen als drei Körper an, jeder mit eigenem Gewicht. Sie werden zu den Ringen eines Zahlenschlosses und drehen sich dabei einmal ganz. Ihre Marken leuchten mit dem Ausfüllen auf, die Ringe suchen, solange der Server gefragt wird. Nach dem Abgleich springt der Bügel auf, die Blöcke legen sich auf die Bildschirme, und der Bügel schließt sich zum Siegel. „Fertig“ führt durch den eigenen Bildschirm in die App.

**Federn statt Zeitleiste.** `SceneDirector` gibt jedem Teil nur neue Ziele, manche etwas später. Ein früher Tipp, eine Drehung oder die Tastatur ändern Ziele, nie Positionen; deshalb springt nichts. Haptik gibt es nur bei Berührungen in der Szene. Liegt alles still, wird nichts mehr gezeichnet.

**Erfolg heißt Abgleich.** „Verbunden“ erscheint erst, wenn der Server seit dieser Anmeldung geantwortet hat (`SyncStore.isConfirmed`), nicht wegen eines gespeicherten Zeitpunkts. Gezeigt werden nur bekannte Geräte, und verbunden heißt das andere nur, solange der Server es meldet.

**Wer den ersten Start sieht.** Nur Geräte ohne Daten und ohne Sitzung (`Setup`). Eine abgebrochene Einrichtung geht beim nächsten Start weiter. „Später“ lässt die App wie bisher ohne Konto nutzen.

**To-dos stehen neben dem Plan, nicht darin.** Eine Pille oben rechts öffnet sie, auf dem iPhone als Sheet, auf dem iPad als Popover. Sie nehmen dem Zeitstrahl keinen Platz und keine Zeit.

**Das Licht ist ein Hinweis, kein Puls.** Es läuft beim Öffnen der App, nach dem Hinzufügen und zu Beginn einer Pause einmal zur Zahl. Dicht aufeinanderfolgende Anlässe zählen als einer (`GlintGate`). Während eines laufenden Blocks bleibt es aus und wird auch nicht nachgeholt. Mit „Bewegung reduzieren“ hellt nur der Rand kurz auf.

**Zeit und Tag kommen aus dem Text.** Beim Schreiben eines neuen To-dos liest `TodoPhrases` deutsche Angaben wie „morgen um 10 Uhr“ oder „in 30 min“, nur auf dem Gerät. Übernommene Stellen sind violett unterstrichen, stehen sofort in den Feldern und fallen beim Sichern aus dem Titel. Was mehreres heißen kann, bleibt Text. „In 30 min“ zählt ab dem Moment, in dem es dastand. Eine Auswahl von Hand gilt mehr als der Text, für Tag und Uhrzeit getrennt, und nimmt die ersetzten Wörter mit. Gespeicherte Titel werden nie neu gelesen.

**Das To-do-Widget zeigt drei Zeilen und öffnet die Liste.** Bis drei offene Aufgaben stehen alle da, sonst zwei und die Zahl der übrigen. Je weniger es sind, desto größer stehen sie: eine allein mit kräftigem Titel und der Uhrzeit darunter, zwei mit mehr Luft. Lange Titel werden gekürzt und verkleinern nie die anderen Zeilen. Passen bei großer Schrift keine drei Zeilen, sind es zwei. Widget, iPhone-Liste und iPad-Liste nutzen dieselbe Reihenfolge (`TodoEntry.inOrder`): alles mit Uhrzeit nach Datum und Uhrzeit, danach alles ohne, Rückstände eingeschlossen. Abgehakt wird in der App.

**App und Widget teilen sich einen Eintrag im Schlüsselbund.** Darin stehen nur Titel, Tag und Uhrzeit offener Aufgaben, nur auf diesem Gerät. Eine App Group vergibt eine kostenlose Apple-ID nicht, und eine nicht gewährte Berechtigung könnte die Erweiterung samt Live Activity lahmlegen. Kann das Widget den Eintrag nicht lesen, sagt es das. Nach dem Abmelden ist er leer. Ob das Signierwerkzeug App und Erweiterung eine gemeinsame Gruppe gibt, zeigt nur das Gerät.

**Das Widget ist so aktuell wie die App auf diesem Gerät.** Nach jeder Änderung und jedem Abgleich bittet die App um eine neue Zeichnung, den Tageswechsel kennt das Widget im Voraus. Wann gezeichnet wird, entscheidet das System, meist sofort, um Mitternacht auch einige Minuten später. Änderungen vom iPad kommen an, sobald die App auf dem iPhone sie abgeglichen hat. Im Hintergrund geschieht das nicht.

**Auswählen ersetzt die Tastatur.** Uhrzeit und Kalender öffnen sich mit einem Tipp im Formular. Erst „Übernehmen“ setzt die Uhrzeit. Die Tastatur kommt nur mit einem Tipp in den Text zurück.

**Überfälliges bleibt an seinem Tag.** Heute steht es einmal in der gemeinsamen Liste, mit „Offen seit“ und dem ursprünglichen Datum. Der Kalender zeigt es weiter dort, wo es hingehörte.

**Die PC-Karte kommt vom rechten Rand.** Sie folgt dem Finger, liegt über jeder Ansicht des iPhones und schließt per Wischen, Tippen daneben oder ×. Die Pille am Block öffnet dieselbe Karte mit seinem Workspace. Auf Heute steht kein dauerhafter PC-Status. Der Name ist ein natives Menü und wechselt nur das Bild; erst Starten oder Wechseln sendet etwas. „Aktiv“ erscheint erst nach der Bestätigung. Ein Block und sein Workspace enden unabhängig voneinander, deshalb bleibt die Pille in der Pause stehen, solange der Workspace läuft.

## Einschränkungen

- **Erinnerungen vom iPad** kommen auf dem iPhone erst an, wenn die App dort läuft oder wieder geöffnet wird. Eigene Push-Nachrichten gibt es nicht.
- **Routinen** lassen sich nur als Ganzes pausieren oder archivieren. Zurücknehmen lässt sich nur der jeweils letzte Haken, weil alle späteren Termine auf den früheren aufbauen.

- **Eingriff in die Systemliste.** Beim Wischen maskiert iOS die Zeile auf ihre ursprüngliche Breite und schneidet sie dadurch ab. `ListClipDisabler` erweitert diese Maske über öffentliche UIKit-API um eine breite Unteransicht. Nur den Rahmen zu vergrößern reicht nicht, weil iOS ihn beim Loslassen zurücksetzt. Entfernen darf man sie nicht, sonst stürzt die Swipe-Aktion ab. Nach größeren iOS-Updates die Swipe-Screenshots prüfen.
- **Drag beginnt mit kurzem Halten.** Der sofort greifende System-Handle existiert nur im Edit-Modus der `List`, und der schaltet Swipe Actions ab. Der Handle am Block ist deshalb ein Hinweis; ziehen lässt sich der ganze Block.
- **Pausenwiderstand kommt beim Loslassen.** Wird ein Block nur über eine Pause geschoben, bleibt der Plan unverändert und die Pause federt sichtbar zurück. Einen Widerstand während der Bewegung erlaubt das native Umordnen nicht; dafür wäre eine eigene Drag-Engine nötig.
- **Trennlinie unter der letzten Zeile.** Das System blendet sie beim Ziehen aus der Palette ein, obwohl alle Trennlinien ausgeblendet sind. `ListClipDisabler` macht sie über eine leere Maske unsichtbar. Ordnet ein künftiges iOS die Ansichten anders an, wäre nur die Linie wieder zu sehen.
- **Undo** gilt für die letzte Löschung und verschwindet nach 5 Sekunden.
- **Seitenwechsel während des Tippens.** Erst schließt die Tastatur, 150 ms später wechselt die Seite (`afterTyping`). Verschwindet das Textfeld, während das System seinen Fokus noch umstellt, beendet UIKit die App.
- **Speicherung auf dem Gerät**, eine JSON-Datei pro Tag unter `Application Support/Plans`. Wird die App gelöscht, kommen nur abgeglichene Pläne zurück. Eine unlesbare Datei wird beiseitegelegt und betrifft nur ihren Tag.
- **Vorlage übernehmen** lässt sich nicht rückgängig machen; darauf weist die Rückfrage hin.
- **Bibliothek** in einer Datei unter `Application Support/Library`. Die Beispiele entstehen nur, wenn es sie noch nicht gibt. Eine unlesbare Datei wird beiseitegelegt.
- **Workspaces zeigen nur, was der PC gespeichert hat.** Ohne gespeicherte Anordnung steht dort genau das. Das iPad startet nichts. Seiten, Projekte und Lesestellen bleiben am PC.
- **Endgültig löschen** kann man in der Bibliothek nicht, nur archivieren.
- **iPhone** zeigt nur die Tagesausführung. Planer und Bibliothek gibt es dort nicht. Die bestätigten Pläne kommen über den Abgleich.
- **Einstellungen:** ein Zahnrad rechts in der Kopfzeile, auf dem iPad mit schwebendem Fenster, auf dem iPhone mit Sheet. Ein orangefarbener Punkt zeigt, dass etwas offen ist.
- **Einführung ansehen** (Einstellungen, „Ausprobieren“) spielt den ersten Start mit einem eigenen Konto-Ersatz ab. Felder lassen sich dort nicht ausfüllen, Konto, Pläne und laufende Blöcke bleiben unberührt.
- **Die Szene braucht Metal.** Kommt ein Gerät nicht nach, zeichnet sie mit weniger Bildpunkten. Mit „Bewegung reduzieren“ blenden ruhige Zustände ineinander.
- **Zeiten auf dem iPad** rücken jede volle Minute nach, solange der Tag läuft. Sie beruhen auf dem zuletzt empfangenen Stand des iPhones. Das iPhone selbst zeigt keine Vorschau des Tages.
- **Fortschritt auf dem iPad** steht in der Übersicht neben dem Namen des Blocks, als Uhrzeit oder gemessene Dauer. Eine mitlaufende Uhr gibt es dort nicht, weil das iPad nur den zuletzt empfangenen Stand kennt.
- **Sperrbildschirm und Dynamic Island** zeigen denselben Zustand wie die App. „Block starten“ gibt es dort nicht: Nach der Pause führt „Zum Block“ in die App.
- **Zeiten der Live Activity** zeichnet das System aus Zeitpunkten. Ein laufender Text beansprucht dort die ganze verfügbare Breite. Deshalb hält der breiteste mögliche Text unsichtbar den Platz frei (`TimeText`), und die Island bleibt schmal. Sechs Minuten vor dem Ende der geplanten Zeit und zur vollen Stunde der Stoppuhr zeichnet das System neu (`nextRedraw`).
- **Minuten der Live Activity**: Herunter zählt dort nur `Text(timerInterval:)`. `Text(.dateRange(endingAt:))` sieht beim Zeichnen gleich aus, läuft außerhalb der App aber nicht weiter; bis Phase 13.6 blieb deshalb die geplante Dauer stehen. Ein Systemformat nur für Minuten, das weiterläuft, gibt es nicht. „67 min“ ist deshalb der vordere Teil von „67:42“, der Rest ist abgeschnitten.
- **Gedimmter Bildschirm** (Always-On): Das System ersetzt dort die Sekunden durch Striche. „67 min“ bleibt, in den letzten sechs Minuten steht „5:--“ und zuletzt „0:--“ statt „59 s“.
- **Restzeit in der App**: ab 6 Minuten in angefangenen Minuten („45 min“), darunter „5:20“, in der letzten Minute „59 s“, danach mit Plus (`PlannedTime`). Sperrbildschirm und Dynamic Island zeigen dasselbe, nur zusätzliche Zeit immer als „+0:05“. Das System zeichnet dort bis zu einer halben Minute zu spät neu, bewegt Fortschrittslinien aber pünktlich. Deshalb laufen mehrere Formate gleichzeitig, und eine Linie als Maske deckt jedes genau zu seiner Zeit auf (`Gate`). Weil solche Masken das Zeichnen verlangsamen, kommen „59 s“ und „Über Plan“ erst sechs Minuten vor dem Ende dazu, bei einer kürzeren Pause zehn Sekunden nach ihrem Beginn. Zeichnet das System dann nicht neu, läuft die Zeit richtig weiter, nur als „0:59“ und weiter mit „Bis 12:44“.
- **Tippen außerhalb der App**: Die Aktionen sind Schalter (`Toggle`), weil das System deren anderen Zustand schon beim Berühren zeigt, bevor die App geweckt ist.
- **Stoppuhr** zählt überall nur volle Sekunden (abgerundet). Die Formate des Systems runden sonst zur nächsten Sekunde, und die Zeit spränge beim Stoppen zurück.
- **Wechsel in der Live Activity**: Alle Teile leiten sich aus demselben Stand ab und benutzen dieselbe kurze Bewegung (`Animation.step`, `takesTurns`). Die Kapseln bleiben stehen, nur ihre Beschriftung wechselt; „Fortsetzen“ kommt links dazu.
- **Beispieltag** bleibt, bis der Nutzer ihn schließt, auch wenn ein echter Plan eintrifft. Er lässt sich nicht öffnen, solange ein echter Block oder eine Pause läuft.
- **Schritte vom Sperrbildschirm** zählen bis zum Tippen, nicht bis die App wach ist. Zuerst wird lokal gespeichert, dann die Anzeige erneuert, danach abgeglichen. Beschriftungen wechseln dort ohne Überblendung, damit sich eine und zwei Aktionen nie überlagern.
- **Beim erneuten Bearbeiten** ist auf dem iPad alles änderbar. Was das iPhone schon begonnen oder beendet hat, bleibt dort trotzdem erhalten.
- **Bildschirm wach** bleibt nur im Querformat, während Zeit gemessen wird.
