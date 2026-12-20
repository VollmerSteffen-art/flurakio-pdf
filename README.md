# Flurakio PDF

Kostenloser PDF-Editor für macOS mit offenem Quellcode. Läuft komplett offline: keine Cloud, kein Konto, kein Tracking, keine Verbindung ins Internet. Gebaut nur mit Bestandteilen von macOS (SwiftUI, PDFKit, Vision, AppKit).

*English version below.*

## Was das Programm kann

- **Seiten verwalten:** PDFs ins Fenster ziehen, alle Seiten als Vorschau sehen, per Ziehen umsortieren, um 90° drehen, löschen.
- **Zusammenfügen und teilen:** mehrere PDFs zu einer Datei verbinden oder nur ausgewählte Seiten als neues PDF speichern.
- **Echtes Schwärzen:** schwarze Rechtecke über Text ziehen. Beim Export wird die Seite als Bild neu geschrieben, der Text darunter ist danach nicht mehr in der Datei, also weder markierbar noch kopierbar noch durchsuchbar.
- **Unterschrift und Text:** Unterschrift mit Trackpad oder Maus zeichnen oder als Bild laden (heller Hintergrund wird auf Wunsch entfernt), speichern und auf beliebige Seiten setzen. Einfache Textfelder mit Größe und Farbe.
- **Komprimieren:** Qualitätsstufen Original, Hoch (150 dpi), Mittel (110 dpi), Klein (75 dpi). Seiten, die dabei größer würden, bleiben automatisch im Original.
- **Texterkennung (OCR):** gescannte Seiten mit Apple Vision durchsuchbar machen. Läuft auf dem Mac.

Die Originaldateien werden nie verändert. Es entsteht immer eine neue Datei.

## Herunterladen und installieren

1. `Flurakio-PDF.dmg` unter [Releases](https://github.com/VollmerSteffen-art/flurakio-pdf/releases/latest) laden.
2. Öffnen und **Flurakio PDF** auf **Programme** ziehen.

Voraussetzung: macOS 14 (Sonoma) oder neuer, Apple Silicon oder Intel.

### Erster Start

Das Programm ist nicht bei Apple beglaubigt (dafür bräuchte es ein kostenpflichtiges Entwicklerkonto). macOS fragt deshalb beim ersten Start nach:

1. Flurakio PDF doppelklicken, die Meldung mit **Fertig** schließen.
2. **Systemeinstellungen → Datenschutz & Sicherheit** öffnen, ganz unten bei „Flurakio PDF wurde blockiert“ auf **Dennoch öffnen** klicken.
3. Noch einmal bestätigen. Danach startet das Programm normal.

## Bedienung in Kürze

| Aufgabe | So geht's |
|---|---|
| PDF öffnen | ins Fenster ziehen oder ⌘O. Weitere Dateien werden hinten angehängt. |
| Seiten umsortieren | in der Übersicht ziehen, oder ⌥⌘↑ / ⌥⌘↓ |
| Drehen / löschen | Seiten auswählen (⌘ und ⇧ wie im Finder), dann ⌘L, ⌘R oder ⌘⌫ |
| Schwärzen | Werkzeug **Schwärzen** (⌘2), Rechteck ziehen |
| Unterschreiben | rechts **Neue Unterschrift zeichnen**, dann Werkzeug **Unterschrift** (⌘3) und auf die Seite klicken |
| Text einfügen | Werkzeug **Text** (⌘4), auf die Seite klicken, Text rechts eingeben |
| Speichern | **Exportieren** (⌘E). Dort Qualität und Texterkennung wählen. |

Rückgängig mit ⌘Z. Unterschriften liegen in `~/Library/Application Support/Flurakio PDF/Unterschriften`.

## Selbst bauen

Braucht Xcode (kostenlos im Mac App Store), sonst nichts.

```bash
./scripts/build_app.sh     # build/Flurakio PDF.app
./scripts/build_dmg.sh     # build/Flurakio-PDF.dmg
swift test                 # Prüfungen für Export, Schwärzen, OCR, Komprimieren
```

Aufbau des Codes: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Lizenz

MIT, siehe [LICENSE](LICENSE). Flurakio PDF ist ein Projekt von Flurakio (flurakio.de).

---

# Flurakio PDF (English)

A free, open source PDF editor for macOS. Runs fully offline: no cloud, no account, no tracking, no network access. Built only with macOS frameworks (SwiftUI, PDFKit, Vision, AppKit). The user interface is German.

**Features:** page overview with drag-and-drop reordering, rotate and delete pages; merge PDFs and export selected pages; true redaction (redacted pages are rasterised with the boxes burnt in, so the text underneath is removed from the file); draw or import signatures and place them, add text boxes; compression (150/110/75 dpi, pages that would grow stay original); OCR with Apple Vision to make scans searchable. Original files are never modified.

**Install:** download `Flurakio-PDF.dmg` from Releases, drag the app to Applications. Requires macOS 14 or later. The app is ad-hoc signed, not notarised: on first launch allow it under *System Settings → Privacy & Security → Open Anyway*.

**Build:** `./scripts/build_app.sh` (needs Xcode), tests with `swift test`. Architecture: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

**License:** MIT.
