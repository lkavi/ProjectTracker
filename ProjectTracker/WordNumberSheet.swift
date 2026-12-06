import SwiftUI

/// A small sheet with one whole-number field, used for setting a word target
/// and for logging a stage's current word count.
struct WordNumberSheet: View {
    let title: String
    let fieldLabel: String
    let footer: String
    let saveTitle: String
    let onSave: (Int) -> Void

    @State private var text: String
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(title: String, fieldLabel: String, footer: String, saveTitle: String = "Save",
         initial: Int?, onSave: @escaping (Int) -> Void) {
        self.title = title
        self.fieldLabel = fieldLabel
        self.footer = footer
        self.saveTitle = saveTitle
        self.onSave = onSave
        _text = State(initialValue: initial.map(String.init) ?? "")
    }

    private var value: Int? { WordNumberSheet.parse(text) }

    /// Accepts "8000", "8,000" or "8 000".
    static func parse(_ text: String) -> Int? {
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty, digits.count <= 9 else { return nil }
        return Int(digits)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(fieldLabel, text: $text)
                        .focused($focused)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .onSubmit(save)
                        .accessibilityIdentifier("word-number-field")
                } footer: {
                    Text(footer)
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveTitle, action: save)
                        .disabled(value == nil)
                        .accessibilityIdentifier("word-number-save-button")
                }
            }
            .keyboardDismissToolbar()
            .onAppear { focused = true }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(minWidth: 380, minHeight: 220)
        #endif
    }

    private func save() {
        guard let value else { return }
        onSave(value)
        dismiss()
    }
}
