import SwiftUI

/// Controlled option field. The parent owns `values`, so Reset and preset
/// changes always reach the visible controls.
struct OptionField: View {
    let opt: OptionSpec
    @Binding var values: [String: OptionValue]
    var unavailableValues: Set<String> = []
    var onChange: () -> Void

    private var current: OptionValue? {
        values[opt.key] ?? opt.default
    }

    private var text: Binding<String> {
        Binding(
            get: { current?.stringValue ?? "" },
            set: { values[opt.key] = .string($0); onChange() }
        )
    }

    private var number: Binding<Double> {
        Binding(
            get: { current?.doubleValue ?? opt.min ?? 0 },
            set: { values[opt.key] = .number($0); onChange() }
        )
    }

    private var flag: Binding<Bool> {
        Binding(
            get: { current?.boolValue ?? false },
            set: { values[opt.key] = .bool($0); onChange() }
        )
    }

    private var chosen: Binding<String> {
        Binding(
            get: { current?.stringValue ?? opt.default?.stringValue ?? "" },
            set: { values[opt.key] = .string($0); onChange() }
        )
    }

    private var color: Binding<Color> {
        Binding(
            get: { Color(tkHexString: current?.stringValue ?? "") ?? .gray },
            set: { values[opt.key] = .string($0.tkHexString); onChange() }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if opt.type != "boolean" {
                Text(opt.label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(TKTheme.foreground)
            }
            field
                .accessibilityIdentifier("option." + opt.key)
                .accessibilityLabel(opt.label)
            if let help = opt.help, !help.isEmpty {
                Text(help)
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if opt.options?.contains(where: { unavailableValues.contains($0.value) }) == true {
                Text("WebP encoding is not available on this device. Choose PNG, JPEG, or GIF.")
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var field: some View {
        switch opt.type {
        case "boolean":
            Toggle(opt.label, isOn: flag)
                .tint(TKTheme.accentInk)

        case "select":
            let choices = (opt.options ?? []).filter { !unavailableValues.contains($0.value) }
            if choices.count <= 3 {
                Picker(opt.label, selection: chosen) {
                    ForEach(choices, id: \.value) { choice in
                        Text(choice.label).tag(choice.value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .tint(TKTheme.accentInk)
            } else {
                Picker(opt.label, selection: chosen) {
                    ForEach(choices, id: \.value) { choice in
                        Text(choice.label).tag(choice.value)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(TKTheme.accentInk)
            }

        case "range":
            let lo = opt.min ?? 0
            let hi = opt.max ?? 100
            if lo < hi {
                HStack(spacing: 10) {
                    Slider(value: number, in: lo...hi)
                        .tint(TKTheme.accentInk)
                    TextField("", value: number, format: .number)
                        .multilineTextAlignment(.trailing)
                        .font(.subheadline.monospacedDigit())
                        .frame(width: 72)
                        .textFieldStyle(.roundedBorder)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
            } else {
                TextField(opt.placeholder ?? opt.label, value: number, format: .number)
                    .textFieldStyle(.roundedBorder)
            }

        case "number":
            TextField(opt.placeholder ?? opt.label, value: number, format: .number)
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif

        case "color":
            HStack(spacing: 10) {
                ColorPicker(opt.label, selection: color, supportsOpacity: false)
                    .labelsHidden()
                TextField("#000000", text: text)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }

        case "password":
            SecureField(opt.placeholder ?? opt.label, text: text)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif

        case "textarea":
            TextEditor(text: text)
                .font(.body)
                .frame(minHeight: 90)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(TKTheme.muted)
                .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous)
                        .stroke(TKTheme.fieldLine, lineWidth: 0.75)
                )

        default:
            TextField(opt.placeholder ?? opt.label, text: text)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
        }
    }
}
