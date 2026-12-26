# Designentscheidungen und Einschränkungen

## Entscheidungen

**Glas nur für Bedienung.** Navigation, Palette, Finish-Button und Undo sind Liquid Glass. Die Blöcke sind Inhalt und bleiben matte, neutrale Flächen; ihre Art zeigt das farbige Symbol. So bleibt klar, was Werkzeug und was Plan ist.

**Der Faden.** Eine feine vertikale Linie verbindet Anker und Blöcke; ihre Symbole liegen alle auf dieser Achse. In einer Pause ist der Faden unterbrochen.

**Pausen sind abgeleitet, nicht gespeichert.** Ein Block kennt nur die Länge der Pause nach ihm. Ob sie erscheint, ergibt sich aus der Reihenfolge. Sortieren, Löschen und Duplizieren können deshalb keine falschen Pausen hinterlassen. Beim Umordnen wandert eine geänderte Pausenlänge mit dem Block davor.

**Native `List`.** Swipe, Full-Swipe, Umordnen und Einfügelücke stammen vom System, ohne eigene Schwellenwerte.

**Pausen beim Ziehen.** Während ein Block umsortiert wird, sind die Pausen ausgeblendet: Sie gehören zur alten Reihenfolge und stünden sonst allein. Nach dem Ablegen blenden sie an der neuen Stelle wieder ein. Technisch sind auch Pausen und Ablageflächen verschiebbar, weil das System sonst viele Ablagen daneben verweigert; am Plan ändert das nichts.

**Abstand zur Palette.** Die Palette steht 108 pt rechts der Timeline, damit ein zum Duplizieren geöffneter Block sie nicht berührt.

**Navigation als `TabView`.** iPadOS zeichnet daraus die schwebende Glaspille, das iPhone eine Tab-Leiste. Weitere Seiten sind später weitere Tabs.

**Eine Seite, zwei Zustände.** Timeline, Blöcke und Button bleiben beim Wechsel dieselben Views. Eine einzige Spring bewegt Breite, Position, Palette und Button. Eine offen gewischte Zeile schließt sich dabei, und ein gerade getippter Name wird übernommen.

**Sprache.** Oberfläche deutsch; „Finish planning“ und „Edit plan“ wörtlich aus der Vorgabe.

## Einschränkungen

- **Eingriff in die Systemliste.** Beim Wischen maskiert iOS die Zeile auf ihre ursprüngliche Breite und schneidet sie dadurch ab. `ListClipDisabler` erweitert diese Maske über öffentliche UIKit-API um eine breite Unteransicht. Nur den Rahmen zu vergrößern reicht nicht, weil iOS ihn beim Loslassen zurücksetzt. Entfernen darf man sie nicht, sonst stürzt die Swipe-Aktion ab. Nach größeren iOS-Updates die Swipe-Screenshots prüfen.
- **Drag beginnt mit kurzem Halten.** Der sofort greifende System-Handle existiert nur im Edit-Modus der `List`, und der schaltet Swipe Actions ab. Der Handle am Block ist deshalb ein Hinweis; ziehen lässt sich der ganze Block.
- **Pausenwiderstand kommt beim Loslassen.** Wird ein Block nur über eine Pause geschoben, bleibt der Plan unverändert und die Pause federt sichtbar zurück. Einen Widerstand während der Bewegung erlaubt das native Umordnen nicht; dafür wäre eine eigene Drag-Engine nötig.
- **Trennlinie unter der letzten Zeile.** Das System blendet sie beim Ziehen aus der Palette ein, obwohl alle Trennlinien ausgeblendet sind. `ListClipDisabler` macht sie über eine leere Maske unsichtbar. Ordnet ein künftiges iOS die Ansichten anders an, wäre nur die Linie wieder zu sehen.
- **Undo** gilt für die letzte Löschung und verschwindet nach 5 Sekunden.
- **Keine Speicherung.** Nach einem Neustart oder Tageswechsel beginnt ein neuer Tag.
- **iPhone** ist lauffähig vorbereitet (Palette unten), aber noch nicht gestaltet.
- **Aktive und abgeschlossene Blöcke** gibt es noch nicht, daher ist beim erneuten Bearbeiten alles änderbar.
