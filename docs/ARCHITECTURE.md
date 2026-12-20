# Architecture

Flurakio PDF is a Swift package with two targets and one test target.

```
Sources/
  FlurakioPDFCore/            PDF logic, no UI – testable on its own
    Model/PageItem.swift        a page in the working document + its edits
    Model/PageGeometry.swift    page / base / display coordinate systems
    Rendering/PageRenderer.swift  draws pages, redactions, overlays
    Rendering/TextBoxLayout.swift Core Text layout for text boxes
    Rendering/ImageCoding.swift   PNG/JPEG, signature clean-up
    Recognition/TextLine.swift    invisible text layer, existing text lines
    Recognition/TextRecognizer.swift  OCR with Vision
    Export/ExportOptions.swift    quality levels, report, errors
    Export/PDFExporter.swift      builds the final PDF
  FlurakioPDF/                 SwiftUI app
    App/                        app entry, menus
    State/                      Workspace (window state, undo), signatures, render cache, dialogs
    Views/                      sidebar, page grid, editor, inspector, signature pad, export sheet
Tests/FlurakioPDFCoreTests/    export, redaction, rotation, OCR, compression
```

## Core ideas

**Non-destructive editing.** Loaded PDFs are never modified. The window works on a list of
`PageItem`s. Each item points to a page of a source document and stores an extra rotation,
redactions and overlays. Undo simply restores an earlier list.

**One coordinate system for the user.** Everything the user draws is stored in *display space*:
points, origin top-left, on the page as it is shown (after the page's own `/Rotate` and our extra
rotation). `PageGeometry` converts to the spaces needed for drawing. When a page is rotated,
`PageItem.rotate` moves redactions and overlays along.

**Three export paths** (`PDFExporter`):

1. *Copy* – untouched page: the original `PDFPage` is copied, so text, links and forms survive.
2. *Vector* – overlays or OCR text added: the page is drawn as vectors into a new page, additions on top.
3. *Raster* – redacted or compressed: the page is rendered to a bitmap with the redactions burnt
   in and written as a JPEG-only page. A redacted page never gets the original text layer back;
   OCR (if enabled) reads the already blackened bitmap, so it cannot restore redacted text.
   For compression, the smaller of raster and original is kept per page.

**Searchable scans.** OCR results and (for compressed pages) the original text lines are written
as invisible text (`CGTextDrawingMode.invisible`), positioned over the visible words.

**Thread safety.** All drawing of the window's documents runs on one serial queue
(`RenderCache`). The exporter opens its own copies of the source files and runs in a detached task.
