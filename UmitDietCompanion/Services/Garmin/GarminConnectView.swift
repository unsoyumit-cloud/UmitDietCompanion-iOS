//
//  GarminConnectView.swift
//  UmitDietCompanion
//
//  Created by Ümit Ünsoy on 6.10.2026.
//

import SwiftUI
import WebKit

struct GarminConnectView: View {
    
    @AppStorage(GarminConnectClient.syncEnabledKey) private var syncEnabled = true
    @State private var status =
    "Ready to connect your Garmin account."
    
    @State private var showGarminLogin = false
    @State private var isExchangingToken = false
    @State private var confirmDisconnect = false
    @State private var isDisconnecting = false
    @State private var disconnectFailed = false
    
    var body: some View {
        
        VStack(spacing: 24) {
            
            Image(systemName: "heart.text.square")
                .font(.system(size: 56))
            
            Text("Garmin Connect")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text(status)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            
            // MARK: - Connect Garmin
            
            if GarminConnectClient.shared.isAuthenticated {
                Toggle("Sync Garmin data", isOn: $syncEnabled)
            }
            if GarminConnectClient.shared.isAuthenticated || disconnectFailed {
                Button("Disconnect Garmin", role: .destructive) {
                    confirmDisconnect = true
                }
                .buttonStyle(.bordered)
                .disabled(isExchangingToken || isDisconnecting)
            } else {
                Button {
                    startGarminLogin()
                } label: {
                    Text(
                        isExchangingToken
                        ? "Connecting..."
                        : "Connect Garmin"
                    )
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    isExchangingToken ||
                    isDisconnecting
                )
            }
        }
        .padding(24)
        .navigationTitle("Garmin")
        .onChange(of: syncEnabled) { _, enabled in
            if enabled {
                GarminHistoryScheduler.schedule()
            } else {
                GarminHistoryScheduler.cancel()
            }
        }
        .onAppear {
            updateAuthenticationStatus()
        }
        .alert("Disconnect Garmin?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive) {
                isDisconnecting = true
                let removedCredentials = GarminConnectClient.shared.disconnect()
                updateAuthenticationStatus()
                disconnectFailed = !removedCredentials
                if disconnectFailed {
                    status = "Zindivo couldn’t remove the saved Garmin sign-in. Try disconnecting again."
                }
                Task {
                    await clearGarminWebsiteData()
                    isDisconnecting = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Zindivo will stop Garmin sync. Previously imported records will stay in Zindivo.")
        }
        .sheet(isPresented: $showGarminLogin) {
            GarminLoginWebView { serviceTicket, serviceURL in
                
                showGarminLogin = false
                
                exchangeServiceTicket(
                    serviceTicket: serviceTicket,
                    serviceURL: serviceURL
                )
            }
        }
    }
    
    // MARK: - Authentication Status
    
    private func updateAuthenticationStatus() {
        
        if GarminConnectClient.shared.isAuthenticated {
            
            status =
            "Garmin connected ✓"
            
            print("🔐 Garmin credentials already available.")
            
        } else {
            
            status =
            "Garmin is not connected."
            
            print("🔐 Garmin credentials not available.")
        }
    }
    
    // MARK: - Garmin Authentication
    
    private func startGarminLogin() {
        
        if GarminConnectClient.shared.isAuthenticated {
            
            status =
            "Garmin is already connected ✓\n" +
            "No new login is required."
            
            print("🔐 Garmin already authenticated.")
            return
        }
        
        status =
        "Opening Garmin sign-in..."
        
        showGarminLogin = true
    }
    
    // MARK: - Garmin Token Exchange
    
    private func exchangeServiceTicket(
        serviceTicket: String,
        serviceURL: String
    ) {
        
        status =
        "Getting Garmin access token..."
        
        isExchangingToken = true
        
        print("🎯 Garmin service ticket received.")
        print("🌐 Garmin service URL:", serviceURL)
        print("🎫 Garmin service ticket received.")
        
        Task {
            
            do {
                
                try await GarminConnectClient.shared
                    .exchangeServiceTicket(
                        serviceTicket: serviceTicket,
                        serviceURL: serviceURL
                    )
                
                await MainActor.run {
                    
                    status =
                    "Garmin connected ✓"
                    
                    isExchangingToken = false
                }
                
                UserDefaults.standard.set(true, forKey: GarminConnectClient.syncEnabledKey)
                print("✅ Garmin authentication completed.")
                GarminHistoryScheduler.schedule()
                
            } catch {
                
                await MainActor.run {
                    
                    status =
                    "Could not get Garmin token: " +
                    "\(error.localizedDescription)"
                    
                    isExchangingToken = false
                }
                
                print(
                    "❌ Garmin token exchange error:",
                    error
                )
            }
        }
    }
}

    // MARK: - Garmin Login WebView
    
