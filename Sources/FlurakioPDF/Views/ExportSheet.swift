import AppKit
import FlurakioPDFCore
import PDFKit
import SwiftUI

/// Export, merge, split, compress and OCR all go through this one dialog.
struct ExportSheet: View {
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.dismiss) private var dismiss

    @State private var scope: ExportScope
    @State private var quality: ExportQuality
    @State private var recognizeText: Bool
    @State private var phase: Phase = .options
    @State private var exportTask: Task<Void, Never>?
    @State private var cancelFlag = CancelFlag()

    private enum Phase {
        case options
        case running(done: Int, total: Int)
        case finished(url: URL, report: ExportReport, originalSize: Int?)
        case failed(String)
    }

    init(request: ExportRequest) {
        _scope = State(initialValue: request.scope)
        _quality = State(initialValue: request.quality)
        _recognizeText = State(initialValue: request.recognizeText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("PDF exportieren")
                .font(.title2.weight(.semibold))
            switch phase {
            case .options: optionsView
            case .running(let done, let total): runningView(done: done, total: total)
            case .finished(let url, let report, let originalSize): finishedView(url: url, report: report, originalSize: originalSize)
            case .failed(let message): failedView(message)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            if scope == .selection && workspace.selection.isEmpty { scope = .all }
        }
    }

    // MARK: - Options

    private var optionsView: some View {
        VStack(alignment: .leading, spacing: 18) {
            Form {
                Picker("Seiten", selection: $scope) {
                    Text("Alle Seiten (\(workspace.pages.count))").tag(ExportScope.all)
                    Text("Nur ausgewählte (\(workspace.selection.count))").tag(ExportScope.selection)
                        .disabled(workspace.selection.isEmpty)
                }
                .pickerStyle(.radioGroup)

                Picker("Qualität", selection: $quality) {
                    ForEach(ExportQuality.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(quality.explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if quality.compresses {
                    Text("Seiten, die durch Komprimieren größer würden (zum Beispiel reine Textseiten), bleiben automatisch im Original.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Toggle("Texterkennung (OCR)", isOn: $recognizeText)
                Text("Macht gescannte Seiten ohne Text durchsuchbar und kopierbar. Läuft mit Apple Vision auf diesem Mac und dauert ein paar Sekunden pro Seite.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .formStyle(.columns)

            if redactedCount > 0 {
                Label {
                    Text("\(redactedCount) \(redactedCount == 1 ? "Seite enthält" : "Seiten enthalten") Schwärzungen. Diese Seiten werden als Bild neu geschrieben: Der Text unter den schwarzen Flächen ist danach technisch nicht mehr vorhanden, auch nicht markierbar oder kopierbar.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "checkmark.shield.fill").foregroundStyle(.green)
                }
                .font(.callout)
            }

            Text("Die Originaldateien werden nicht verändert. Es entsteht immer eine neue Datei.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Exportieren …") { startExport() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(items.isEmpty)
            }
        }
    }

    private var items: [PageItem] { workspace.items(for: scope) }

    private var redactedCount: Int { items.filter { !$0.redactions.isEmpty }.count }

    // MARK: - Running

    private func runningView(done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ProgressView(value: Double(done), total: Double(max(total, 1))) {
                Text("Seite \(min(done + 1, total)) von \(total) wird verarbeitet …")
            }
            HStack {
                Spacer()
                Button("Abbrechen") {
                    cancelFlag.cancel()
                    exportTask?.cancel()
                }
            }
        }
    }

    // MARK: - Finished

    private func finishedView(url: URL, report: ExportReport, originalSize: Int?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Gespeichert: \(url.lastPathComponent)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(report.pageCount) Seiten · \(Self.formatSize(report.data.count))")
                if let originalSize, quality.compresses {
                    Text("Originaldateien zusammen: \(Self.formatSize(originalSize))")
                }
                if report.redactedPages > 0 {
                    Text("\(report.redactedPages) Seiten geschwärzt und als Bild neu geschrieben")
                }
                if report.compressedPages > 0 {
                    Text("\(report.compressedPages) Seiten komprimiert")
                }
                if recognizeText {
                    Text("\(report.recognizedPages) Seiten mit Texterkennung durchsuchbar gemacht")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            HStack {
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Öffnen") { NSWorkspace.shared.open(url) }
                Spacer()
                Button("Fertig") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func failedView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            HStack {
                Spacer()
                Button("Zurück") { phase = .options }
                Button("Schließen") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    static func formatSize(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    // MARK: - Export

    private func startExport() {
        let items = self.items
        guard !items.isEmpty,
              let url = Dialogs.chooseSaveLocation(suggestedName: scope == .selection
                ? workspace.suggestedFileName.replacingOccurrences(of: "_bearbeitet", with: "_Auswahl")
                : workspace.suggestedFileName)
        else { return }

        let documents: [UUID: PDFDocument]
        do {
            documents = try workspace.exportDocuments(for: items)
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        let options = ExportOptions(quality: quality, recognizeText: recognizeText)
        let originalSize = workspace.originalFileSize(for: items)
        let flag = CancelFlag()
        cancelFlag = flag
        phase = .running(done: 0, total: items.count)
        let job = ExportJob(documents: documents, items: items, options: options)

        exportTask = Task {
            let result = await job.run(isCancelled: { flag.isCancelled }) { done, total in
                Task { @MainActor in
                    if case .running = phase { phase = .running(done: done, total: total) }
                }
            }
            switch result {
            case .success(let report):
                do {
                    try report.data.write(to: url, options: .atomic)
                    phase = .finished(url: url, report: report, originalSize: originalSize)
                } catch {
                    phase = .failed("Die Datei konnte nicht gespeichert werden: \(error.localizedDescription)")
                }
            case .failure(let error):
                if case ExportError.cancelled = error {
                    phase = .options
                } else {
                    phase = .failed(error.localizedDescription)
                }
            }
        }
    }
}

/// Runs the export off the main thread.
private struct ExportJob: @unchecked Sendable {
    let documents: [UUID: PDFDocument]
    let items: [PageItem]
    let options: ExportOptions

    func run(isCancelled: @escaping @Sendable () -> Bool,
             progress: @escaping @Sendable (Int, Int) -> Void) async -> Result<ExportReport, Error> {
        await Task.detached(priority: .userInitiated) {
            do {
                let exporter = PDFExporter(documents: documents)
                let report = try exporter.export(items, options: options, progress: progress, isCancelled: isCancelled)
                return .success(report)
            } catch {
                return .failure(error)
            }
        }.value
    }
}

/// Thread-safe "stop" switch for a running export.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }
}
