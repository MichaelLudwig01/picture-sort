# PictureSort

*A native macOS 26 app for importing photos from SD cards, with node-based workflows, Liquid Glass and on-device AI (tagging and 1–5 star quality rating). UI in German.*

Eine native macOS-App (SwiftUI, Liquid Glass, macOS 26) für den Foto-Import von der SD-Karte:
Fotos ansehen, RAW/JPEG-Paare erkennen, EXIF lesen und mit einem **Baustein-Workflow** festlegen,
was mit den Dateien passiert.

![Icon](Resources/AppIcon.png)

## Starten

Voraussetzungen: macOS 26 (Tahoe) und Xcode 26 oder neuer. Die Command Line Tools allein reichen
nicht, weil SwiftUI- und FoundationModels-Makros die Compiler-Plugins aus Xcode brauchen.

```bash
git clone https://github.com/MichaelLudwig01/picture-sort.git
cd picture-sort
./build-app.sh --open
```

Das baut `build/PictureSort.app`, gibt ihr ein Icon und startet sie. Zum Behalten einfach nach
`/Programme` ziehen. Beim ersten Start fragt macOS, ob die App auf Wechseldatenträger (die SD-Karte)
und später auf die Fotos-Mediathek zugreifen darf.

Zum Entwickeln: `open Package.swift` öffnet das Projekt in Xcode, dort mit ⌘R starten.
(Der Import in Fotos braucht die gebaute `.app`, weil macOS die Erlaubnis an das App-Bundle knüpft.)

## Was die App kann

**Foto-Ansicht**
- Karten werden automatisch erkannt, sobald sie eingesteckt sind (oder „Ordner öffnen …“).
- Raster mit Vorschaubildern, gruppiert nach Aufnahmetag. RAW + JPEG mit gleichem Namen sind ein Motiv.
- Badges für RAW / JPG / HEIF / Video, Filter (Paare, nur RAW, nur JPEG, Videos, Favoriten), Suche.
- Inspektor mit großer Vorschau, allen Dateien, Kamera, Objektiv, Blende, Zeit, ISO, Brennweite,
  Karte mit GPS-Position und „Alle Metadaten“ (komplette EXIF/TIFF/GPS/MakerNote-Liste).
- ★ Favoriten markieren (einzeln oder ganze Tage) – für den Baustein „Nur Favoriten“.

**Workflow-Editor**
- Bausteine aus der Palette auf die Fläche ziehen, Ausgänge (rechts) mit Eingängen (links) verbinden.
- Ein Ausgang darf zu mehreren Bausteinen führen (so wird RAW doppelt kopiert).
- Filter haben zwei Ausgänge: **Treffer** und **Rest**.
- Klick auf eine Linie oder einen Eingang trennt die Verbindung, ⌫ löscht die Auswahl.
- Hintergrund ziehen = verschieben, Pinch = zoomen, „Einpassen“ zeigt alles.

**Bausteine**

| Gruppe | Bausteine |
|---|---|
| Quelle | SD-Karte |
| Organisieren | Album anlegen (Name + Speicherort, Name wird beim Import abgefragt) |
| Filter | Dateityp, Aufnahmedatum, Kamera, Nur Favoriten, Nur neue Dateien (Import-Verlauf), Mindestens Sterne |
| Bearbeiten | Umbenennen (`{datum}_{nr}` …), Nach Datum sortieren, Metadaten schreiben, KI-Stichwörter, KI-Bewertung |
| Ausgabe | Kopieren, Prüfsumme prüfen (SHA-256), Finder-Tag, In Fotos importieren |
| Abschluss | Sound, Im Finder öffnen, Karte auswerfen (nur wenn alles fehlerfrei war) |

**Mitgelieferte Workflows**
1. **Album · RAW Original + Kopie** – Album benennen → JPEGs in den Albumordner, RAWs in
   `RAW Original` *und* `RAW Kopie` → alles per Prüfsumme prüfen → Sound, Finder öffnen, Karte auswerfen.
