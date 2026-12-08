import AuthenticationServices
import FirebaseAuth
import GoogleSignInSwift
import SwiftUI

struct AccountGate: View {
    @ObservedObject private var account = AccountService.shared
    @AppStorage(AccountService.guestKey) private var offline = false

    var body: some View {
        if account.user != nil || (offline && account.localOwner == nil) {
            ProfileSetupGate()
        } else {
            NavigationStack {
                AccountView(isWelcome: true)
            }
        }
    }
}

struct AccountView: View {
    var isWelcome = false
    @ObservedObject private var account = AccountService.shared
    @AppStorage(AccountService.guestKey) private var offline = false
    @AppStorage(LocalDataReset.pendingKey) private var resetPending = false
    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var deleting = false

    private var hasApple: Bool {
        account.user?.providerData.contains { $0.providerID == "apple.com" } == true
    }
    private var hasGoogle: Bool {
        account.user?.providerData.contains { $0.providerID == "google.com" } == true
    }

    var body: some View {
        Form {
            if isWelcome {
                Section {
                    Text("Welcome to Zindivo").font(.title2.bold())
                    Text("Use Apple or Google to keep one Zindivo account.")
                    if account.localOwner == nil {
                        Text("Signing in associates existing Zindivo records on this device with your account. Health records currently stay on this device.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }

            if let user = account.user {
                Section("Your account") {
                    if let name = user.displayName, !name.isEmpty { Text(name) }
                    if let email = user.email { Text(email) }
                    LabeledContent("Zindivo ID", value: user.uid)
                        .textSelection(.enabled).font(.footnote)
                }
            }

            Section(account.user == nil ? "Sign in" : "Linked sign-in methods") {
                if deleting {
                    Text("Confirm your identity to permanently delete your Zindivo account.")
                    if hasApple {
                        appleButton(operation: .delete)
                    } else {
                        Button("Confirm with Google", role: .destructive) {
                            Task { await account.google(operation: .delete) }
                        }
                    }
                    Button("Cancel", role: .cancel) { deleting = false }
                } else {
                    if hasApple {
                        Label("Apple connected", systemImage: "checkmark.circle")
                    } else {
                        appleButton(operation: account.user == nil ? .signIn : .link)
                    }
                    if hasGoogle {
                        Label("Google connected", systemImage: "checkmark.circle")
                    } else {
                        GoogleSignInButton {
                            Task { await account.google(operation: account.user == nil ? .signIn : .link) }
                        }
                        .accessibilityLabel(account.user == nil ? "Continue with Google" : "Link Google account")
                    }
                }
            }
            .disabled(!account.configured || account.busy)

            if !account.configured {
                Section {
                    Text("Account sign-in is awaiting service configuration. You can use Zindivo on this device in the meantime.")
                        .foregroundStyle(.secondary)
                }
            }
            if account.configured && !account.appleSignInAvailable {
                Section {
                    Text("Apple sign-in is not available yet. You can continue with Google.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if account.busy { ProgressView("Connecting…") }
            if let message = account.message {
                Section { Text(message).foregroundStyle(.secondary) }
            }

            if account.user != nil {
                Section {
                    Button("Sign Out", role: .destructive) { confirmSignOut = true }
                    Button("Delete Zindivo Account", role: .destructive) { confirmDelete = true }
                }
                .disabled(account.busy)
            } else if account.localOwner == nil && isWelcome {
                Section {
                    Button("Continue on this device") { offline = true }
                    Text("You can connect an account later in Settings.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else if isWelcome {
                Section {
                    Text("Sign in to the account that owns this device’s Zindivo records.")
                    Button("Delete local data to switch accounts", role: .destructive) {
                        confirmDelete = true
                    }
                }
            }
        }
        .navigationTitle(isWelcome ? "Zindivo" : "Zindivo Account")
        .alert("Sign out of Zindivo?", isPresented: $confirmSignOut) {
            Button("Sign Out", role: .destructive) { account.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your local records will be locked until you sign in again with the same account.")
        }
        .alert(account.user == nil ? "Delete local Zindivo data?" : "Delete your Zindivo account?",
               isPresented: $confirmDelete) {
            Button("Continue", role: .destructive) {
                if account.user != nil { deleting = true }
                else {
                    resetPending = true
                    MarketCoachService.shared.configure()
                    Task { await ReminderService.shared.refresh() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(account.user == nil
                 ? "Local records and saved connections will be permanently removed after you close and reopen Zindivo."
                 : "You will verify your identity. Your Zindivo sign-in account will be deleted and local records will be removed after you close and reopen the app.")
        }
    }

    private func appleButton(operation: AccountService.Operation) -> some View {
        SignInWithAppleButton(.continue) { request in
            account.prepareApple(request, operation: operation)
        } onCompletion: { result in
            account.finishApple(result)
        }
        .signInWithAppleButtonStyle(.black)
        .frame(height: 48)
        .disabled(!account.appleSignInAvailable)
    }
}
