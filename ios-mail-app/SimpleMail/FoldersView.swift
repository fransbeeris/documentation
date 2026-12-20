import SwiftUI

/// The signed-in app: Mailboxes at the root, opening straight into the Inbox (like Apple Mail).
struct MailRootView: View {
    @Environment(MailStore.self) private var store
    @State private var path = NavigationPath([MailFolder.inbox])

    var body: some View {
        NavigationStack(path: $path) {
            FoldersView()
                .navigationDestination(for: MailFolder.self) { folder in
                    MailboxView(folder: folder)
                }
                .navigationDestination(for: MessageSummary.self) { message in
                    MessageView(summary: message)
                }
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

/// All folders on the server as an indented tree. Folders with subfolders can be collapsed.
struct FoldersView: View {
    @Environment(MailStore.self) private var store
    @State private var collapsed: Set<String> = []
    @State private var showCompose = false
    @State private var showSettings = false

    /// Folders whose parents are all expanded.
    private var visibleFolders: [MailFolder] {
        store.folders.filter { folder in !folder.ancestors.contains(where: collapsed.contains) }
    }

    var body: some View {
        List {
            if store.folders.isEmpty {
                // Until the folder list arrives, the Inbox is always there.
                NavigationLink(value: MailFolder.inbox) {
                    row(for: MailFolder.inbox)
                }
                if store.isLoadingFolderList {
                    HStack {
                        ProgressView()
                        Text("Loading folders…").foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(visibleFolders) { folder in
                if folder.selectable {
                    NavigationLink(value: folder) { row(for: folder) }
                } else {
                    row(for: folder).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Mailboxes")
        .refreshable { await store.refreshFolders() }
        .task {
            if store.folders.isEmpty { await store.refreshFolders() }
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
    }

    private func row(for folder: MailFolder) -> some View {
        HStack(spacing: 8) {
            if folder.hasChildren {
                Button {
                    withAnimation { toggle(folder) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(collapsed.contains(folder.path) ? 0 : 90))
                        .frame(width: 16, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(collapsed.contains(folder.path) ? "Expand \(folder.name)" : "Collapse \(folder.name)")
            } else {
                Color.clear.frame(width: 16, height: 1)
            }
            Image(systemName: folder.icon)
                .foregroundStyle(.tint)
                .frame(width: 24)
            Text(folder.name)
        }
        .padding(.leading, CGFloat(folder.depth) * 20)
    }

    private func toggle(_ folder: MailFolder) {
        if collapsed.contains(folder.path) {
            collapsed.remove(folder.path)
        } else {
            collapsed.insert(folder.path)
        }
    }
}
