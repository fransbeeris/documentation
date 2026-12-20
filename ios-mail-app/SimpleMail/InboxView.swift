import SwiftUI

struct InboxView: View {
    @Environment(MailStore.self) private var store
    @State private var showCompose = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List(store.messages) { message in
                NavigationLink(value: message) {
                    MessageRow(message: message)
                }
            }
            .listStyle(.plain)
            .overlay {
                if store.messages.isEmpty {
                    if store.isLoading {
                        ProgressView()
                    } else {
                        ContentUnavailableView("No Messages", systemImage: "tray",
                                               description: Text("Pull down to refresh."))
                    }
                }
            }
            .navigationTitle("Inbox")
            .navigationDestination(for: MessageSummary.self) { message in
                MessageView(summary: message)
            }
            .refreshable { await store.refresh() }
            .task {
                if store.messages.isEmpty { await store.refresh() }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Account settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCompose = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("New message")
                }
            }
            .sheet(isPresented: $showCompose) {
                ComposeView(draft: Draft())
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack { SettingsView(isOnboarding: false) }
            }
            .alert("Couldn't Load Mail", isPresented: Binding(
                get: { store.errorMessage != nil },
                set: { if !$0 { store.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
        }
    }
}

struct MessageRow: View {
    let message: MessageSummary

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(.blue)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
                .opacity(message.isSeen ? 0 : 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(message.senderName)
                        .fontWeight(message.isSeen ? .regular : .semibold)
                        .lineLimit(1)
                    Spacer()
                    Text(dateLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(message.subject)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    private var dateLabel: String {
        guard let date = message.date else { return "" }
        return Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .numeric, time: .omitted)
    }
}
