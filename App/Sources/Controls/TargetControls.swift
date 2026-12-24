import AppKit
import SwiftUI

enum TargetControl {
    static let minHeight: CGFloat = 44
}

// Native menus, pickers and checkboxes ignore a sized label and stay about 24 pt tall,
// so the Target* controls draw their own chrome.
struct TargetMenu<Content: View, Label: View>: View {
    var isSelected = false
    @ViewBuilder var content: Content
    @ViewBuilder var label: Label

    var body: some View {
        Menu {
            content
        } label: {
            label
        }
        .menuIndicator(.hidden)
        .buttonStyle(TargetMenuButtonStyle(isSelected: isSelected))
    }
}

extension TargetMenu where Label == Text {
    init(_ title: String, isSelected: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(isSelected: isSelected, content: content, label: { Text(title) })
    }
}

struct TargetOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var id: Value { value }

    init(_ value: Value, _ title: String) {
        self.value = value
        self.title = title
    }
}

struct TargetPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [TargetOption<Value>]

    private var selectedTitle: String {
        options.first { $0.value == selection }?.title ?? ""
    }

    var body: some View {
        TargetMenu {
            Picker(title, selection: $selection) {
                ForEach(options) { Text($0.title).tag($0.value) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(selectedTitle).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel(title)
        .accessibilityValue(selectedTitle)
    }
}

struct TargetMenuButtonStyle: ButtonStyle {
    var isSelected = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label
                .font(Theme.font(size: 15, weight: .semibold))
                .lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: TargetControl.minHeight)
        .foregroundStyle(Theme.color(isSelected ? .cream : .ink))
        .background(Theme.color(isSelected ? .navy : .inputWhite), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10).stroke(Theme.color(isSelected ? .navy : .fieldLine), lineWidth: 2)
        )
        .opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.5)
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct TargetToggle: View {
    enum Appearance { case checkbox, chip }

    let title: String
    @Binding var isOn: Bool
    var appearance: Appearance = .checkbox

    init(_ title: String, isOn: Binding<Bool>, appearance: Appearance = .checkbox) {
        self.title = title
        _isOn = isOn
        self.appearance = appearance
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .toggleStyle(TargetToggleStyle(appearance: appearance))
    }
}

struct TargetToggleStyle: ToggleStyle {
    var appearance: TargetToggle.Appearance = .checkbox
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            switch appearance {
            case .checkbox:
                HStack(spacing: 10) {
                    Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square").font(.system(size: 22))
                        .foregroundStyle(Theme.color(configuration.isOn ? .navy : .fieldLine))
                        .accessibilityHidden(true)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .frame(minHeight: TargetControl.minHeight)
                .contentShape(Rectangle())
            case .chip:
                configuration.label
                    .font(Theme.font(size: 15, weight: configuration.isOn ? .bold : .semibold))
                    .padding(.horizontal, 18)
                    .frame(minHeight: TargetControl.minHeight)
                    .foregroundStyle(Theme.color(configuration.isOn ? .cream : .ink))
                    .background(configuration.isOn ? Theme.color(.navy) : Color.clear, in: Capsule())
                    .overlay(
                        Capsule().stroke(Theme.color(configuration.isOn ? .navy : .fieldLine), lineWidth: 2)
                    )
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

struct TargetDisclosure<Label: View, Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @ViewBuilder var label: Label
    @State private var expanded = false
    private var symbol: String { expanded ? "chevron.down" : "chevron.right" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 12, weight: .bold))
                        .frame(width: 14)
                        .accessibilityHidden(true)
                    label
                }
            }
            .buttonStyle(TargetRowButtonStyle())
            .accessibilityLabel(title)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                content.padding(.leading, 22)
            }
        }
    }
}

struct TargetRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minHeight: TargetControl.minHeight)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct TargetLinkButtonStyle: ButtonStyle {
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(size: 16, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .underline()
            .foregroundStyle(Theme.color(destructive ? .red : .link))
            .padding(.horizontal, 8)
            .frame(minWidth: TargetControl.minHeight, minHeight: TargetControl.minHeight)
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.5)
            .contentShape(Rectangle())
    }
}

// A native text field is only as tall as its text; behind a padded field this hands clicks
// in the padding to the field.
struct TextFieldHitArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { HitView() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class HitView: NSView {
        override func mouseDown(with event: NSEvent) {
            guard let window, let field = field(in: window.contentView) else {
                return super.mouseDown(with: event)
            }
            if field.currentEditor() == nil { window.makeFirstResponder(field) }
        }

        func field(in view: NSView?) -> NSTextField? {
            guard let view else { return nil }
            if let field = view as? NSTextField, field.isEditable, contains(field) { return field }
            return view.subviews.lazy.compactMap { self.field(in: $0) }.first
        }

        func contains(_ field: NSTextField) -> Bool {
            let frame = convert(field.bounds, from: field)
            return bounds.contains(CGPoint(x: frame.midX, y: frame.midY))
        }
    }
}

extension View {
    func targetTextFieldArea() -> some View {
        background(TextFieldHitArea())
    }
}
