import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Brand marks

struct LocalBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fired = false

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(TKTheme.lime)
                .frame(width: 7, height: 7)
                .scaleEffect(fired ? 1 : 0.55)
                .opacity(fired ? 1 : 0.7)
                .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.55), value: fired)
            Text("Local")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TKTheme.mutedForeground)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(TKTheme.secondary)
        .clipShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Runs on this device")
        .onAppear {
            guard !reduceMotion else { return }
            fired = true
        }
    }
}

// MARK: - Cards and buttons

struct SectionCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: () -> Content

    init(title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(TKTheme.foreground)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TKTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
    }
}

struct TKPrimaryButton: View {
    let title: String
    var systemImage: String?
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.headline)
            .foregroundStyle(enabled ? Color.black.opacity(0.92) : TKTheme.mutedForeground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(enabled ? TKTheme.lime : TKTheme.secondary)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
    }
}

struct TKSecondaryButton: View {
    let title: String
    var systemImage: String?
    var action: () -> Void

    init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(TKTheme.accentInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(TKTheme.secondary)
            .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Icons and rows

struct ToolIconView: View {
    let slug: String
    let category: String
    var size: CGFloat = 42
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = TKCategory.style(category)
        Group {
            if let image = TKArt.toolIcon(slug) {
                Image(tkImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.07)
                    .background(scheme == .dark ? Color.white : style.tint)
            } else {
                Image(systemName: style.symbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(style.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(style.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }
}

struct InputKindBadge: View {
    let kind: InputKind

    private var symbol: String {
        switch kind {
        case .text: return "text.alignleft"
        case .file: return "doc"
        case .files: return "doc.on.doc"
        case .folder: return "folder"
        case .camera: return "camera"
        case .microphone: return "mic"
        case .screen: return "rectangle.dashed"
        case .none: return "bolt"
        }
    }

    private var label: String {
        switch kind {
        case .text: return "Text input"
        case .file: return "File input"
        case .files: return "Multiple files"
        case .folder: return "Folder input"
        case .camera: return "Camera input"
        case .microphone: return "Microphone input"
        case .screen: return "Screen input"
        case .none: return "No input"
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(TKTheme.mutedForeground)
            .padding(5)
            .background(TKTheme.secondary)
            .clipShape(Circle())
            .accessibilityLabel(label)
    }
}

struct ToolRowView: View {
    let spec: ToolSpec
    var showsCategory = false
    var categoryLabel: String?

    var body: some View {
        HStack(spacing: 12) {
            ToolIconView(slug: spec.id, category: spec.category, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(spec.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(TKTheme.foreground)
                    .lineLimit(1)
                Text(spec.description)
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .lineLimit(2)
                if showsCategory, let label = categoryLabel {
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(TKCategory.style(spec.category).accent)
                }
            }
            Spacer(minLength: 6)
            InputKindBadge(kind: spec.input)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TKTheme.mutedForeground.opacity(0.55))
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Category tile

struct CategoryTile: View {
    let category: CategoryMeta

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CategoryArtView(id: category.id, height: 76)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: TKCategory.style(category.id).symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TKCategory.style(category.id).accent)
                    Text(category.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TKTheme.foreground)
                    Spacer(minLength: 4)
                    Text("\(category.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(TKTheme.mutedForeground)
                }
                Text(category.description)
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
        }
        .background(TKTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(category.label), \(category.count) tools")
    }
}

struct CategoryArtView: View {
    let id: String
    var height: CGFloat = 76

    var body: some View {
        Group {
            if let image = TKArt.categoryArt(id) {
                Image(tkImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                TKCategory.style(id).tint
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: - States

struct EmptyStateView: View {
    let art: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            if let image = TKArt.art(art) {
                Image(tkImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(TKTheme.foreground)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(TKTheme.mutedForeground)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .tint(TKTheme.accentInk)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(TKTheme.warning)
            VStack(alignment: .leading, spacing: 5) {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry {
                    Button("Try again", action: retry)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TKTheme.accentInk)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(TKTheme.warningSoft)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ProgressStrip: View {
    let value: Double
    var label: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: min(max(value, 0), 1))
                .tint(TKTheme.accentInk)
            HStack {
                Text(label ?? "Working on this device")
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
                Spacer()
                Text("\(Int((min(max(value, 0), 1)) * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(TKTheme.mutedForeground)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tool progress")
        .accessibilityValue("\(Int((min(max(value, 0), 1)) * 100)) percent")
    }
}

// MARK: - Chips

struct TKSearchField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(TKTheme.mutedForeground)
            TextField(placeholder, text: $text)
                .focused($focused)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .submitLabel(.search)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .accessibilityIdentifier("toolSearch")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(TKTheme.mutedForeground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(TKTheme.secondary)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous)
                .stroke(TKTheme.fieldLine.opacity(0.5), lineWidth: 0.75)
        )
    }
}

struct TKFilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selected ? TKTheme.accentInk : TKTheme.secondary)
                .foregroundStyle(selected ? TKTheme.background : TKTheme.mutedForeground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Haptics

enum TKHaptic {
    static func tap() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
    static func success() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
    static func error() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        #endif
    }
}

extension View {
    func tkCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(TKTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous)
                    .stroke(TKTheme.border, lineWidth: 0.5)
            )
    }
}
