import AppKit
import FlurakioPDFCore
import PDFKit
import SwiftUI

/// A loaded PDF file. The file on disk is never changed.
final class SourceDocument: Identifiable {
    let id = UUID()
    let url: URL
    let pdf: PDFDocument
    /// Kept in memory only, so the exporter can open its own copy of a protected file.
    let password: String?

    init(url: URL, pdf: PDFDocument, password: String?) {
        self.url = url
        self.pdf = pdf
        self.password = password
    }

    var name: String { url.deletingPathExtension().lastPathComponent }
}

enum ViewMode: String, CaseIterable, Identifiable {
    case overview, editor
    var id: String { rawValue }
    var title: String { self == .overview ? "Übersicht" : "Seite bearbeiten" }
    var symbol: String { self == .overview ? "square.grid.2x2" : "doc.richtext" }
}

enum Tool: String, CaseIterable, Identifiable {
    case select, redact, signature, text
    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Auswählen"
        case .redact: return "Schwärzen"
        case .signature: return "Unterschrift"
        case .text: return "Text"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .redact: return "rectangle.fill"
        case .signature: return "signature"
        case .text: return "textformat"
        }
    }

    var hint: String {
        switch self {
        case .select: return "Klicken zum Auswählen, ziehen zum Verschieben, Ecke unten rechts zum Vergrößern."
        case .redact: return "Rechteck über den Text ziehen, der verschwinden soll."
        case .signature: return "Auf die Stelle klicken, an der die Unterschrift stehen soll."
        case .text: return "Auf die Stelle klicken, an der der Text stehen soll."
        }
    }
}

/// An element on the current page that the user selected.
enum ElementRef: Equatable {
    case redaction(UUID)
    case overlay(UUID)
}

/// The whole working state of the window: loaded files, the page list and what is selected.
@MainActor
final class Workspace: ObservableObject {
    @Published private(set) var sources: [SourceDocument] = []
    @Published var pages: [PageItem] = []
    @Published var selection: Set<UUID> = []
    @Published var currentPageID: UUID?
    @Published var mode: ViewMode = .overview
    @Published var tool: Tool = .select
    @Published var selectedElement: ElementRef?
    @Published var errorMessage: String?
    @Published var exportRequest: ExportRequest?
    @Published var showSignaturePad = false

    /// The window's undo manager (set by the content view).
    weak var undoManager: UndoManager?

    /// Snapshot taken when a mouse drag starts, turned into one undo step when it ends.
    private var interactionSnapshot: [PageItem]?
    /// Page being dragged in the overview.
    var draggingPageID: UUID?
    private var dragSnapshot: [PageItem]?

    // MARK: - Lookups

    func source(_ id: UUID) -> SourceDocument? { sources.first { $0.id == id } }

    func page(for item: PageItem) -> PDFPage? {
        source(item.sourceID)?.pdf.page(at: item.pageIndex)
    }

    func geometry(for item: PageItem) -> PageGeometry? {
        page(for: item).map { PageGeometry(page: $0, extraRotation: item.extraRotation) }
    }

    func index(of id: UUID) -> Int? { pages.firstIndex { $0.id == id } }

    var currentIndex: Int? { currentPageID.flatMap(index(of:)) }

    var currentItem: PageItem? { currentIndex.map { pages[$0] } }

    /// Selected pages in document order.
    var selectedPages: [PageItem] { pages.filter { selection.contains($0.id) } }

    /// Pages a page command works on: the selection, otherwise the page in the editor.
    var targetPageIDs: [UUID] {
        if !selection.isEmpty { return pages.filter { selection.contains($0.id) }.map(\.id) }
        if mode == .editor, let id = currentPageID { return [id] }
        return []
    }

    var redactedPageCount: Int { pages.filter { !$0.redactions.isEmpty }.count }

    // MARK: - Opening files

