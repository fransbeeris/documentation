import SwiftUI

struct ComposeView: View {
    @Environment(MailStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Draft
    @State private var isSending = false
    @State private var sendError: String?

    init(draft: Draft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("To", text: $draft.to)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Subject", text: $draft.subject)
                TextEditor(text: $draft.body)
                    .frame(minHeight: 300)
            }
            .navigationTitle(draft.inReplyTo == nil ? "New Message" : "Reply")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("Send") { Task { await send() } }
                            .disabled(draft.to.trimmed.isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
            .alert("Couldn't Send", isPresented: Binding(
                get: { sendError != nil },
                set: { if !$0 { sendError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(sendError ?? "")
            }
        }
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            try await store.send(draft)
            dismiss()
        } catch {
            sendError = error.localizedDescription
        }
    }
}
