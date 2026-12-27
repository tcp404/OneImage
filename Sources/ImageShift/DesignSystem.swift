import SwiftUI

// Design tokens transcribed 1:1 from docs/design/design-wireframe.html (v03).
// CSS px map to macOS points, and -apple-system maps to the system font, so
// numbers here are the same numbers the design稿 uses.
enum DS {
    static let ink = Color(hex: 0x242C38)
    static let secondary = Color(hex: 0x596577)
    static let muted = Color(hex: 0x6C7787)
    static let blue = Color(hex: 0x1479EF)
    static let line = Color(hex: 0xE2E7EE)
    static let strongLine = Color(hex: 0xDCE3ED)
    static let surface = Color.white
    static let panel = Color(hex: 0xF3F5F9)
    static let soft = Color(hex: 0xEDF4FF)
    static let window = Color(hex: 0xF8F9FC)

    static let fieldBorder = Color(hex: 0xCCD5E0)
    static let dashedBorder = Color(hex: 0xBCC9DA)
    static let countChip = Color(hex: 0xEAF0F6)
    static let thumbBackground = Color(hex: 0xEDF0F5)

    static let danger = Color(hex: 0xB44937)
    static let iconMuted = Color(hex: 0x8C9BB1)
    static let iconFaint = Color(hex: 0xA6B1C1)
    static let introIcon = Color(hex: 0x6C819F)

    static let chipBackground = Color(hex: 0xF6F8FB)
    static let chipBorder = Color(hex: 0xDFE5EE)
    static let segmentTrack = Color(hex: 0xEEF1F6)
    static let segmentBorder = Color(hex: 0xDCE2EB)
    static let activeBorder = Color(hex: 0xB6D4FD)
    static let cancelFill = Color(hex: 0xE9EEF6)

    /// Body/copy scale, identical to the design稿: 15 base, 13 auxiliary.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static let radiusCard: CGFloat = 12
    static let radiusControl: CGFloat = 9
    static let radiusField: CGFloat = 9
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

// MARK: - Containers

/// White block with a hairline border, used for every settings group.
struct Block<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(17)
            .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous)
                    .strokeBorder(DS.line, lineWidth: 1)
            )
    }
}

/// Card heading row: title on the left, an optional trailing control.
struct BlockHead<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(DS.font(15, .semibold)).foregroundStyle(DS.ink)
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension BlockHead where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

// MARK: - Controls

/// 37 × 22 pill switch from the design稿 (blue when on, 16 pt knob).
struct PillSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { configuration.isOn.toggle() }
        } label: {
            Capsule(style: .continuous)
                .fill(configuration.isOn ? DS.blue : Color(hex: 0xC4CCD8))
                .frame(width: 37, height: 22)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 16, height: 16)
                        .shadow(color: Color(hex: 0x16253D).opacity(0.12), radius: 1.5, y: 1)
                        .padding(3)
                }
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
    }
}

/// 17 × 17 checkbox matching the accent-filled square in the design稿.
struct SquareCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(configuration.isOn ? DS.blue : Color.white)
                .frame(width: 17, height: 17)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(configuration.isOn ? DS.blue : Color(hex: 0xC2CBD8), lineWidth: 1)
                )
                .overlay {
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
}

/// A `Menu` drawn like the design稿's native `<select>`: white field, hairline
/// border, 9 pt radius and a chevron instead of the system popup bezel.
struct SelectField<Value: Hashable>: View {
    let options: [(value: Value, text: String, enabled: Bool)]
    @Binding var selection: Value
    var width: CGFloat?
    var height: CGFloat = 42
    var fontSize: CGFloat = 14
    var placeholder = "选择…"
    var accessibilityLabel: String?

    private var currentText: String {
        options.first(where: { $0.value == selection })?.text ?? placeholder
    }

