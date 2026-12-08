import AuthenticationServices
import Combine
import CryptoKit
import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import Security
import SwiftUI

@MainActor
final class AccountService: ObservableObject {
    static let shared = AccountService()
    static let localOwnerKey = "account.localOwner"
    static let guestKey = "account.continueOffline"

    @Published private(set) var user: FirebaseAuth.User?
    @Published private(set) var busy = false
    @Published private(set) var configured = false
    @Published var message: String?
    private var listener: AuthStateDidChangeListenerHandle?
    private var nonce: String?
    private var operation: Operation = .signIn

    enum Operation { case signIn, link, delete }

    // Enable only after the Apple provider and signing entitlement are configured.
    var appleSignInAvailable: Bool {
        configured && Bundle.main.object(forInfoDictionaryKey: "ZindivoAppleSignInEnabled") as? Bool == true
    }

    var displayName: String { user?.displayName ?? "" }

    var localOwner: String? { UserDefaults.standard.string(forKey: Self.localOwnerKey) }

    var canUseLocalData: Bool {
        !UserDefaults.standard.bool(forKey: OnboardingState.pendingConnectionsKey) &&
            (localOwner == nil || user?.uid == localOwner)
    }

    private init() {}

    func configure() {
        guard !configured,
              let url = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist"),
              let options = FirebaseOptions(contentsOfFile: url.path),
              options.bundleID == Bundle.main.bundleIdentifier else { return }
        if FirebaseApp.app() == nil { FirebaseApp.configure(options: options) }
        configured = true
        listener = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                // A provider session alone never authorizes access to another
                // account's existing local records.
                guard let current = Auth.auth().currentUser else { self.user = nil; return }
                guard self.localOwner == current.uid else {
                    self.user = nil
                    return
                }
                self.user = current
            }
        }
        if let current = Auth.auth().currentUser, localOwner == current.uid {
            user = current
        }
    }

    func prepareApple(_ request: ASAuthorizationAppleIDRequest, operation: Operation) {
        guard appleSignInAvailable, !busy else { return }
        busy = true
        message = nil
        self.operation = operation
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            message = "Couldn’t start sign-in. Please try again."
            busy = false
            return
        }
        let rawNonce = bytes.map { String(format: "%02x", $0) }.joined()
        nonce = rawNonce
        request.nonce = SHA256.hash(data: Data(rawNonce.utf8)).map { String(format: "%02x", $0) }.joined()
        request.requestedScopes = [.fullName, .email]
    }

    func finishApple(_ result: Result<ASAuthorization, Error>) {
        let rawNonce = nonce
        let action = operation
        nonce = nil
        Task {
            defer { busy = false }
            do {
                let authorization = try result.get()
                guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
                      let data = apple.identityToken, let token = String(data: data, encoding: .utf8),
                      let rawNonce else { throw AccountError.invalidResponse }
                let credential = OAuthProvider.appleCredential(withIDToken: token,
                                                               rawNonce: rawNonce,
                                                               fullName: apple.fullName)
                try await complete(credential, operation: action, appleCode: apple.authorizationCode)
            } catch {
                show(error)
            }
        }
    }

    func google(operation: Operation = .signIn) async {
        guard configured, !busy else { return }
        guard let clientID = FirebaseApp.app()?.options.clientID,
              let presenter = presenter() else {
            message = "Google sign-in configuration is incomplete."
            return
        }
        let scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        guard types.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains(scheme) == true }) else {
            message = "Google sign-in needs its callback URL configured in Xcode."
            return
        }
        busy = true
        message = nil
        defer { busy = false }
        do {
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let token = result.user.idToken?.tokenString else { throw AccountError.invalidResponse }
            let credential = GoogleAuthProvider.credential(withIDToken: token,
                                                           accessToken: result.user.accessToken.tokenString)
            try await complete(credential, operation: operation)
        } catch {
            show(error)
        }
    }

    private func complete(_ credential: AuthCredential, operation: Operation, appleCode: Data? = nil) async throws {
        switch operation {
        case .signIn:
            let result = try await Auth.auth().signIn(with: credential)
            if let owner = localOwner, owner != result.user.uid {
                try Auth.auth().signOut()
                GIDSignIn.sharedInstance.signOut()
                throw AccountError.differentOwner
            }
            // The sign-in screen discloses association of this device's records.
            UserDefaults.standard.set(result.user.uid, forKey: Self.localOwnerKey)
            UserDefaults.standard.set(false, forKey: Self.guestKey)
            user = result.user
        case .link:
            guard let user, user.uid == localOwner else { throw AccountError.invalidResponse }
            let result = try await user.link(with: credential)
            self.user = result.user
            message = "Your sign-in method is now linked to this Zindivo account."
        case .delete:
            guard let user, user.uid == localOwner else { throw AccountError.invalidResponse }
            _ = try await user.reauthenticate(with: credential)
            // Linked Apple access must also be revoked. The UI selects Apple
            // reauthentication whenever this account has an Apple provider.
            if user.providerData.contains(where: { $0.providerID == "apple.com" }) {
                guard let appleCode, let code = String(data: appleCode, encoding: .utf8) else {
                    throw AccountError.invalidResponse
                }
                try await Auth.auth().revokeToken(withAuthorizationCode: code)
            }
            try await user.delete()
            GIDSignIn.sharedInstance.signOut()
            self.user = nil
            UserDefaults.standard.set(true, forKey: LocalDataReset.pendingKey)
            MarketCoachService.shared.configure()
            await ReminderService.shared.refresh()
        }
    }

    func signOut() {
        guard configured, !busy else { return }
        do {
            try Auth.auth().signOut()
            GIDSignIn.sharedInstance.signOut()
            UserDefaults.standard.set(false, forKey: Self.guestKey)
            user = nil
            GarminHistoryScheduler.cancel()
            MarketCoachService.shared.configure()
            Task { await ReminderService.shared.refresh() }
        } catch { show(error) }
    }

    func clearLocalSession() throws {
        guard configured else { return }
        try Auth.auth().signOut()
        GIDSignIn.sharedInstance.signOut()
        user = nil
    }

    private func show(_ error: Error) {
        let nsError = error as NSError
        if (error as? ASAuthorizationError)?.code == .canceled ||
            (nsError.domain == kGIDSignInErrorDomain && nsError.code == -5) { return }
        if let local = error as? AccountError { message = local.localizedDescription }
        else { message = "Sign-in couldn’t be completed. Please try again. \(error.localizedDescription)" }
    }

    private func presenter() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var controller = scenes.first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        return controller
    }
}

private enum AccountError: LocalizedError {
    case invalidResponse, differentOwner

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "The sign-in response couldn’t be verified. Please try again."
        case .differentOwner:
            return "This device contains another Zindivo account’s records. Sign in to that account, or delete the local Zindivo data before switching accounts."
        }
    }
}