    func open(urls: [URL]) {
        var failed: [String] = []
        for url in urls where url.pathExtension.lowercased() == "pdf" {
            guard let pdf = PDFDocument(url: url) else {
                failed.append(url.lastPathComponent)
                continue
            }
            var password: String?
            if pdf.isLocked {
                guard let entered = Dialogs.askPassword(for: url.lastPathComponent),
                      pdf.unlock(withPassword: entered)
                else {
                    failed.append(url.lastPathComponent + " (Passwort fehlt oder ist falsch)")
                    continue
                }
                password = entered
            }
            add(SourceDocument(url: url, pdf: pdf, password: password))
        }
        let others = urls.filter { $0.pathExtension.lowercased() != "pdf" }
        failed += others.map { $0.lastPathComponent + " (kein PDF)" }
        if !failed.isEmpty {
            errorMessage = "Nicht geöffnet:\n" + failed.joined(separator: "\n")
        }
    }

    func openWithPanel() {
        open(urls: Dialogs.choosePDFs())
    }

    private func add(_ source: SourceDocument) {
        let before = pages
        sources.append(source)
        let newPages = (0..<source.pdf.pageCount).map { PageItem(sourceID: source.id, pageIndex: $0) }
        pages.append(contentsOf: newPages)
        if currentPageID == nil { currentPageID = newPages.first?.id }
        registerUndo(before, name: "PDF hinzufügen")
    }

    /// Removes a file and all of its pages.
    func removeSource(_ id: UUID) {
        pages.removeAll { $0.sourceID == id }
        sources.removeAll { $0.id == id }
        cleanUpSelection()
        // Removing a file cannot be undone (its document is gone), so clear the history.
        undoManager?.removeAllActions(withTarget: self)
    }

    func closeAll() {
        sources = []
        pages = []
        selection = []
        currentPageID = nil
        selectedElement = nil
        mode = .overview
        undoManager?.removeAllActions(withTarget: self)
    }

    // MARK: - Undo

    private func registerUndo(_ old: [PageItem], name: String) {
        guard old != pages, let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { workspace in
            let current = workspace.pages
            workspace.pages = old
            workspace.cleanUpSelection()
            workspace.registerUndo(current, name: name)
        }
        undoManager.setActionName(name)
    }

    private func change(_ name: String, _ body: (inout [PageItem]) -> Void) {
        let old = pages
        body(&pages)
        registerUndo(old, name: name)
        cleanUpSelection()
    }

    /// Removes ids from the selection that no longer exist.
    private func cleanUpSelection() {
        let ids = Set(pages.map(\.id))
        selection.formIntersection(ids)
        if let current = currentPageID, !ids.contains(current) {
            currentPageID = pages.first?.id
        }
        if currentPageID == nil { currentPageID = pages.first?.id }
        if let element = selectedElement, !elementExists(element) { selectedElement = nil }
        if pages.isEmpty { mode = .overview }
    }

    private func elementExists(_ element: ElementRef) -> Bool {
        guard let item = currentItem else { return false }
        switch element {
        case .redaction(let id): return item.redactions.contains { $0.id == id }
        case .overlay(let id): return item.overlays.contains { $0.id == id }
        }
    }

    // MARK: - Page commands

    func rotate(clockwise: Bool) {
        let ids = Set(targetPageIDs)
        guard !ids.isEmpty else { return }
        change(clockwise ? "Nach rechts drehen" : "Nach links drehen") { pages in
            for index in pages.indices where ids.contains(pages[index].id) {
                guard let geometry = geometry(for: pages[index]) else { continue }
                pages[index].rotate(clockwise: clockwise, displaySize: geometry.displaySize)
            }
        }
    }

    func deletePages() {
        let ids = Set(targetPageIDs)
        guard !ids.isEmpty else { return }
        let nextCurrent = nextPageID(afterRemoving: ids)
        change(ids.count == 1 ? "Seite löschen" : "Seiten löschen") { pages in
            pages.removeAll { ids.contains($0.id) }
        }
        selection = []
        currentPageID = nextCurrent ?? pages.first?.id
        if pages.isEmpty { mode = .overview }
    }

    private func nextPageID(afterRemoving ids: Set<UUID>) -> UUID? {
        guard let current = currentIndex else { return nil }
        return pages[current...].first { !ids.contains($0.id) }?.id
            ?? pages[..<current].last { !ids.contains($0.id) }?.id
    }

    func selectAllPages() { selection = Set(pages.map(\.id)) }

    /// Handles a click on a thumbnail, with ⌘ (toggle) and ⇧ (range) like the Finder.
    func click(page id: UUID, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else if modifiers.contains(.shift), let anchor = currentIndex, let target = index(of: id) {
            let range = min(anchor, target)...max(anchor, target)
            selection = Set(pages[range].map(\.id))
        } else {
            selection = [id]
        }
        currentPageID = id
    }

