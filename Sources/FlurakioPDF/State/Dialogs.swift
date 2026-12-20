import AppKit
import UniformTypeIdentifiers

/// Standard macOS panels and alerts, in German.
@MainActor
enum Dialogs {

    static func choosePDFs() -> [URL] {
        let panel = NSOpenPanel()
        panel.title = "PDF öffnen"
        panel.prompt = "Öffnen"
        panel.message = "Eine oder mehrere PDF-Dateien auswählen. Sie werden hinten angehängt."
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func chooseImage() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Unterschrift als Bild laden"
        panel.prompt = "Laden"
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .image]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseSaveLocation(suggestedName: String) -> URL? {
        let panel = NSSavePanel()
        panel.title = "PDF exportieren"
        panel.prompt = "Exportieren"
        panel.nameFieldLabel = "Sichern unter:"
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func askPassword(for fileName: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "„\(fileName)“ ist geschützt"
        alert.informativeText = "Bitte das Passwort der PDF-Datei eingeben. Es wird nur im Arbeitsspeicher gehalten und nirgends gespeichert."
        alert.addButton(withTitle: "Öffnen")
        alert.addButton(withTitle: "Abbrechen")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    static func askRemoveBackground() -> Bool? {
        let alert = NSAlert()
        alert.messageText = "Hellen Hintergrund entfernen?"
        alert.informativeText = "Bei einem Foto oder Scan der Unterschrift wird das weiße Papier durchsichtig, damit nur die Tinte auf dem PDF erscheint."
        alert.addButton(withTitle: "Entfernen")
        alert.addButton(withTitle: "Bild so lassen")
        alert.addButton(withTitle: "Abbrechen")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn: return false
        default: return nil
        }
    }
}
