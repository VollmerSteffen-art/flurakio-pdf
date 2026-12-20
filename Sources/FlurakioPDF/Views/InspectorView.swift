import AppKit
import FlurakioPDFCore
import PDFKit
import SwiftUI

/// Right column: properties of the document, the page and the selected element,
/// plus the saved signatures.
struct InspectorView: View {
    @EnvironmentObject private var workspace: Workspace

    var body: some View {
        Form {
            if workspace.pages.isEmpty {
                Section {
                    Text("Noch kein PDF geöffnet.")
                        .foregroundStyle(.secondary)
                }
            } else {
                documentSection
                if let item = pageForDetails {
                    PageSection(item: item)
                }
                if workspace.mode == .editor {
                    ElementSection()
                }
            }
            SignatureSection()
            privacySection
        }
        .formStyle(.grouped)
    }

    /// In the editor the current page; in the overview the single selected page.
    private var pageForDetails: PageItem? {
        if workspace.mode == .editor { return workspace.currentItem }
        if workspace.selection.count == 1, let id = workspace.selection.first,
           let index = workspace.index(of: id) {
            return workspace.pages[index]
        }
        return nil
    }

    private var documentSection: some View {
        Section("Dokument") {
            LabeledContent("Seiten", value: "\(workspace.pages.count)")
            LabeledContent("Dateien", value: "\(workspace.sources.count)")
            if workspace.selection.count > 0 {
                LabeledContent("Ausgewählt", value: "\(workspace.selection.count)")
            }
            if workspace.redactedPageCount > 0 {
                LabeledContent("Mit Schwärzung", value: workspace.redactedPageCount == 1 ? "1 Seite" : "\(workspace.redactedPageCount) Seiten")
            }
        }
    }