    func openInEditor(_ id: UUID) {
        currentPageID = id
        selectedElement = nil
        mode = .editor
    }

    func goToPage(offset: Int) {
        guard let index = currentIndex else { return }
        let target = min(max(0, index + offset), pages.count - 1)
        currentPageID = pages[target].id
        selectedElement = nil
    }

    // MARK: - Reordering in the overview

    func beginDrag(_ id: UUID) {
        finishDrag()
        draggingPageID = id
        dragSnapshot = pages
    }

    /// Moves the dragged page to the position of `target` while the mouse moves.
    func dragMove(over target: UUID) {
        guard let dragged = draggingPageID, dragged != target,
              let from = index(of: dragged), let to = index(of: target)
        else { return }
        pages.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
    }

    func finishDrag() {
        if let snapshot = dragSnapshot { registerUndo(snapshot, name: "Seiten umsortieren") }
        dragSnapshot = nil
        draggingPageID = nil
    }

    /// Moves the selected pages one step (used by the menu, without mouse).
    func moveSelection(by step: Int) {
        let ids = targetPageIDs
        guard !ids.isEmpty else { return }
        change("Seiten verschieben") { pages in
            let indices = pages.indices.filter { ids.contains(pages[$0].id) }
            if step < 0, let first = indices.first, first > 0 {
                pages.move(fromOffsets: IndexSet(indices), toOffset: first - 1)
            } else if step > 0, let last = indices.last, last < pages.count - 1 {
                pages.move(fromOffsets: IndexSet(indices), toOffset: last + 2)
            }
        }
    }

    // MARK: - Editing elements on the current page

    private func updateCurrent(_ name: String?, _ body: (inout PageItem) -> Void) {
        guard let index = currentIndex else { return }
        if let name {
            change(name) { pages in body(&pages[index]) }
        } else {
            body(&pages[index])
        }
    }

    func addRedaction(_ rect: CGRect) {
        let redaction = Redaction(rect: rect)
        updateCurrent("Schwärzung hinzufügen") { $0.redactions.append(redaction) }
        selectedElement = .redaction(redaction.id)
    }

