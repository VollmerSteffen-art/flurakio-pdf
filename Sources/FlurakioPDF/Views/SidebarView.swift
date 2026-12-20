import SwiftUI

/// Left column: view, tools, page commands and the list of loaded files.
struct SidebarView: View {
    @EnvironmentObject private var workspace: Workspace

    var body: some View {
        List {
            Section("Ansicht") {
                ForEach(ViewMode.allCases) { mode in
                    SidebarRow(title: mode.title, symbol: mode.symbol,
                               isActive: workspace.mode == mode) {
                        workspace.mode = mode
                    }
                    .disabled(workspace.pages.isEmpty)
                }
            }

            Section("Werkzeuge") {
                ForEach(Tool.allCases) { tool in
                    SidebarRow(title: tool.title, symbol: tool.symbol,
                               isActive: workspace.mode == .editor && workspace.tool == tool) {
                        workspace.tool = tool
                        workspace.mode = .editor
                    }
                    .disabled(workspace.pages.isEmpty)
                }
            }

            Section("Seiten") {
                SidebarRow(title: "Nach links drehen", symbol: "rotate.left") { workspace.rotate(clockwise: false) }
                    .disabled(workspace.targetPageIDs.isEmpty)
                SidebarRow(title: "Nach rechts drehen", symbol: "rotate.right") { workspace.rotate(clockwise: true) }
                    .disabled(workspace.targetPageIDs.isEmpty)
                SidebarRow(title: "Löschen", symbol: "trash") { workspace.deletePages() }
                    .disabled(workspace.targetPageIDs.isEmpty)
                SidebarRow(title: "Auswahl als neues PDF", symbol: "doc.on.doc") {
                    workspace.requestExport(scope: .selection)
                }
                .disabled(workspace.selection.isEmpty)
            }

            Section("Dokument") {
                SidebarRow(title: "Exportieren / Zusammenfügen", symbol: "square.and.arrow.up") {
                    workspace.requestExport(scope: .all)
                }
                .disabled(workspace.pages.isEmpty)
                SidebarRow(title: "Komprimieren", symbol: "arrow.down.right.and.arrow.up.left") {
                    workspace.requestExport(scope: .all, quality: .medium)
                }
                .disabled(workspace.pages.isEmpty)
                SidebarRow(title: "Durchsuchbar machen (OCR)", symbol: "text.viewfinder") {
                    workspace.requestExport(scope: .all, recognizeText: true)
                }
                .disabled(workspace.pages.isEmpty)
            }

            Section("Dateien") {
                ForEach(workspace.sources) { source in
                    SourceRow(source: source)
                }
                SidebarRow(title: "PDF hinzufügen …", symbol: "plus") { workspace.openWithPanel() }
            }
        }
        .listStyle(.sidebar)
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    var isActive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? Color.accentColor.opacity(0.18) : .clear)
        )
        .foregroundStyle(isActive ? Color.accentColor : Color.primary)
    }
}

private struct SourceRow: View {
    @EnvironmentObject private var workspace: Workspace
    let source: SourceDocument

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.fill")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(source.url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(pageCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button {
                workspace.removeSource(source.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Datei mit allen ihren Seiten entfernen")
        }
        .help(source.url.path)
    }

    private var pageCountText: String {
        let used = workspace.pages.filter { $0.sourceID == source.id }.count
        let total = source.pdf.pageCount
        return used == total ? "\(total) Seiten" : "\(used) von \(total) Seiten"
    }
}
