import SwiftUI

/// Shown while no PDF is open.
struct DropZoneView: View {
    @EnvironmentObject private var workspace: Workspace

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            Text("PDF-Dateien hierher ziehen")
                .font(.title2.weight(.semibold))
            Text("Eine oder mehrere Dateien. Alles bleibt auf diesem Mac,\nnichts wird ins Internet geschickt.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                workspace.openWithPanel()
            } label: {
                Label("PDF öffnen …", systemImage: "folder")
                    .padding(.horizontal, 8)
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(40)
    }
}
