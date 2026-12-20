import AppKit
import FlurakioPDFCore
import SwiftUI

/// One page, large, with the tools for redacting, signing and adding text.
struct PageEditorView: View {
    @EnvironmentObject private var workspace: Workspace
    @State private var zoom: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            if let item = workspace.currentItem, let geometry = workspace.geometry(for: item) {
                GeometryReader { proxy in
                    let margin: CGFloat = 28
                    let fit = min((proxy.size.width - margin * 2) / geometry.displaySize.width,
                                  (proxy.size.height - margin * 2) / geometry.displaySize.height)
                    let scale = max(0.1, fit * zoom)
                    ScrollView([.horizontal, .vertical]) {
                        PageCanvas(item: item, geometry: geometry, scale: scale)
                            .frame(width: geometry.displaySize.width * scale,
                                   height: geometry.displaySize.height * scale)
                            .padding(margin)
                            .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                    }
                }
            } else {
                Text("Keine Seite ausgewählt")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            bottomBar
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            Button { workspace.goToPage(offset: -1) } label: {
                Label("Zurück", systemImage: "chevron.left")
            }
            .disabled(workspace.currentIndex == 0)
            Text(pageText)
                .monospacedDigit()
                .frame(minWidth: 110)
            Button { workspace.goToPage(offset: 1) } label: {
                Label("Weiter", systemImage: "chevron.right")
            }
            .disabled(workspace.currentIndex == workspace.pages.count - 1)

            Divider().frame(height: 18)

            Image(systemName: workspace.tool.symbol)
                .foregroundStyle(Color.accentColor)
            Text(workspace.tool.hint)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            Picker("Zoom", selection: $zoom) {
                Text("Ganze Seite").tag(CGFloat(1))
                Text("150 %").tag(CGFloat(1.5))
                Text("200 %").tag(CGFloat(2))
                Text("300 %").tag(CGFloat(3))
            }
            .labelsHidden()
            .frame(width: 130)
            .help("Vergrößern, um genauer zu schwärzen")
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var pageText: String {
        guard let index = workspace.currentIndex else { return "" }
        return "Seite \(index + 1) von \(workspace.pages.count)"
    }
}

/// The interactive page: image of the page plus redactions and overlays on top.
/// All positions are in display points (top-left); `scale` converts them to view points.
private struct PageCanvas: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var signatures: SignatureStore
    let item: PageItem
    let geometry: PageGeometry
    let scale: CGFloat

    @State private var pageImage: CGImage?
    @State private var interaction: Interaction?
    @State private var draft: CGRect?
    @State private var cursorPushed = false

    private enum Interaction {
        case drawing(start: CGPoint)
        case moving(ElementRef, startRect: CGRect)
        case resizing(ElementRef, startRect: CGRect, aspect: CGFloat?)
        case placing
        case idle
    }

