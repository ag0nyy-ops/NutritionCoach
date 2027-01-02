import SwiftUI

// The shared components for the health apps. Each one is described in HEALTH_APPS.md, section 6.

// MARK: card, page, sheets, numbers

extension View {
    /// The base card: `Surface.card`, `Radius.card`, full width, leading aligned.
    public func healthCard(padding: CGFloat = Theme.Spacing.cardPadding, fillHeight: Bool = false) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .background(Theme.Surface.card, in: Theme.Shapes.card)
    }

    /// A scroll screen's background, edge to edge.
    public func healthPage() -> some View {
        background(Theme.Surface.page.ignoresSafeArea())
    }

    /// A number: rounded type, monospaced digits, digits roll when the value changes.
    /// Never wraps: at large text sizes it shrinks a little instead of splitting across lines.
    public func metricValue(_ font: Font = Theme.Typography.metric) -> some View {
        self.font(font).monospacedDigit().contentTransition(.numericText())
            .lineLimit(1).minimumScaleFactor(0.6)
    }

    /// The success haptic for "something was logged or saved".
    public func loggedFeedback<T: Equatable>(trigger: T) -> some View {
        sensoryFeedback(.success, trigger: trigger)
    }
}

public enum HealthSheetSize: Sendable { case short, tall }

extension View {
    /// `.short` opens at medium and grows to large; `.tall` is full height. Both show the grabber.
    @ViewBuilder public func healthSheet(_ size: HealthSheetSize) -> some View {
        switch size {
        case .short: presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        case .tall: presentationDragIndicator(.visible)
        }
    }
}

// MARK: buttons

/// Full width, white headline label on the accent, `Radius.control`. One per screen at most.
public struct HealthPrimaryButtonStyle: ButtonStyle {
    @Environment(\.healthAccent) private var accent
    @Environment(\.isEnabled) private var isEnabled
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typography.cardTitle)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.Spacing.md)
            .background(accent.color.opacity(isEnabled ? 1 : 0.4), in: Theme.Shapes.control)
            .contentShape(Theme.Shapes.control)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(Theme.Motion.snappy, value: configuration.isPressed)
    }
}

/// Same shape as the primary button, accent at 15% behind an accent label.
public struct HealthSecondaryButtonStyle: ButtonStyle {
    @Environment(\.healthAccent) private var accent
    @Environment(\.isEnabled) private var isEnabled
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typography.cardTitle)
            .foregroundStyle(accent.color)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.Spacing.md)
            .background(accent.color.opacity(0.15), in: Theme.Shapes.control)
            .contentShape(Theme.Shapes.control)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.Motion.snappy, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == HealthPrimaryButtonStyle {
    public static var healthPrimary: HealthPrimaryButtonStyle { HealthPrimaryButtonStyle() }
}

extension ButtonStyle where Self == HealthSecondaryButtonStyle {
    public static var healthSecondary: HealthSecondaryButtonStyle { HealthSecondaryButtonStyle() }
}

// MARK: metric card

/// The Health "highlight" card: symbol + title in the metric colour, a big number, a caption, and an optional accessory (a chart, a bar).
public struct MetricCard<Accessory: View>: View {
    private let title: String, symbol: String, tint: Color
    private let value: String, unit: String?, caption: String?, trailing: String?
    private let showsChevron: Bool
    private let accessory: Accessory

    public init(title: String, symbol: String, tint: Color, value: String, unit: String? = nil, caption: String? = nil,
                trailing: String? = nil, showsChevron: Bool = false, @ViewBuilder accessory: () -> Accessory) {
        self.title = title; self.symbol = symbol; self.tint = tint
        self.value = value; self.unit = unit; self.caption = caption; self.trailing = trailing
        self.showsChevron = showsChevron; self.accessory = accessory()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xxs) {
                Label(title, systemImage: symbol).font(Theme.Typography.category).foregroundStyle(tint)
                Spacer(minLength: Theme.Spacing.xs)
                if let trailing { Text(trailing).font(Theme.Typography.footnote).foregroundStyle(.secondary) }
                if showsChevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                Text(value).metricValue(Theme.Typography.metricLarge)
                if let unit { Text(unit).font(Theme.Typography.unit).foregroundStyle(.secondary) }
            }
            if let caption { Text(caption).font(Theme.Typography.detail).foregroundStyle(.secondary) }
            accessory
        }
        .healthCard()
        .accessibilityElement(children: .combine)
    }
}

