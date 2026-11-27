import SwiftUI

extension Level {
    var color: Color {
        switch self {
        case .good: return .green
        case .note: return .blue
        case .warn: return .orange
        case .bad: return .red
        }
    }

    var label: String {
        switch self {
        case .good: return "Good"
        case .note: return "Suggestion"
        case .warn: return "Worth a look"
        case .bad: return "Needs attention"
        }
    }

    var meterColor: Color { self >= .warn ? color : .accentColor }
}

struct Card<Content: View>: View {
    let title: String
    let symbol: String
    var summary: String?
    var level: Level = .good
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                Text(title).font(.headline)
                Spacer(minLength: 8)
                if let summary {
                    Text(summary)
                        .font(.callout.weight(.medium))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                Circle()
                    .fill(level.color)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(level.label)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous).fill(Layout.cardFill))
    }
}

enum Layout {
    static let cardRadius: CGFloat = 16
    static let cardFill = Color.primary.opacity(0.05)
    static let popoverSize = CGSize(width: 380, height: 640)
    // Glass can't be drawn offscreen, so --snapshot turns it off.
    static var useGlass = true
    static var expandFindings = false
}

extension View {
    @ViewBuilder
    func glassPanel<S: Shape>(tint: Color? = nil, in shape: S) -> some View {
        if Layout.useGlass {
            glassEffect(.regular.tint(tint), in: shape)
        } else {
            background(shape.fill(Layout.cardFill))
        }
    }
}

struct Row: View {
    let label: String
    let value: String
    var issue: Issue?

    // @State needs Xcode's macro plugin; @StateObject builds with the Command Line Tools alone.
    @StateObject private var detail = Flag()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let issue {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { detail.isOn.toggle() }
                    } label: {
                        Image(systemName: issue.level >= .warn ? "exclamationmark.triangle.fill" : "info.circle.fill")
                            .imageScale(.small)
                            .foregroundStyle(issue.level.color)
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    .help(issue.title)
                    .accessibilityLabel("\(issue.level.label): \(issue.title)")
                }
                Text(value)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            if let issue, detail.isOn || Layout.expandFindings {
                IssueDetail(issue: issue)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .font(.callout)
    }
}

final class Flag: ObservableObject {
    @Published var isOn = false
}

struct IssueDetail: View {
    let issue: Issue

    var body: some View {
        if let link = issue.settings {
            Button {
                if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
            } label: {
                strip(showsArrow: true)
            }
            .buttonStyle(.plain)
            .clickable()
            .help(link.label)
            .accessibilityLabel("\(issue.detail) \(link.label)")
        } else {
            strip(showsArrow: false)
        }
    }

    private func strip(showsArrow: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(issue.detail)
                .font(.caption)
                .foregroundStyle(.primary.opacity(0.8))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if showsArrow {
                Image(systemName: "arrow.up.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(issue.level.color)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(issue.level.color.opacity(0.13)))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct SettingsButton: View {
    let link: SettingsLink

    var body: some View {
        Button {
            if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
        } label: {
            Image(systemName: "arrow.up.forward")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .clickable()
        .help(link.label)
        .accessibilityLabel(link.label)
    }
}

extension View {
    func clickable(_ enabled: Bool = true) -> some View {
        pointerStyle(enabled ? .link : nil)
            // pointerStyle alone is unreliable inside a popover.
            .onHover { inside in
                guard enabled else { return }
                if inside { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
    }
}

struct Meter: View {
    let fraction: Double
    var color: Color = .accentColor

    @StateObject private var shown: MeterValue

    init(fraction: Double, color: Color = .accentColor) {
        self.fraction = fraction
        self.color = color
        _shown = StateObject(wrappedValue: MeterValue(fraction))
    }

    var body: some View {
        ZStack {
            Capsule().fill(Color.primary.opacity(0.1))
            MeterFill(fraction: shown.value).fill(color)
        }
        .frame(height: 6)
        // Animating from onChange moves only the fill; .animation would also slide the bar during layout changes.
        .onChange(of: fraction) { _, newValue in
            withAnimation(.smooth(duration: 0.9)) { shown.value = newValue }
        }
        .accessibilityHidden(true)
    }
}

final class MeterValue: ObservableObject {
    @Published var value: Double
    init(_ value: Double) { self.value = value }
}

struct MeterFill: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let width = max(rect.width * min(max(fraction, 0), 1), rect.height)
        return Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height),
                    cornerRadius: rect.height / 2)
    }
}

struct TemperatureGauge: View {
    let celsius: Double
    let scale: TemperatureScale
    let level: Level
    let symbol: String
    let name: String

    @StateObject private var shown: MeterValue

    init(celsius: Double, scale: TemperatureScale, level: Level, symbol: String, name: String) {
        self.celsius = celsius
        self.scale = scale
        self.level = level
        self.symbol = symbol
        self.name = name
        _shown = StateObject(wrappedValue: MeterValue(scale.fraction(of: celsius)))
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(level.color.opacity(0.12))
                Circle().stroke(Color.primary.opacity(0.1), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: shown.value)
                    .stroke(level.color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(Fmt.degrees(celsius))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }
            .frame(width: 68, height: 68)
            Image(systemName: symbol)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: celsius) { _, newValue in
            withAnimation(.smooth(duration: 0.9)) { shown.value = scale.fraction(of: newValue) }
        }
        .help(name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) temperature \(Fmt.temperature(celsius))")
    }
}

struct RankedList: View {
    let caption: String
    let items: [(name: String, value: String)]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(caption.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text(item.value).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
        }
    }
}
