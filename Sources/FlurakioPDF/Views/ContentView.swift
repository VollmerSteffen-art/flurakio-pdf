import SwiftUI
import UniformTypeIdentifiers

/// Window layout: tools on the left, document in the middle, properties on the right.
struct ContentView: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var signatures: SignatureStore
    @Environment(\.undoManager) private var undoManager
    @State private var showInspector = true
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 300)
        } detail: {
            ZStack {
                if workspace.pages.isEmpty {
                    DropZoneView()
                } else if workspace.mode == .overview {
                    PageGridView()
                } else {
                    PageEditorView()
                }
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: openDroppedFiles)
            // Kept apart from the export sheet: two sheets on one view do not work reliably.
            .sheet(isPresented: $workspace.showSignaturePad) {
                SignaturePadView()
                    .environmentObject(workspace)
                    .environmentObject(signatures)
            }
        }
        .inspector(isPresented: $showInspector) {
            InspectorView()
                .inspectorColumnWidth(min: 250, ideal: 280, max: 360)
        }
        .toolbar { toolbarContent }
        .toolbarRole(.editor)
        .modifier(HideToolbarTitle())
        .navigationTitle(windowTitle)
        .onAppear { workspace.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in workspace.undoManager = manager }
        .sheet(item: $workspace.exportRequest) { request in
            ExportSheet(request: request)
                .environmentObject(workspace)
        }
        .alert("Hinweis", isPresented: Binding(
            get: { workspace.errorMessage != nil },
            set: { if !$0 { workspace.errorMessage = nil } }
        )) {
            Button("OK") { workspace.errorMessage = nil }
        } message: {
            Text(workspace.errorMessage ?? "")
        }
    }

    private var windowTitle: String {
        switch workspace.sources.count {
        case 0: return "Flurakio PDF"
        case 1: return workspace.sources[0].url.lastPathComponent
        default: return "\(workspace.sources.count) Dateien · \(workspace.pages.count) Seiten"
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { workspace.openWithPanel() } label: {
                Label("Öffnen", systemImage: "folder")
                    .labelStyle(.titleAndIcon)
            }
            .help("PDF-Dateien öffnen oder anhängen (⌘O)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { workspace.rotate(clockwise: false) } label: {
                Label("Links drehen", systemImage: "rotate.left")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(workspace.targetPageIDs.isEmpty)
            .help("Ausgewählte Seiten um 90° nach links drehen (⌘L)")
            Button { workspace.rotate(clockwise: true) } label: {
                Label("Rechts drehen", systemImage: "rotate.right")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(workspace.targetPageIDs.isEmpty)
            .help("Ausgewählte Seiten um 90° nach rechts drehen (⌘R)")
            Button(role: .destructive) { workspace.deletePages() } label: {
                Label("Löschen", systemImage: "trash")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(workspace.targetPageIDs.isEmpty)
            .help("Ausgewählte Seiten aus dem Dokument entfernen (⌘⌫). Die Originaldatei bleibt unverändert.")
            Button { workspace.requestExport(scope: .all) } label: {
                Label("Exportieren", systemImage: "square.and.arrow.up")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(workspace.pages.isEmpty)
            .help("Neues PDF speichern (⌘E)")
            Button { showInspector.toggle() } label: {
                Label("Eigenschaften", systemImage: "sidebar.right")
                    .labelStyle(.titleAndIcon)
            }
            .help("Eigenschaften ein- oder ausblenden")
        }
    }

    private func openDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        Task {
            var urls: [URL] = []
            for provider in fileProviders {
                if let url = await provider.loadFileURL() { urls.append(url) }
            }
            await MainActor.run { workspace.open(urls: urls) }
        }
        return true
    }
}

extension NSItemProvider {
    func loadFileURL() async -> URL? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }
}

/// Leaves more room for the labelled toolbar buttons (macOS 15 and newer).
private struct HideToolbarTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}
