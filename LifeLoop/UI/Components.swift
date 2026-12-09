import AppKit
import SwiftUI

enum Palette {
    static let canvas = adaptive(0xF5F6F1, 0x171B18)
    static let sidebar = adaptive(0xEEF0E8, 0x202620)
    static let surface = adaptive(0xFCFDF9, 0x232923)
    static let border = adaptive(0xE1E6DB, 0x384238)
    static let ink = adaptive(0x172D25, 0xEAF1E7)
    static let muted = adaptive(0x4E6258, 0xB0BDAF)
    static let accent = adaptive(0x28634F, 0x9ED3B6)
    static let soft = adaptive(0xE3EEE3, 0x303E33)
    static let water = adaptive(0x3E6777, 0xA4CFDE)
    static let waterSoft = adaptive(0xE6EFF0, 0x2B3C43)
    static let learning = adaptive(0x675279, 0xD9C0E7)
    static let learningSoft = adaptive(0xEEE9F2, 0x3C3145)
    static let gold = adaptive(0x795C32, 0xECD1A7)
    static let goldSoft = adaptive(0xF3EDDF, 0x43392B)
    static let heroForeground = Color(hex: 0xF0F5E9)
    static let heroSecondary = Color(hex: 0xC2D7C5)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: Double((value >> 16) & 255) / 255,
                green: Double((value >> 8) & 255) / 255,
                blue: Double(value & 255) / 255, alpha: 1
            )
        })
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct Surface<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Palette.surface, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.border, lineWidth: 1).allowsHitTesting(false) }
    }
}

struct SectionTitle: View {
    var title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
            if let detail { Text(detail).font(.callout).foregroundStyle(Palette.muted) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct PageHeader<Actions: View>: View {
    var kicker: String? = nil
    var title: String
    var subtitle: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 7) {
                if let kicker {
                    Text(kicker.uppercased()).font(.system(size: 10, weight: .semibold))
                        .tracking(2.0).foregroundStyle(Palette.accent)
                }
                Text(title).font(.system(size: 44, weight: .regular, design: .serif))
                    .tracking(-1.8).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 12)
            actions
        }
    }
}

struct IconTile: View {
    var icon: String
    var tint = Palette.accent
    var background = Palette.soft
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.43, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(background, in: .rect(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }
}

struct ActionStyle: ButtonStyle {
    var filled = false
    var onHero = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11 : 12, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? 10 : 15)
            .padding(.vertical, compact ? 7 : 9)
            .background(background.opacity(configuration.isPressed ? 0.72 : 1), in: .rect(cornerRadius: 8))
            .overlay {
                if !filled {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(onHero ? .white.opacity(0.23) : Palette.border, lineWidth: 1)
                }
            }
    }

    private var foreground: Color {
        if onHero { return filled ? Color(hex: 0x1F412F) : Palette.heroForeground }
        return filled ? Palette.surface : Palette.ink
    }

    private var background: Color {
        if onHero { return filled ? Color(hex: 0xDDEBD6) : .white.opacity(0.09) }
        return filled ? Palette.accent : Palette.surface
    }
}

struct Metric: View {
    var title: String
    var value: String
    var detail: String
    var icon: String
    var tint = Palette.accent
    var soft = Palette.soft
    var progress: Double? = nil

    var body: some View {
        Surface(padding: 15) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    IconTile(icon: icon, tint: tint, background: soft, size: 29)
                    Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Text(value).font(.system(size: 25, weight: .medium, design: .rounded))
                    .monospacedDigit().foregroundStyle(Palette.ink)
                    .lineLimit(1).minimumScaleFactor(0.65)
                if let progress {
                    ProgressView(value: min(1, max(0, progress))).tint(tint)
                        .accessibilityLabel(title + " goal")
                }
                Text(detail).font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            .frame(height: 117, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }
}

struct EmptyMessage: View {
    var icon: String
    var title: String
    var detail: String

    var body: some View {
        HStack(spacing: 12) {
            IconTile(icon: icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                Text(detail).font(.callout).foregroundStyle(Palette.muted)
            }
        }
    }
}

struct TimerTimeline<Content: View>: View {
    var running: Bool
    var interval: TimeInterval = 1
    @State private var visible = true
    @ViewBuilder var content: (Date) -> Content

    var body: some View {
        Group {
            if running && visible {
                TimelineView(.periodic(from: .now, by: interval)) { content($0.date) }
            } else {
                content(.now)
            }
        }
        .background {
            if running {
                WindowVisibility(visible: $visible).frame(width: 0, height: 0)
            }
        }
    }
}

private struct WindowVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> VisibilityAnchor { VisibilityAnchor() }
    func updateNSView(_ anchor: VisibilityAnchor, context: Context) {
        anchor.change = { value in
            if visible != value { visible = value }
        }
    }

    final class VisibilityAnchor: NSView {
        var change: ((Bool) -> Void)?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            NotificationCenter.default.removeObserver(self)
            if let newWindow {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(updateVisibility), name: NSWindow.didChangeOcclusionStateNotification, object: newWindow
                )
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateVisibility()
        }

        @objc private func updateVisibility() {
            guard let window else { return }
            let visible = window.occlusionState.contains(.visible)
            Task { @MainActor [weak self] in self?.change?(visible) }
        }
    }
}

struct NumberSetting: View {
    var title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step = 1
    var suffix = "min"

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            LabeledContent(title, value: "\(value.formatted()) \(suffix)")
        }
    }
}

struct EditorFrame<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var saveTitle = "Save"
    var disabled = false
    var width: CGFloat = 450
    var save: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(18)
            Divider()
            content
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(saveTitle) { save(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(disabled)
            }
            .padding(16)
        }
        .frame(width: width)
    }
}