    private var privacySection: some View {
        Section("Datenschutz") {
            Label("Alles bleibt auf diesem Mac. Keine Cloud, kein Tracking, keine Verbindung ins Internet.",
                  systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

private struct PageSection: View {
    @EnvironmentObject private var workspace: Workspace
    let item: PageItem

    var body: some View {
        Section("Seite") {
            if let index = workspace.index(of: item.id) {
                LabeledContent("Position", value: "\(index + 1) von \(workspace.pages.count)")
            }
            if let source = workspace.source(item.sourceID) {
                LabeledContent("Aus Datei") {
                    Text("\(source.name), S. \(item.pageIndex + 1)")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if let geometry = workspace.geometry(for: item) {
                LabeledContent("Größe", value: sizeText(geometry.displaySize))
            }
            if item.extraRotation != 0 {
                LabeledContent("Gedreht", value: "\(item.extraRotation)°")
            }
            if let page = workspace.page(for: item) {
                LabeledContent("Textebene", value: PageTextLayer.hasText(page)
                               ? "vorhanden" : "keine (gescannt?)")
            }
            LabeledContent("Schwärzungen", value: "\(item.redactions.count)")
            if !item.redactions.isEmpty {
                Text("Beim Export wird diese Seite als Bild neu geschrieben. Der Text unter den schwarzen Flächen ist danach nicht mehr in der Datei.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if workspace.mode == .editor {
                    Button("Schwärzungen entfernen", role: .destructive) {
                        workspace.removeAllRedactions()
                    }
                }
            }
        }
    }

    private func sizeText(_ size: CGSize) -> String {
        let mm = { (points: CGFloat) in Int((points / 72 * 25.4).rounded()) }
        let name: String
        switch (mm(min(size.width, size.height)), mm(max(size.width, size.height))) {
        case (209...211, 296...298): name = " (A4)"
        case (147...149, 209...211): name = " (A5)"
        case (296...298, 419...421): name = " (A3)"
        case (215...216, 279...280): name = " (Letter)"
        default: name = ""
        }
        return "\(mm(size.width)) × \(mm(size.height)) mm\(name)"
    }
}

/// Properties of the selected redaction, signature or text box.
private struct ElementSection: View {
    @EnvironmentObject private var workspace: Workspace

    var body: some View {
        Section("Auswahl") {
            switch workspace.selectedElement {
            case .none:
                Text("Nichts ausgewählt. Mit dem Werkzeug „Auswählen“ auf eine Schwärzung, Unterschrift oder ein Textfeld klicken.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .redaction:
                Label("Schwärzung", systemImage: "rectangle.fill")
                deleteButton
            case .overlay:
                if let overlay = workspace.selectedOverlay {
                    switch overlay.content {
                    case .signature:
                        Label("Unterschrift", systemImage: "signature")
                        Text("Zum Vergrößern die Ecke unten rechts ziehen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    case .text(let style):
                        TextOverlayEditor(style: style).id(overlay.id)
                    }
                }
                deleteButton
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            workspace.deleteSelectedElement()
        } label: {
            Label("Entfernen", systemImage: "trash")
        }
    }
}

private struct TextOverlayEditor: View {
    @EnvironmentObject private var workspace: Workspace
    let style: TextStyle
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Text", text: $draft, axis: .vertical)
            .lineLimit(1...8)
            .focused($focused)
            .onAppear { draft = style.text }
            .onChange(of: style.text) { _, new in if new != draft { draft = new } }
            .onChange(of: draft) { _, new in
                var updated = style
                updated.text = new
                workspace.updateTextStyle(updated, registerUndo: false)
            }
        Stepper(value: Binding(
            get: { style.fontSize },
            set: { size in
                var updated = style
                updated.fontSize = size
                workspace.updateTextStyle(updated, registerUndo: true)
            }
        ), in: 6...96, step: 1) {
            LabeledContent("Schriftgröße", value: "\(Int(style.fontSize)) pt")
        }
        ColorPicker("Farbe", selection: Binding(
            get: { Color(cgColor: style.color.cgColor) },
            set: { color in
                guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                var updated = style
                updated.color = RGBAColor(red: rgb.redComponent, green: rgb.greenComponent,
                                          blue: rgb.blueComponent, alpha: rgb.alphaComponent)
                workspace.updateTextStyle(updated, registerUndo: true)
            }
        ), supportsOpacity: false)
    }
}

/// Saved signatures: choose, draw new, load from a picture, delete.
private struct SignatureSection: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var signatures: SignatureStore

    var body: some View {
        Section("Unterschriften") {
            if signatures.signatures.isEmpty {
                Text("Noch keine Unterschrift gespeichert.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(signatures.signatures) { signature in
                        SignatureTile(signature: signature,
                                      isActive: signature.id == signatures.active?.id)
                    }
                }
                Text("Ausgewählte Unterschrift mit dem Werkzeug „Unterschrift“ auf die Seite klicken.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                workspace.showSignaturePad = true
            } label: {
                Label("Neue Unterschrift zeichnen …", systemImage: "pencil.and.scribble")
            }
            Button {
                importImage()
            } label: {
                Label("Unterschrift als Bild laden …", systemImage: "photo")
            }
        }
    }

    private func importImage() {
        guard let url = Dialogs.chooseImage(), let removeBackground = Dialogs.askRemoveBackground() else { return }
        do {
            try signatures.importImage(from: url, removeBackground: removeBackground)
        } catch {
            workspace.errorMessage = error.localizedDescription
        }
    }
}

private struct SignatureTile: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var signatures: SignatureStore
    let signature: SignatureStore.Signature
    let isActive: Bool

    var body: some View {
        Image(nsImage: signature.image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(height: 44)
            .frame(maxWidth: .infinity)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isActive ? Color.accentColor : Color.gray.opacity(0.3), lineWidth: isActive ? 2.5 : 1)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                signatures.activeID = signature.id
                if !workspace.pages.isEmpty {
                    workspace.tool = .signature
                    workspace.mode = .editor
                }
            }
            .contextMenu {
                Button("Unterschrift löschen", role: .destructive) { signatures.delete(signature) }
            }
            .help("Klicken zum Verwenden, Rechtsklick zum Löschen")
    }
}