2. **Reise-Album · KI + Fotos** – wie oben, plus lokale KI-Stichwörter, KI-Bewertung,
   Ort/Land/Beschreibung (wird beim Import abgefragt) und Import der Fotos ab ★★★ in die
   Fotos-Mediathek als RAW+JPEG-Paar.
3. **Schnell-Backup nach Datum** – nur neue Dateien, Ordner pro Tag, prüfen.
4. **Favoriten exportieren** – nur ★-Motive als JPEG, umbenannt, mit Finder-Tag.

**Import-Dialog**
- Fragt Albumname, Speicherort und (falls im Workflow) Ort/Stichwörter/Beschreibung ab.
- **Probelauf** zeigt vorher genau, welche Ordner mit wie vielen Dateien entstehen – ohne etwas zu kopieren.
- Vor dem echten Import wird geprüft, ob auf der Festplatte genug Platz ist.
- Live-Fortschritt, Protokoll, Zusammenfassung; die Linien im Editor „fließen“, solange der Import läuft.
- „Im Hintergrund weiterlaufen“: mehrere Importe parallel, Übersicht in der Symbolleiste,
  Hinweis + Dock-Badge, wenn einer fertig ist. Die Karte wird erst ausgeworfen, wenn kein anderer
  Import mehr von ihr liest.

## Metadaten & KI

- **Metadaten schreiben**: JPEG/HEIF werden verlustfrei (ohne neu zu komprimieren) mit IPTC/XMP-Feldern
  beschrieben. Für RAW und Videos entsteht eine `.xmp`-Begleitdatei – das RAW selbst bleibt unangetastet.
  Lightroom, Capture One, Bridge und Fotos lesen diese Angaben. Optional wird der eingegebene Ort in
  GPS-Koordinaten umgewandelt (nur für Fotos ohne eigenes GPS, braucht Internet).
- **KI-Stichwörter**: Apples Vision-Framework erkennt das Motiv, das lokale Apple-Intelligence-Modell
  (Foundation Models) formuliert daraus deutsche Stichwörter, eine Beschreibung und eine Kategorie.
  Läuft komplett offline. Ohne Apple Intelligence werden die Vision-Stichwörter verwendet.
- **KI-Bewertung (1–5 ★)**: bewertet jedes Motiv lokal. Apple Vision liefert die Bildwirkung
  (Ästhetik-Score), dazu misst PictureSort die Schärfe (Laplace-Varianz, der schärfste Bildbereich
  zählt – Freistellung wird nicht bestraft), die Belichtung (ausgefressene Lichter, abgesoffene
  Schatten) und erkennt geschlossene Augen. Gewichtung wählbar (Ausgewogen / Schärfe / Bildwirkung).
  Die Sterne landen als `xmp:Rating` in JPEG/HEIF bzw. der `.xmp` – Lightroom, Bridge, Capture One
  und der Finder zeigen sie. 5-Sterne-Fotos werden in Fotos optional als Favorit markiert.
  In der Foto-Ansicht bewertet „Bewerten“ die ganze Karte vorab (Sterne auf den Kacheln,
  Filter „★★★★ und besser“, Details im Inspektor); der Import nutzt diese Werte weiter.
- **Fotos-Mediathek**: Import über PhotoKit, RAW+JPEG als *ein* Foto, optional in ein Album mit dem
  Namen des Albums. Doppelte Kopien (z. B. „RAW Kopie“) werden nur einmal importiert.

## Wo liegt was?

- Workflows: `~/Library/Application Support/PictureSort/workflows.json`
- Import-Verlauf: `~/Library/Application Support/PictureSort/import-history.json`

```
Sources/PictureSort
├── App/        App-Start, AppModel (Zustand), RunSession (Import)
├── Models/     Dateien, Metadaten, Workflow-Graph, Vorlagen
├── Services/   Karten, EXIF, Vorschaubilder, Metadaten schreiben, KI, Fotos, Speicher
├── Engine/     Workflow-Ausführung, Platzhalter
└── Views/      Sidebar, Foto-Browser, Workflow-Editor, Import-Dialog
```

## Lizenz

MIT – siehe [LICENSE](LICENSE).
