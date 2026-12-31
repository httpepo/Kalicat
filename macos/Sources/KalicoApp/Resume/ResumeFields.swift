import KalicoCore
import SwiftUI

struct ResumeTextField: View, @MainActor Equatable {
    let title: String
    let field: ResumeField
    let text: ResumePart<String>
    var prompt: String?
    var help: String?

    init(
        _ title: String, _ field: ResumeField, _ text: ResumePart<String>, prompt: String? = nil, help: String? = nil,
    ) {
        self.title = title
        self.field = field
        self.text = text
        self.prompt = prompt
        self.help = help
    }

    var body: some View {
        FormField(title: title, field: field, text: text.binding, prompt: prompt, help: help)
    }
}

struct ResumeProse: View, @MainActor Equatable {
    let title: String
    let field: ResumeField
    let text: ResumePart<String>

    init(_ title: String, _ field: ResumeField, _ text: ResumePart<String>) {
        self.title = title
        self.field = field
        self.text = text
    }

    var body: some View {
        TextField(title, text: text.binding, prompt: Text(title), axis: .vertical)
            .labelsHidden()
            .multilineTextAlignment(.leading)
            .followsFocus(field)
    }
}

struct ResumeYearsField: View {
    let title: String
    let field: ResumeField
    let years: ResumePart<Double?>
    let help: String

    init(_ title: String, _ field: ResumeField, _ years: ResumePart<Double?>, help: String) {
        self.title = title
        self.field = field
        self.years = years
        self.help = help
    }

    var body: some View {
        YearsInput(years: years.binding, isWhole: true) {
            FormField(title: title, field: field, text: $0, help: help)
        }
    }
}

struct CompactField: View, @MainActor Equatable {
    let title: String
    let field: ResumeField
    let text: ResumePart<String>

    init(_ title: String, _ field: ResumeField, _ text: ResumePart<String>) {
        self.title = title
        self.field = field
        self.text = text
    }

    var body: some View {
        TrailingField(title: title, field: field, text: text.binding)
    }
}

struct CompactYearsField: View {
    let field: ResumeField
    let years: ResumePart<Double?>

    init(_ field: ResumeField, _ years: ResumePart<Double?>) {
        self.field = field
        self.years = years
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            YearsInput(years: years.binding, isWhole: false) {
                TrailingField(title: "Anos", field: field, text: $0)
                    .frame(width: 40)
            }
            if let years = years.value {
                Text(years == 1 ? "ano" : "anos")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct FormField: View {
    let title: String
    let field: ResumeField
    @Binding var text: String
    var prompt: String?
    var help: String?

    var body: some View {
        TextField(text: $text, prompt: prompt.map { Text($0) }) {
            Text(title)
            if let help {
                Text(help)
            }
        }
        .followsFocus(field)
    }
}

private struct TrailingField: View {
    let title: String
    let field: ResumeField
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text, prompt: Text(title))
            .labelsHidden()
            .textFieldStyle(.plain)
            .multilineTextAlignment(.trailing)
            .foregroundStyle(.secondary)
            .followsFocus(field)
    }
}

private struct YearsInput<Field: View>: View {
    @Binding var years: Double?
    let isWhole: Bool
    @ViewBuilder let field: (Binding<String>) -> Field
    @State private var text = ""

    var body: some View {
        field($text)
            .onChange(of: text) { old, new in
                guard new != YearsText.text(years) else { return }
                if let typed = YearsText(new, isWhole: isWhole) {
                    years = typed.years
                } else {
                    text = old
                }
            }
            .onChange(of: years, initial: true) {
                if YearsText(text)?.years != years {
                    text = YearsText.text(years)
                }
            }
    }
}

private struct FocusFollower: ViewModifier {
    let field: ResumeField
    @Environment(ResumeModel.self) private var resume
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onChange(of: isFocused) {
                if isFocused {
                    resume.focus = field
                } else if resume.focus == field {
                    resume.focus = nil
                }
            }
            .onChange(of: resume.focus == field) { _, isWanted in
                if isWanted {
                    isFocused = true
                }
            }
            .onAppear {
                if resume.focus == field {
                    Task { isFocused = true }
                }
            }
            .onDisappear {
                if resume.focus == field {
                    resume.focus = nil
                }
            }
    }
}

extension View {
    func followsFocus(_ field: ResumeField) -> some View {
        modifier(FocusFollower(field: field)).id(field)
    }
}