    func addSignature(pngData: Data, imageSize: CGSize, centredAt point: CGPoint) {
        guard let item = currentItem, let geometry = geometry(for: item) else { return }
        let width = min(180, geometry.displaySize.width * 0.4)
        let height = width * imageSize.height / max(imageSize.width, 1)
        let rect = clamp(CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height),
                         to: geometry.displayBounds)
        let overlay = Overlay(rect: rect, content: .signature(pngData: pngData))
        updateCurrent("Unterschrift einfügen") { $0.overlays.append(overlay) }
        selectedElement = .overlay(overlay.id)
    }

    func addText(at point: CGPoint) {
        guard let item = currentItem, let geometry = geometry(for: item) else { return }
        let style = TextStyle(text: "Text", fontSize: 14, color: .black)
        let size = TextBoxLayout.fittingSize(for: style)
        let rect = clamp(CGRect(origin: CGPoint(x: point.x, y: point.y - size.height / 2), size: size),
                         to: geometry.displayBounds)
        let overlay = Overlay(rect: rect, content: .text(style))
        updateCurrent("Text einfügen") { $0.overlays.append(overlay) }
        selectedElement = .overlay(overlay.id)
    }

    func rect(of element: ElementRef) -> CGRect? {
        guard let item = currentItem else { return nil }
        switch element {
        case .redaction(let id): return item.redactions.first { $0.id == id }?.rect
        case .overlay(let id): return item.overlays.first { $0.id == id }?.rect
        }
    }

    /// Live update while dragging; becomes one undo step in `endInteraction`.
    func setRect(_ rect: CGRect, of element: ElementRef) {
        updateCurrent(nil) { item in
            switch element {
            case .redaction(let id):
                if let i = item.redactions.firstIndex(where: { $0.id == id }) { item.redactions[i].rect = rect }
            case .overlay(let id):
                if let i = item.overlays.firstIndex(where: { $0.id == id }) { item.overlays[i].rect = rect }
            }
        }
    }

    func beginInteraction() { interactionSnapshot = pages }

    func endInteraction(name: String) {
        if let snapshot = interactionSnapshot { registerUndo(snapshot, name: name) }
        interactionSnapshot = nil
    }

    func deleteSelectedElement() {
        guard let element = selectedElement else { return }
        updateCurrent("Element löschen") { item in
            switch element {
            case .redaction(let id): item.redactions.removeAll { $0.id == id }
            case .overlay(let id): item.overlays.removeAll { $0.id == id }
            }
        }
        selectedElement = nil
    }

    /// ⌫ in the window: deletes the selected element in the editor, otherwise the pages.
    func deleteSelection() {
        if mode == .editor, selectedElement != nil {
            deleteSelectedElement()
        } else {
            deletePages()
        }
    }

    func removeAllRedactions() {
        updateCurrent("Schwärzungen entfernen") { $0.redactions.removeAll() }
        if case .redaction = selectedElement { selectedElement = nil }
    }

    var selectedOverlay: Overlay? {
        guard case .overlay(let id) = selectedElement else { return nil }
        return currentItem?.overlays.first { $0.id == id }
    }

    /// Changes the text box style and resizes the box to fit (top-left corner stays put).
    func updateTextStyle(_ style: TextStyle, registerUndo: Bool) {
        guard case .overlay(let id) = selectedElement else { return }
        updateCurrent(registerUndo ? "Text ändern" : nil) { item in
            guard let i = item.overlays.firstIndex(where: { $0.id == id }) else { return }
            item.overlays[i].content = .text(style)
            item.overlays[i].rect.size = TextBoxLayout.fittingSize(for: style)
        }
    }

    func clamp(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        var r = rect
        r.size.width = min(r.width, bounds.width)
        r.size.height = min(r.height, bounds.height)
        r.origin.x = min(max(bounds.minX, r.minX), bounds.maxX - r.width)
        r.origin.y = min(max(bounds.minY, r.minY), bounds.maxY - r.height)
        return r
    }

    // MARK: - Export

    func requestExport(scope: ExportScope, recognizeText: Bool = false, quality: ExportQuality = .original) {
        guard !pages.isEmpty else { return }
        exportRequest = ExportRequest(scope: scope, recognizeText: recognizeText, quality: quality)
    }

    /// Items for the export in document order.
    func items(for scope: ExportScope) -> [PageItem] {
        switch scope {
        case .all: return pages
        case .selection: return pages.filter { selection.contains($0.id) }
        }
    }

    /// Fresh copies of the source documents for a background export, so the export
    /// never touches the documents that the window is drawing at the same time.
    func exportDocuments(for items: [PageItem]) throws -> [UUID: PDFDocument] {
        var result: [UUID: PDFDocument] = [:]
        for id in Set(items.map(\.sourceID)) {
            guard let source = source(id) else { continue }
            let copy = PDFDocument(url: source.url) ?? source.pdf.dataRepresentation().flatMap(PDFDocument.init(data:))
            guard let copy else {
                throw NSError(domain: "FlurakioPDF", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "„\(source.url.lastPathComponent)“ kann nicht mehr gelesen werden."])
            }
            if copy.isLocked, let password = source.password { copy.unlock(withPassword: password) }
            result[id] = copy
        }
        return result
    }

    var suggestedFileName: String {
        let base = sources.first?.name ?? "Dokument"
        return sources.count > 1 ? "\(base)_zusammengefuegt.pdf" : "\(base)_bearbeitet.pdf"
    }

    /// Size of the files that are part of the export, to compare with the result.
    func originalFileSize(for items: [PageItem]) -> Int? {
        let ids = Set(items.map(\.sourceID))
        let sizes = sources.filter { ids.contains($0.id) }.compactMap {
            (try? $0.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        }
        return sizes.count == ids.count ? sizes.reduce(0, +) : nil
    }
}

enum ExportScope: String, CaseIterable, Identifiable {
    case all, selection
    var id: String { rawValue }
    var title: String { self == .all ? "Alle Seiten" : "Nur ausgewählte Seiten" }
}

struct ExportRequest: Identifiable {
    let id = UUID()
    var scope: ExportScope
    var recognizeText: Bool
    var quality: ExportQuality
}