    var body: some View {
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button(option.text) { selection = option.value }
                    .disabled(!option.enabled)
            }
        } label: {
            HStack(spacing: 8) {
                Text(currentText)
                    .font(DS.font(fontSize))
                    .foregroundStyle(DS.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(DS.muted)
            }
            .padding(.horizontal, 11)
            .frame(height: height)
            .frame(width: width)
            .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.radiusField, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.radiusField, style: .continuous)
                    .strokeBorder(DS.fieldBorder, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel ?? currentText)
    }
}

/// Two-or-more option segmented control (WebP encoding, transparency).
struct SegmentedField<Value: Hashable>: View {
    let options: [(value: Value, text: String)]
    @Binding var selection: Value
    var disabled: Bool = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let active = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.text)
                        .font(DS.font(14))
                        .foregroundStyle(active ? DS.blue : DS.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(active ? DS.surface : Color.clear)
                                .shadow(color: Color(hex: 0x243854).opacity(0.06), radius: 1.5, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
            }
        }
        .padding(3)
        .background(DS.segmentTrack, in: RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous)
                .strokeBorder(DS.segmentBorder, lineWidth: 1)
        )
        .opacity(disabled ? 0.5 : 1)
    }
}

/// Blue text button used for links ("添加图片", "调整尺寸策略 →").
struct LinkButton: View {
    let title: String
    var systemImage: String?
    var size: CGFloat = 14
    /// Registered on the button itself so the shortcut survives the wrapper view.
    var shortcut: (key: KeyEquivalent, modifiers: EventModifiers)?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 12, weight: .semibold)) }
                Text(title)
            }
            .font(DS.font(size))
            .foregroundStyle(DS.blue)
            .frame(minHeight: 32)
        }
        .buttonStyle(.plain)
        .modifier(OptionalShortcut(shortcut: shortcut))
    }
}

/// Plain icon button (gear, ellipsis, remove "×").
struct IconButton: View {
    let systemImage: String
    var size: CGFloat = 13
    var frame: CGSize = .init(width: 38, height: 38)
    var tint: Color = DS.secondary
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: frame.width, height: frame.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// White field with a hairline border, matching the design稿's 42 pt inputs.
struct FieldBox<Content: View>: View {
    var width: CGFloat?
    var height: CGFloat = 42
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 11)
            .frame(height: height)
            .frame(width: width)
            .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.radiusField, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.radiusField, style: .continuous)
                    .strokeBorder(DS.fieldBorder, lineWidth: 1)
            )
    }
}

/// Primary pill button ("开始转换"), 46 pt tall, blue or grey when cancelling.
struct PrimaryButtonStyle: ButtonStyle {
    var cancel = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DS.font(15, .medium))
            .foregroundStyle(cancel ? DS.secondary : Color.white)
            .frame(minWidth: 169, minHeight: 46)
            .padding(.horizontal, 21)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(cancel ? DS.cancelFill : DS.blue)
                    .opacity(configuration.isPressed ? 0.85 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// The 30 pt fade that tells the settings column it keeps scrolling.
struct ScrollFade<Content: View>: View {
    var fade: Color = DS.panel
    @ViewBuilder var content: Content
    @State private var atEnd = false

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical) {
                content
                    .background(
                        GeometryReader { content in
                            Color.clear.preference(
                                key: ScrollBottomKey.self,
                                value: content.frame(in: .named("settingsScroll")).maxY
                            )
                        }
                    )
            }
            .coordinateSpace(name: "settingsScroll")
            .onPreferenceChange(ScrollBottomKey.self) { bottom in
                atEnd = bottom <= viewport.size.height + 2
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [fade.opacity(0), fade], startPoint: .top, endPoint: .bottom)
                    .frame(height: 30)
                    .allowsHitTesting(false)
                    .opacity(atEnd ? 0 : 1)
                    .animation(.easeOut(duration: 0.16), value: atEnd)
            }
        }
    }
}

private struct ScrollBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = min(value, nextValue())
    }
}


private struct OptionalShortcut: ViewModifier {
    let shortcut: (key: KeyEquivalent, modifiers: EventModifiers)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let shortcut {
            content.keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers)
        } else {
            content
        }
    }
}