    private struct GarminLoginWebView: UIViewRepresentable {
        
        let onTicket:
        (_ serviceTicket: String, _ serviceURL: String) -> Void
        
        private let garminLoginURL =
        URL(
            string:
                "https://sso.garmin.com/sso/embed?clientId=GCM_IOS_DARK&locale=en-US&service=https%3A%2F%2Fmobile.integration.garmin.com%2Fgcm%2Fios"
        )!
        
        func makeCoordinator() -> Coordinator {
            Coordinator(onTicket: onTicket)
        }
        
        func makeUIView(
            context: Context
        ) -> WKWebView {
            
            let configuration =
            WKWebViewConfiguration()
            
            configuration.websiteDataStore =
            WKWebsiteDataStore.nonPersistent()
            
            let webView =
            WKWebView(
                frame: .zero,
                configuration: configuration
            )
            
            webView.navigationDelegate =
            context.coordinator
            
            webView.allowsBackForwardNavigationGestures =
            true
            
            print("🌐 Opening Garmin SSO:")
            print(garminLoginURL.absoluteString)
            
            webView.load(
                URLRequest(
                    url: garminLoginURL
                )
            )
            
            return webView
        }
        
        func updateUIView(
            _ webView: WKWebView,
            context: Context
        ) {
        }
        
        final class Coordinator:
            NSObject,
            WKNavigationDelegate {
            
            private let onTicket:
            (
                _ serviceTicket: String,
                _ serviceURL: String
            ) -> Void
            
            private var ticketHandled = false
            
            init(
                onTicket:
                @escaping (
                    _ serviceTicket: String,
                    _ serviceURL: String
                ) -> Void
            ) {
                self.onTicket = onTicket
            }
            
            // MARK: Navigation
            
            func webView(
                _ webView: WKWebView,
                decidePolicyFor navigationAction:
                WKNavigationAction,
                decisionHandler:
                @escaping (
                    WKNavigationActionPolicy
                ) -> Void
            ) {
                
                guard
                    let url =
                        navigationAction.request.url
                        else {
                    decisionHandler(.allow)
                    return
                }
                
                print("🌐 Garmin navigation:")
                print(url.absoluteString)
                
                if let result =
                    extractServiceTicket(
                        from: url
                    ) {
                    
                    guard !ticketHandled else {
                        decisionHandler(.cancel)
                        return
                    }
                    
                    ticketHandled = true
                    
                    print(
                        "🎯 GARMIN SERVICE TICKET FOUND"
                    )
                    
                    print(
                        "🌐 serviceUrl:",
                        result.serviceURL
                    )
                    
                    print(
                        "🎫 Garmin service ticket captured."
                    )
                    
                    decisionHandler(.cancel)
                    
                    DispatchQueue.main.async {
                        
                        self.onTicket(
                            result.serviceTicket,
                            result.serviceURL
                        )
                    }
                    
                    return
                }
                
                decisionHandler(.allow)
            }
            
            func webView(
                _ webView: WKWebView,
                didFinish navigation:
                WKNavigation!
            ) {
                
                guard
                    let url = webView.url
                        else {
                    return
                }
                
                print(
                    "✅ Garmin page loaded:"
                )
                
                print(
                    url.absoluteString
                )
            }
            
            func webView(
                _ webView: WKWebView,
                didFail navigation:
                WKNavigation!,
                withError error: Error
            ) {
                
                print(
                    "❌ Garmin WebView navigation failed:",
                    error
                )
            }
            
            func webView(
                _ webView: WKWebView,
                didFailProvisionalNavigation:
                WKNavigation!,
                withError error: Error
            ) {
                
                print(
                    "❌ Garmin WebView provisional navigation failed:",
                    error
                )
            }
            
            // MARK: Ticket Parsing
            
            private func extractServiceTicket(
                from url: URL
            ) -> (
                serviceTicket: String,
                serviceURL: String
            )? {
                
                guard
                    let components =
                        URLComponents(
                            url: url,
                            resolvingAgainstBaseURL: false
                        )
                        else {
                    return nil
                }
                
                let queryItems =
                components.queryItems ?? []
                
                let ticket =
                queryItems.first(
                    where: {
                        $0.name == "ticket" ||
                        $0.name == "serviceTicket"
                    }
                )?.value
                
                guard
                    let serviceTicket = ticket,
                    !serviceTicket.isEmpty
                        else {
                    return nil
                }
                
                let serviceURL =
                queryItems.first(
                    where: {
                        $0.name == "serviceUrl"
                    }
                )?.value
                ?? "https://sso.garmin.com/sso/embed"
                
                return (
                    serviceTicket: serviceTicket,
                    serviceURL: serviceURL
                )
            }
        }
    }
    
    // MARK: - Preview
    
    #Preview {
        
        NavigationStack {
            GarminConnectView()
        }
    }

