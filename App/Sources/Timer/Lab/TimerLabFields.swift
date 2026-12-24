import SwiftUI

struct LabTextField: View {
    let label: String
    let model: TimerLabModel
    let field: String
    @Binding var text: String
    var prompt = ""
    var mono = false

    var body: some View {
        let problem = model.message(for: field)
        RosterFieldLabel(label: label) {
            TextField(prompt, text: $text)
                .font(mono ? Theme.monoFont(size: 15) : Theme.font(size: 16))
                .rosterField(invalid: problem != nil)
                .accessibilityLabel(label)
            if let problem {
                Text(problem)
                    .font(Theme.font(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.color(.red))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension Binding where Value == String? {
    var orEmpty: Binding<String> {
        Binding<String>(
            get: { wrappedValue ?? "" },
            set: { wrappedValue = $0.isEmpty ? nil : $0 })
    }
}

extension TimerLabModel {
    func intText(_ field: String, _ value: Binding<Int>) -> Binding<String> {
        Binding(
            get: { self.integerText(field, value.wrappedValue) },
            set: { text in self.setInteger(field, text) { value.wrappedValue = $0 } })
    }

    func optionalIntText(_ field: String, _ value: Binding<Int?>) -> Binding<String> {
        Binding(
            get: { self.integerText(field, value.wrappedValue) },
            set: { text in self.setOptionalInteger(field, text) { value.wrappedValue = $0 } })
    }
}

struct LabSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(Theme.font(size: 13, weight: .bold))
                .foregroundStyle(Theme.color(.inkMuted))
            content
        }
    }
}
