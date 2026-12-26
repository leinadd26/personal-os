import SwiftUI

/// Turns a day into a new template or lets it replace an existing one. The day itself is only read.
struct SaveTemplateSheet: View {
    let items: [PlanItem]

    @State private var name = ""
    @State private var target: DayTemplate?
    @State private var targetHasDraft = false
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let problem = library.templateNameProblem(name)
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .submitLabel(.done)
                        .onSubmit(create)
                        .accessibilityIdentifier("template-name")
                    Button("Neue Vorlage sichern", action: create)
                        .disabled(problem != nil)
                        .accessibilityIdentifier("template-create")
                } header: {
                    Text("Neue Vorlage")
                } footer: {
                    if let message = problem?.message { Text(message) }
                }

                let templates = library.templates()
                if !templates.isEmpty {
                    Section("Bestehende Vorlage aktualisieren") {
                        ForEach(templates) { template in
                            Button { ask(template) } label: {
                                HStack {
                                    Text(template.name)
                                    Spacer()
                                    Text(String.blockCount(template.blockCount))
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("update-\(template.name)")
                        }
                    }
                }
            }
            .navigationTitle("Als Vorlage speichern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                        .accessibilityIdentifier("template-cancel")
                }
            }
            .alert(
                target.map { "„\($0.name)“ ersetzen?" } ?? "",
                isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
                presenting: target
            ) { template in
                Button(targetHasDraft ? "Ersetzen und Entwurf verwerfen" : "Vorlage ersetzen", role: .destructive) {
                    library.updateTemplate(template.id, items: items)
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { template in
                if targetHasDraft {
                    Text("Für „\(template.name)“ gibt es in der Bibliothek noch ungespeicherte Änderungen. Sie gehen verloren, wenn du die Vorlage jetzt durch diesen Plan ersetzt.")
                } else {
                    Text("Der Inhalt der Vorlage „\(template.name)“ wird durch diesen Plan ersetzt. Bereits geplante Tage bleiben unverändert.")
                }
            }
        }
    }

    private func create() {
        guard library.addTemplate(name, items: items) != nil else { return }
        dismiss()
    }

    private func ask(_ template: DayTemplate) {
        targetHasDraft = library.hasUnsavedDraft(of: template.id)
        target = template
    }
}

#Preview("Als Vorlage speichern") {
    SaveTemplateSheet(items: DayPlan.sample().items)
        .environment(LibraryStore())
}
