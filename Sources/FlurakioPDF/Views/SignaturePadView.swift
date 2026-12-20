import AppKit
import FlurakioPDFCore
import SwiftUI

/// Draw a signature with the trackpad or mouse (press and move).
struct SignaturePadView: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var signatures: SignatureStore
    @Environment(\.dismiss) private var dismiss

    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    @State private var lineWidth: CGFloat = 3
    @State private var ink: Ink = .black

    private let padSize = CGSize(width: 620, height: 240)

    enum Ink: String, CaseIterable, Identifiable {
        case black, blue
        var id: String { rawValue }
        var title: String { self == .black ? "Schwarz" : "Blau" }
        var color: RGBAColor { self == .black ? .black : .blue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Unterschrift zeichnen")
                .font(.title2.weight(.semibold))
            Text("Mit gedrückter Taste auf dem Trackpad oder mit der Maus im weißen Feld unterschreiben. Die Unterschrift wird nur auf diesem Mac gespeichert.")
                .foregroundStyle(.secondary)
                .frame(width: padSize.width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.white)
                Path { path in
                    path.move(to: CGPoint(x: 40, y: padSize.height - 60))
                    path.addLine(to: CGPoint(x: padSize.width - 40, y: padSize.height - 60))
                }
                .stroke(Color.gray.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                if strokes.isEmpty && current.isEmpty {
                    Text("Hier unterschreiben")
                        .font(.title3)
                        .foregroundStyle(Color.gray.opacity(0.5))
                }
                Canvas { context, _ in
                    for stroke in strokes + [current] where !stroke.isEmpty {
                        context.stroke(Self.smoothPath(stroke), with: .color(Color(cgColor: ink.color.cgColor)),
                                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .frame(width: padSize.width, height: padSize.height)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.gray.opacity(0.35)))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in current.append(value.location) }
                    .onEnded { _ in
                        if current.count == 1, let point = current.first {
                            current.append(CGPoint(x: point.x + 0.5, y: point.y + 0.5)) // a dot
                        }
                        strokes.append(current)
                        current = []
                    }
            )

            HStack(spacing: 18) {
                Picker("Farbe", selection: $ink) {
                    ForEach(Ink.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
                HStack {
                    Text("Strichstärke").fixedSize()
                    Slider(value: $lineWidth, in: 1.5...7)
                        .frame(width: 100)
                }
                Spacer()
                Button("Letzten Strich entfernen") { _ = strokes.popLast() }
                    .disabled(strokes.isEmpty)
                Button("Leeren") { strokes = [] }
                    .disabled(strokes.isEmpty)
            }

            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Speichern") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(strokes.isEmpty)
            }
        }
        .padding(24)
        .fixedSize()
    }

    /// Smooth curve through the points (quadratic curves through the midpoints).
    static func smoothPath(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count < 3 {
            points.dropFirst().forEach { path.addLine(to: $0) }
            return path
        }
        for index in 1..<points.count - 1 {
            let mid = CGPoint(x: (points[index].x + points[index + 1].x) / 2,
                              y: (points[index].y + points[index + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[index])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    /// Renders the strokes at 4× resolution with a transparent background.
    private func save() {
        let scale: CGFloat = 4
        let width = Int(padSize.width * scale), height = Int(padSize.height * scale)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        // Flip so the pad's top-left coordinates can be used directly.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        context.setStrokeColor(ink.color.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            context.addPath(Self.smoothPath(stroke).cgPath)
            context.strokePath()
        }
        guard let image = context.makeImage() else { return }
        do {
            try signatures.add(ImageCoding.trimTransparentMargins(image, padding: 12) ?? image)
            dismiss()
        } catch {
            workspace.errorMessage = error.localizedDescription
        }
    }
}
