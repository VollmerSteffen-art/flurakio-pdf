import SwiftUI

/// The menu bar. Shortcuts with ⌘ only, so typing in text fields is never disturbed.
struct AppCommands: Commands {
    @ObservedObject var workspace: Workspace

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("PDF öffnen …") { workspace.openWithPanel() }
                .keyboardShortcut("o")
            Button("Alle Dateien schließen") { workspace.closeAll() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(workspace.pages.isEmpty)
        }

        CommandGroup(replacing: .saveItem) {
            Button("Exportieren …") { workspace.requestExport(scope: .all) }
                .keyboardShortcut("e")
                .disabled(workspace.pages.isEmpty)
            Button("Ausgewählte Seiten als neues PDF …") { workspace.requestExport(scope: .selection) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(workspace.selection.isEmpty)
            Button("Durchsuchbar machen (Texterkennung) …") {
                workspace.requestExport(scope: .all, recognizeText: true)
            }
            .disabled(workspace.pages.isEmpty)
        }

        CommandMenu("Seiten") {
            Button("Nach links drehen") { workspace.rotate(clockwise: false) }
                .keyboardShortcut("l")
                .disabled(workspace.targetPageIDs.isEmpty)
            Button("Nach rechts drehen") { workspace.rotate(clockwise: true) }
                .keyboardShortcut("r")
                .disabled(workspace.targetPageIDs.isEmpty)
            Divider()
            Button("Nach vorne verschieben") { workspace.moveSelection(by: -1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(workspace.targetPageIDs.isEmpty)
            Button("Nach hinten verschieben") { workspace.moveSelection(by: 1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(workspace.targetPageIDs.isEmpty)
            Divider()
            Button("Alle Seiten auswählen") { workspace.selectAllPages() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(workspace.pages.isEmpty)
            Button("Auswahl löschen") { workspace.deleteSelection() }
                .keyboardShortcut(.delete)
                .disabled(workspace.targetPageIDs.isEmpty && workspace.selectedElement == nil)
            Divider()
            Button("Vorherige Seite") { workspace.goToPage(offset: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(workspace.pages.isEmpty)
            Button("Nächste Seite") { workspace.goToPage(offset: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(workspace.pages.isEmpty)
        }

        CommandMenu("Werkzeuge") {
            Button("Übersicht") { workspace.mode = .overview }
                .keyboardShortcut("0")
            ForEach(Array(Tool.allCases.enumerated()), id: \.element) { index, tool in
                Button(tool.title) {
                    workspace.tool = tool
                    if workspace.currentPageID != nil { workspace.mode = .editor }
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                .disabled(workspace.pages.isEmpty)
            }
        }
    }
}