    private static let handleSize: CGFloat = 12

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let pageImage {
                    Image(decorative: pageImage, scale: 1)
                        .resizable()
                        .interpolation(.high)
                } else {
                    Color.white.overlay(ProgressView())
                }
            }
            .frame(width: geometry.displaySize.width * scale, height: geometry.displaySize.height * scale)
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)

            ForEach(item.redactions) { redaction in
                Rectangle()
                    .fill(Color.black)
                    .frame(width: redaction.rect.width * scale, height: redaction.rect.height * scale)
                    .offset(x: redaction.rect.minX * scale, y: redaction.rect.minY * scale)
            }

            ForEach(item.overlays) { overlay in
                OverlayImageView(overlay: overlay, scale: scale)
                    .frame(width: overlay.rect.width * scale, height: overlay.rect.height * scale)
                    .offset(x: overlay.rect.minX * scale, y: overlay.rect.minY * scale)
            }

            if let element = workspace.selectedElement, let rect = workspace.rect(of: element) {
                selectionFrame(for: element, rect: rect)
            }

            if let draft {
                Rectangle()
                    .fill(Color.black.opacity(0.55))
                    .overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: 1.5))
                    .frame(width: draft.width * scale, height: draft.height * scale)
                    .offset(x: draft.minX * scale, y: draft.minY * scale)
            }
        }
        .frame(width: geometry.displaySize.width * scale, height: geometry.displaySize.height * scale,
               alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged(dragChanged)
                .onEnded(dragEnded)
        )
        .onHover { inside in
            if inside && !cursorPushed && workspace.tool != .select {
                NSCursor.crosshair.push()
                cursorPushed = true
            } else if !inside && cursorPushed {
                NSCursor.pop()
                cursorPushed = false
            }
        }
        .onChange(of: workspace.tool) { _, tool in
            if tool == .select && cursorPushed {
                NSCursor.pop()
                cursorPushed = false
            }
        }
        .task(id: renderKey) { await renderPage() }
    }

    // MARK: - Selection frame

    @ViewBuilder
    private func selectionFrame(for element: ElementRef, rect: CGRect) -> some View {
        let frame = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                           width: rect.width * scale, height: rect.height * scale)
        Rectangle()
            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
            .frame(width: frame.width + 4, height: frame.height + 4)
            .offset(x: frame.minX - 2, y: frame.minY - 2)
            .allowsHitTesting(false)
        if isResizable(element) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.accentColor, lineWidth: 2))
                .frame(width: Self.handleSize, height: Self.handleSize)
                .offset(x: frame.maxX - Self.handleSize / 2, y: frame.maxY - Self.handleSize / 2)
                .allowsHitTesting(false)
        }
    }

    private func isResizable(_ element: ElementRef) -> Bool {
        if case .overlay(let id) = element, item.overlays.first(where: { $0.id == id })?.isText == true {
            return false // text boxes size themselves to the text
        }
        return true
    }

    // MARK: - Mouse handling

    private func toPage(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x / scale, y: point.y / scale)
    }

    private func hitTest(_ point: CGPoint) -> ElementRef? {
        if let overlay = item.overlays.last(where: { $0.rect.insetBy(dx: -3, dy: -3).contains(point) }) {
            return .overlay(overlay.id)
        }
        if let redaction = item.redactions.last(where: { $0.rect.insetBy(dx: -3, dy: -3).contains(point) }) {
            return .redaction(redaction.id)
        }
        return nil
    }

    private func isOnHandle(_ point: CGPoint) -> (ElementRef, CGRect)? {
        guard let element = workspace.selectedElement, isResizable(element),
              let rect = workspace.rect(of: element) else { return nil }
        let half = Self.handleSize / scale
        let handle = CGRect(x: rect.maxX - half, y: rect.maxY - half, width: half * 2, height: half * 2)
        return handle.contains(point) ? (element, rect) : nil
    }

    private func dragChanged(_ value: DragGesture.Value) {
        let start = toPage(value.startLocation)
        let current = toPage(value.location)
        let delta = CGSize(width: current.x - start.x, height: current.y - start.y)

        if interaction == nil {
            interaction = beginInteraction(at: start)
        }

        switch interaction {
        case .drawing(let origin):
            let rect = CGRect(x: min(origin.x, current.x), y: min(origin.y, current.y),
                              width: abs(current.x - origin.x), height: abs(current.y - origin.y))
            draft = rect.intersection(geometry.displayBounds)
        case .moving(let element, let startRect):
            let moved = startRect.offsetBy(dx: delta.width, dy: delta.height)
            workspace.setRect(workspace.clamp(moved, to: geometry.displayBounds), of: element)
        case .resizing(let element, let startRect, let aspect):
            var width = max(8, startRect.width + delta.width)
            var height = max(4, startRect.height + delta.height)
            if let aspect {
                width = min(width, geometry.displaySize.width - startRect.minX)
                height = width / aspect
            }
            width = min(width, geometry.displaySize.width - startRect.minX)
            height = min(height, geometry.displaySize.height - startRect.minY)
            workspace.setRect(CGRect(x: startRect.minX, y: startRect.minY, width: width, height: height), of: element)
        default:
            break
        }
    }

    private func beginInteraction(at point: CGPoint) -> Interaction {
        if let (element, rect) = isOnHandle(point) {
            workspace.beginInteraction()
            var aspect: CGFloat?
            if case .overlay = element { aspect = rect.width / max(rect.height, 1) }
            return .resizing(element, startRect: rect, aspect: aspect)
        }
        if workspace.tool != .redact, let element = hitTest(point), let rect = workspace.rect(of: element) {
            workspace.selectedElement = element
            workspace.beginInteraction()
            return .moving(element, startRect: rect)
        }
        switch workspace.tool {
        case .redact:
            workspace.selectedElement = nil
            return .drawing(start: point)
        case .signature, .text:
            return .placing
        case .select:
            workspace.selectedElement = nil
            return .idle
        }
    }

    private func dragEnded(_ value: DragGesture.Value) {
        let point = toPage(value.location)
        switch interaction {
        case .drawing:
            if let draft, draft.width >= 3, draft.height >= 3 {
                workspace.addRedaction(draft)
            }
        case .moving:
            workspace.endInteraction(name: "Verschieben")
        case .resizing:
            workspace.endInteraction(name: "Größe ändern")
        case .placing:
            place(at: point)
        default:
            break
        }
        interaction = nil
        draft = nil
    }

    private func place(at point: CGPoint) {
        switch workspace.tool {
        case .signature:
            guard let signature = signatures.active else {
                workspace.showSignaturePad = true
                return
            }
            workspace.addSignature(pngData: signature.pngData, imageSize: signature.pixelSize, centredAt: point)
            workspace.tool = .select
        case .text:
            workspace.addText(at: point)
            workspace.tool = .select
        default:
            break
        }
    }

    // MARK: - Rendering

    private var pixelsPerPoint: CGFloat {
        let backing = NSScreen.main?.backingScaleFactor ?? 2
        // Rounded so resizing the window does not re-render on every pixel.
        return (scale * backing * 4).rounded(.up) / 4
    }

    private var renderKey: String {
        "page-\(item.sourceID)-\(item.pageIndex)-\(item.extraRotation)-\(pixelsPerPoint)"
    }

    private func renderPage() async {
        guard let page = workspace.page(for: item) else { return }
        let plain = PageItem(sourceID: item.sourceID, pageIndex: item.pageIndex, extraRotation: item.extraRotation)
        pageImage = await RenderCache.shared.image(key: renderKey, page: page, item: plain,
                                                   pixelsPerPoint: pixelsPerPoint, includeEdits: false)
    }
}

/// A signature or text box, drawn exactly as it will be exported.
private struct OverlayImageView: View {
    let overlay: Overlay
    let scale: CGFloat

    var body: some View {
        let backing = NSScreen.main?.backingScaleFactor ?? 2
        if let image = RenderCache.shared.overlayImage(overlay, pixelsPerPoint: (scale * backing * 4).rounded(.up) / 4) {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
        } else {
            Color.clear
        }
    }
}
