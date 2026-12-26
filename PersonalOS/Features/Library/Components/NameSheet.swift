import SwiftUI

/// A name that is asked for: for something new or to rename something.
struct NameRequest: Identifiable {
    let id = UUID()
    let title: String
    var name = ""
    let problem: (String) -> NameProblem?
    let onSave: (String) -> Void
}

struct NameSheet: View {
    let request: NameRequest

    @State private var name: String
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(request: NameRequest) {
        self.request = request
        _name = State(initialValue: request.name)
    }

    private var problem: NameProblem? { request.problem(name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(request.title)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 8) {
                TextField("Name", text: $name)
                    .submitLabel(.done)
                    .focused($isFocused)
                    .onSubmit(save)
                    .padding(.horizontal, 16)
                    .frame(height: 48)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 16, style: .continuous))
                    .accessibilityIdentifier("name-field")
                // Always takes its line, so that the sheet does not jump while typing.
                Text(problem?.message ?? " ")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(problem?.message == nil)
                    .accessibilityIdentifier("name-problem")
            }

            HStack {
                Button("Abbrechen", role: .cancel) { dismiss() }
                    .buttonStyle(.glass)
                Spacer()
                Button("Sichern", action: save)
                    .buttonStyle(.glassProminent)
                    .disabled(problem != nil)
                    .accessibilityIdentifier("name-save")
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 440)
        .presentationSizing(.fitted)
        .task { isFocused = true }
    }

    private func save() {
        guard problem == nil else { return }
        withAnimation(.pageChange) { request.onSave(name) }
        dismiss()
    }
}

#Preview("Name") {
    NameSheet(request: NameRequest(title: "Neue Aktivität", problem: { $0.isEmpty ? .empty : .taken }, onSave: { _ in }))
}