extension MetricCard where Accessory == EmptyView {
    public init(title: String, symbol: String, tint: Color, value: String, unit: String? = nil, caption: String? = nil,
                trailing: String? = nil, showsChevron: Bool = false) {
        self.init(title: title, symbol: symbol, tint: tint, value: value, unit: unit, caption: caption,
                  trailing: trailing, showsChevron: showsChevron) { EmptyView() }
    }
}

// MARK: ring

/// One Activity-style ring: round caps, a gradient fill, a faint track, and a second lap over the start past 100%.
public struct HealthRing<Center: View>: View {
    private let progress: Double, tint: Color, lineWidth: CGFloat
    private let center: Center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    public init(progress: Double, tint: Color, lineWidth: CGFloat = 14, @ViewBuilder center: () -> Center) {
        self.progress = max(0, progress); self.tint = tint; self.lineWidth = lineWidth; self.center = center()
    }

    public var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.22), lineWidth: lineWidth)
            ring(from: 0, to: min(shown, 1))
            if shown > 1 {
                // the lap past 100%: a full ring again plus the remainder, with a shadow at its tip so it reads as on top
                ring(from: 0, to: min(shown - 1, 1))
                    .shadow(color: .black.opacity(0.35), radius: lineWidth * 0.25)
            }
            center
        }
        .padding(lineWidth / 2)
        .onAppear { if reduceMotion { shown = progress } else { withAnimation(Theme.Motion.ringFill) { shown = progress } } }
        .onChange(of: progress) { _, new in
            if reduceMotion { shown = new } else { withAnimation(Theme.Motion.ringFill) { shown = new } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text("\(Int((progress * 100).rounded())) percent"))
    }

    private func ring(from: Double, to: Double) -> some View {
        Circle()
            .trim(from: from, to: max(to, 0.0001))
            .stroke(AngularGradient(colors: [tint.opacity(0.8), tint], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(to, 0.0001))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
}

extension HealthRing where Center == EmptyView {
    public init(progress: Double, tint: Color, lineWidth: CGFloat = 14) {
        self.init(progress: progress, tint: tint, lineWidth: lineWidth) { EmptyView() }
    }
}

// MARK: rows, headers, pills

/// A label on the left, a value and unit on the right, an optional coloured dot. The value moves under the label at accessibility sizes.
public struct StatRow: View {
    private let label: String, value: String, unit: String?, tint: Color?
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(label: String, value: String, unit: String? = nil, tint: Color? = nil) {
        self.label = label; self.value = value; self.unit = unit; self.tint = tint
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.xs))
        layout {
            HStack(spacing: Theme.Spacing.xs) {
                if let tint { Circle().fill(tint).frame(width: 8, height: 8) }
                Text(label).font(Theme.Typography.rowLabel)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Spacing.xs) }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
                Text(value).metricValue(Theme.Typography.metricSmall)
                if let unit { Text(unit).font(Theme.Typography.unit).foregroundStyle(.secondary) }
            }
        }
        .frame(minHeight: Theme.Spacing.rowMinHeight)
        .accessibilityElement(children: .combine)
    }
}

/// A page section's title, with an optional plain button in the accent on the right.
public struct SectionHeader: View {
    private let title: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(_ title: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title; self.actionTitle = actionTitle; self.action = action
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.Typography.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Spacing.xs)
            if let actionTitle, let action {
                Button(actionTitle, action: action).font(Theme.Typography.body).buttonStyle(.borderless)
            }
        }
        .padding(.bottom, Theme.Spacing.xxs)
    }
}

/// A compact capsule with a coloured dot: "● 42 g P".
public struct MetricPill: View {
    private let value: String, unit: String?, label: String?, tint: Color

    public init(value: String, unit: String? = nil, label: String? = nil, tint: Color) {
        self.value = value; self.unit = unit; self.label = label; self.tint = tint
    }

    public var body: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(value + (unit.map { " \($0)" } ?? "")).font(Theme.Typography.footnote.weight(.semibold)).monospacedDigit()
            if let label { Text(label).font(Theme.Typography.footnote).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, Theme.Spacing.xs).padding(.vertical, Theme.Spacing.xxs)
        .background(Theme.Surface.fill, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

// MARK: empty state

/// `ContentUnavailableView` with the symbol in the accent and an optional primary button.
public struct EmptyStateView: View {
    private let title: String, symbol: String, message: String?
    private let actionTitle: String?
    private let action: (() -> Void)?
    @Environment(\.healthAccent) private var accent

    public init(_ title: String, symbol: String, message: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title; self.symbol = symbol; self.message = message; self.actionTitle = actionTitle; self.action = action
    }

    public var body: some View {
        ContentUnavailableView {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(accent.color) }
        } description: {
            if let message { Text(message) }
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.healthPrimary).frame(maxWidth: 280)
            }
        }
    }
}
