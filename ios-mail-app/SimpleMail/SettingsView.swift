import SwiftUI

struct SettingsView: View {
    let isOnboarding: Bool
    @Environment(MailStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var provider: Provider = .icloud
    @State private var email = ""
    @State private var username = ""
    @State private var password = ""
    @State private var imapHost = ""
    @State private var imapPort = ""
    @State private var smtpHost = ""
    @State private var smtpPort = ""
    @State private var didLoad = false

    var body: some View {
        Form {
            Section {
                Picker("Provider", selection: $provider) {
                    ForEach(Provider.allCases) { Text($0.name).tag($0) }
                }
            }

            Section {
                TextField("Email address", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Username (if not your email)", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField(keepsExistingPassword ? "Password (leave blank to keep)" : "App password",
                            text: $password)
            } header: {
                Text("Account")
            } footer: {
                Text(provider.passwordHint)
            }

            Section("Incoming mail (IMAP, SSL)") {
                TextField("Server", text: $imapHost)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Port", text: $imapPort)
                    .keyboardType(.numberPad)
            }

            Section {
                TextField("Server", text: $smtpHost)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Port", text: $smtpPort)
                    .keyboardType(.numberPad)
            } header: {
                Text("Outgoing mail (SMTP)")
            } footer: {
                Text("Port 465 uses SSL; any other port uses STARTTLS.")
            }

            if !isOnboarding {
                Section {
                    Button("Sign Out", role: .destructive) {
                        store.signOut()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(isOnboarding ? "Set Up Mail" : "Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isOnboarding {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(!isValid)
            }
        }
        .onChange(of: provider) { applyProvider() }
        .onAppear(perform: load)
    }

    private var keepsExistingPassword: Bool {
        !isOnboarding && store.hasPassword
    }

    private var isValid: Bool {
        !email.trimmed.isEmpty
            && !imapHost.trimmed.isEmpty && Int(imapPort) != nil
            && !smtpHost.trimmed.isEmpty && Int(smtpPort) != nil
            && (!password.isEmpty || keepsExistingPassword)
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if let account = store.account {
            email = account.email
            username = account.username
            imapHost = account.imapHost
            imapPort = String(account.imapPort)
            smtpHost = account.smtpHost
            smtpPort = String(account.smtpPort)
            provider = Provider.detect(imapHost: account.imapHost)
        } else {
            applyProvider()
        }
    }

    private func applyProvider() {
        guard let servers = provider.servers else { return }
        imapHost = servers.imap
        imapPort = String(servers.imapPort)
        smtpHost = servers.smtp
        smtpPort = String(servers.smtpPort)
    }

    private func save() {
        guard let imap = Int(imapPort), let smtp = Int(smtpPort) else { return }
        let account = Account(
            email: email.trimmed,
            username: username.trimmed,
            imapHost: imapHost.trimmed,
            imapPort: imap,
            smtpHost: smtpHost.trimmed,
            smtpPort: smtp
        )
        store.save(account: account, password: password)
        if !isOnboarding { dismiss() }
    }
}
