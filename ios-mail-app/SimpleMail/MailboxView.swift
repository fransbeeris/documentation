import SwiftUI

/// The messages in one folder.
struct MailboxView: View {
    let folder: MailFolder
    @Environment(MailStore.self) private var store
    @State private var showCompose = false

    private var messages: [MessageSummary] { store.messagesByFolder[folder.path] ?? [] }
    private var isLoading: Bool { store.loadingFolders.contains(folder.path) }

    var body: some View {
        List(messages) { message in
            NavigationLink(value: message) {
                MessageRow(message: message, showRecipient: folder.kind.showsRecipient)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if folder.kind != .trash {
                    Button(role: .destructive) {
                        Task { await store.moveToTrash(message) }
                    } label: {
                        Label("Trash", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if messages.isEmpty {
                if isLoading {
                    ProgressView()
                } else {
                    ContentUnavailableView("No Messages", systemImage: folder.icon,
                                           description: Text("Pull down to refresh."))
                }
            }
        }
        .navigationTitle(folder.name)
        .refreshable { await store.refresh(folder: folder.path) }
        .task {
            if store.messagesByFolder[folder.path] == nil { await store.refresh(folder: folder.path) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showCompose = true } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("New message")
            }
        }
        .sheet(isPresented: $showCompose) {
            ComposeView(draft: Draft())
        }
    }
}

struct MessageRow: View {
    let message: MessageSummary
    var showRecipient = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(.blue)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
                .opacity(message.isSeen ? 0 : 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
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

    private var title: String {
        showRecipient ? "To: \(MIME.displayName(from: message.to))" : message.senderName
    }

    private var dateLabel: String {
        guard let date = message.date else { return "" }
        return Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .numeric, time: .omitted)
    }
}
