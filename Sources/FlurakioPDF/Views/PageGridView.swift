import AppKit
import FlurakioPDFCore
import SwiftUI
import UniformTypeIdentifiers

/// All pages as thumbnails. Click selects (⌘ and ⇧ like the Finder), double click opens
/// the page in the editor, dragging a page changes the order.
struct PageGridView: View {
    @EnvironmentObject private var workspace: Workspace
    @AppStorage("thumbnailSize") private var thumbnailSize: Double = 170

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: thumbnailSize, maximum: thumbnailSize + 60), spacing: 22)],
                    spacing: 26
                ) {
                    ForEach(Array(workspace.pages.enumerated()), id: \.element.id) { index, item in
                        PageThumbnailCell(item: item, number: index + 1, width: thumbnailSize,
                                          isSelected: workspace.selection.contains(item.id))
                            .onTapGesture(count: 2) { workspace.openInEditor(item.id) }
                            .simultaneousGesture(TapGesture().onEnded {
                                workspace.click(page: item.id, modifiers: NSEvent.modifierFlags)
                            })
                            .onDrag {
                                workspace.beginDrag(item.id)
                                return NSItemProvider(object: item.id.uuidString as NSString)
                            }
                            .onDrop(of: [.text], delegate: PageDropDelegate(target: item.id, workspace: workspace))
                            .contextMenu { contextMenu(for: item) }
                    }
                }
                .padding(24)
                .animation(.easeInOut(duration: 0.18), value: workspace.pages.map(\.id))
            }
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { workspace.selection = [] }
            )
            footer
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(selectionText)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Image(systemName: "photo").imageScale(.small).foregroundStyle(.secondary)
            Slider(value: $thumbnailSize, in: 110...320)
                .frame(width: 140)
                .help("Größe der Vorschaubilder")
            Image(systemName: "photo").imageScale(.large).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var selectionText: String {
        let total = workspace.pages.count
        let selected = workspace.selection.count
        let pages = total == 1 ? "1 Seite" : "\(total) Seiten"
        return selected == 0
            ? "\(pages) · Ziehen zum Umsortieren, Doppelklick zum Bearbeiten"
            : "\(selected) von \(pages) ausgewählt"
    }

    @ViewBuilder
    private func contextMenu(for item: PageItem) -> some View {
        Button("Bearbeiten") { workspace.openInEditor(item.id) }
        Divider()
        Button("Nach links drehen") { ensureSelected(item); workspace.rotate(clockwise: false) }
        Button("Nach rechts drehen") { ensureSelected(item); workspace.rotate(clockwise: true) }
        Divider()
        Button("Als neues PDF exportieren …") { ensureSelected(item); workspace.requestExport(scope: .selection) }
        Divider()
        Button("Löschen", role: .destructive) { ensureSelected(item); workspace.deletePages() }
    }

    /// A right click on a page that is not selected acts on that page only.
    private func ensureSelected(_ item: PageItem) {
        if !workspace.selection.contains(item.id) {
            workspace.selection = [item.id]
            workspace.currentPageID = item.id
        }
    }
}

private struct PageDropDelegate: DropDelegate {
    let target: UUID
    let workspace: Workspace

    func validateDrop(info: DropInfo) -> Bool { workspace.draggingPageID != nil }

    func dropEntered(info: DropInfo) {
        workspace.dragMove(over: target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        workspace.finishDrag()
        return true
    }
}

/// One thumbnail with page number and file name.
struct PageThumbnailCell: View {
    @EnvironmentObject private var workspace: Workspace
    let item: PageItem
    let number: Int
    let width: Double
    let isSelected: Bool
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .background(Color.white)
                        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                } else {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white)
                        .aspectRatio(aspectRatio, contentMode: .fit)
                        .overlay(ProgressView().controlSize(.small))
                }
            }
            .frame(width: width, height: width * 1.3)
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.2) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
            )
            .overlay(alignment: .topTrailing) { badges }

            VStack(spacing: 1) {
                Text("Seite \(number)")
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                Text(sourceName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(width: width)
        }
        .contentShape(Rectangle())
        .task(id: renderKey) { await render() }
    }

    @ViewBuilder
    private var badges: some View {
        HStack(spacing: 4) {
            if !item.redactions.isEmpty {
                badge("rectangle.fill", help: "Enthält Schwärzungen")
            }
            if !item.overlays.isEmpty {
                badge("signature", help: "Enthält Unterschrift oder Text")
            }
        }
        .padding(10)
    }

    private func badge(_ symbol: String, help: String) -> some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(5)
            .background(Circle().fill(Color.accentColor))
            .help(help)
    }

    private var sourceName: String {
        let name = workspace.source(item.sourceID)?.name ?? ""
        return "\(name) · S. \(item.pageIndex + 1)"
    }

    private var aspectRatio: CGFloat {
        guard let size = workspace.geometry(for: item)?.displaySize, size.height > 0 else { return 0.707 }
        return size.width / size.height
    }

    private var renderKey: String { "thumb-\(item.hashValue)-\(Int(width))" }

    private func render() async {
        guard let page = workspace.page(for: item), let geometry = workspace.geometry(for: item) else { return }
        let backing = NSScreen.main?.backingScaleFactor ?? 2
        let longest = max(geometry.displaySize.width, geometry.displaySize.height)
        let scale = (width * 1.3 * backing) / longest
        image = await RenderCache.shared.image(key: renderKey, page: page, item: item,
                                               pixelsPerPoint: scale, includeEdits: true)
    }
}
