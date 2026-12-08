import SwiftUI
import Combine
import CoreLocation
import MapKit
import UserNotifications

@MainActor
final class MarketCoachService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = MarketCoachService()
    static let enabledKey = "marketCoach.enabled"
    private let manager = CLLocationManager()
    private let lastSentKey = "marketCoach.lastSent"
    @Published private(set) var status = ""
    private var anchor: CLLocation?
    private var arrivedAt: Date?
    private var lastSearch: Date?
    private var searching = false
    private var generation = 0
    private var dwellCheck: Task<Void, Never>?

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 50
    }

    private var enabled: Bool {
        AccountService.shared.canUseLocalData &&
            UserDefaults.standard.bool(forKey: Self.enabledKey) &&
            !UserDefaults.standard.bool(forKey: LocalDataReset.pendingKey)
    }

    func configure(askPermission: Bool = false) {
        generation += 1
        if !enabled {
            manager.stopUpdatingLocation()
            manager.stopMonitoringVisits()
            manager.stopMonitoringSignificantLocationChanges()
            dwellCheck?.cancel()
            anchor = nil
            arrivedAt = nil
            lastSearch = nil
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: ["zindivo.market.suggestion"])
            status = ""
            return
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            status = "Allow location access to find nearby grocery stores."
            if askPermission { manager.requestWhenInUseAuthorization() }
        case .authorizedWhenInUse, .authorizedAlways:
            status = manager.authorizationStatus == .authorizedAlways
                ? "Nearby grocery suggestions enabled."
                : "Suggestions work while Zindivo is open. Allow Always in iPhone Settings for background visits."
            if UIApplication.shared.applicationState == .active { manager.startUpdatingLocation() }
            else { manager.stopUpdatingLocation() }
            if manager.authorizationStatus == .authorizedAlways {
                manager.startMonitoringVisits()
                manager.startMonitoringSignificantLocationChanges()
            }
        default:
            status = "Location access is off. You can change it in iPhone Settings."
        }
    }

    func requestBackgroundAccess() {
        guard enabled else { return }
        manager.requestAlwaysAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { configure() }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard enabled, let location = locations.last,
              location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 100,
              abs(location.timestamp.timeIntervalSinceNow) < 120 else { return }
        guard location.speed < 1.5 else {
            dwellCheck?.cancel()
            anchor = nil
            arrivedAt = nil
            return
        }
        if let anchor, location.distance(from: anchor) <= 100 {
            if let arrivedAt, Date().timeIntervalSince(arrivedAt) >= 120 { consider(location) }
        } else {
            anchor = location
            arrivedAt = Date()
            dwellCheck?.cancel()
            dwellCheck = Task {
                do { try await Task.sleep(for: .seconds(120)) }
                catch { return }
                guard enabled, UIApplication.shared.applicationState == .active else { return }
                manager.requestLocation()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        guard enabled, visit.departureDate == .distantFuture,
              visit.arrivalDate != .distantPast,
              Date().timeIntervalSince(visit.arrivalDate) >= 120,
              visit.horizontalAccuracy >= 0, visit.horizontalAccuracy <= 100 else { return }
        consider(CLLocation(latitude: visit.coordinate.latitude, longitude: visit.coordinate.longitude))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code != .locationUnknown {
            status = "Location is temporarily unavailable."
        }
    }

    private func consider(_ location: CLLocation) {
        let now = Date()
        let defaults = UserDefaults.standard
        let hour = Calendar.current.component(.hour, from: now)
        guard !searching, (9..<21).contains(hour),
              lastSearch.map({ now.timeIntervalSince($0) >= 300 }) ?? true,
              !((defaults.object(forKey: lastSentKey) as? Date).map({
                  Calendar.current.isDate($0, inSameDayAs: now)
              }) ?? false) else { return }
        searching = true
        lastSearch = now
        let version = generation
        Task {
            defer { searching = false }
            do {
                let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: 150)
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.foodMarket])
                let response = try await MKLocalSearch(request: request).start()
                let nearest = response.mapItems.compactMap { item -> (MKMapItem, CLLocationDistance)? in
                    guard let coordinate = item.placemark.location else { return nil }
                    let distance = location.distance(from: coordinate)
                    return distance <= 100 ? (item, distance) : nil
                }.min { $0.1 < $1.1 }?.0
                guard enabled, generation == version, let store = nearest,
                      let suggestion = suggestion(store: store.name ?? "this grocery store", now: Date()) else { return }
                let center = UNUserNotificationCenter.current()
                let settings = await center.notificationSettings()
                guard enabled, generation == version,
                      settings.authorizationStatus == .authorized ||
                        settings.authorizationStatus == .provisional else { return }
                let content = UNMutableNotificationContent()
                content.title = "Zindivo"
                content.body = L10n.text(suggestion)
                content.sound = .default
                try await center.add(UNNotificationRequest(
                    identifier: "zindivo.market.suggestion", content: content, trigger: nil))
                guard enabled, generation == version else {
                    center.removeDeliveredNotifications(withIdentifiers: ["zindivo.market.suggestion"])
                    return
                }
                defaults.set(Date(), forKey: lastSentKey)
            } catch {
                print("Nearby grocery suggestion unavailable:", error)
            }
        }
    }

    private func suggestion(store: String, now: Date) -> String? {
        let hour = Calendar.current.component(.hour, from: now)
        let meals = PersistenceService.loadMeals(for: now)
        let fasting = HealthStore.shared.profile.eatingStyle == .intermittentFasting
        if (hour >= 14 && !meals.contains { $0.type == .lunch }) ||
            (hour >= 11 && !fasting && !meals.contains { $0.type == .breakfast }) {
            return "Shopping at \(store)? Log your meals so Zindivo can tailor your grocery suggestions."
        }
        let nutrition = meals.compactMap { PersistenceService.loadMealAnalysis(for: $0.id)?.nutrition }
        guard !meals.isEmpty, nutrition.count == meals.count,
              nutrition.allSatisfy({
                  guard let protein = $0.protein, let carbs = $0.carbohydrates, let fat = $0.fat else {
                      return false
                  }
                  return [protein, carbs, fat].allSatisfy { $0.isFinite && $0 >= 0 }
              }) else { return nil }

        let profile = HealthStore.shared.profile
        guard profile.age >= 19 else { return nil }
        let protein = nutrition.reduce(0.0) { $0 + ($1.protein ?? 0) }
        let carbs = nutrition.reduce(0.0) { $0 + ($1.carbohydrates ?? 0) }
        let fat = nutrition.reduce(0.0) { $0 + ($1.fat ?? 0) }
        let energy = protein * 4 + carbs * 4 + fat * 9
        guard energy.isFinite, energy > 0 else { return nil }

        let currentWeight = HealthStore.shared.weight > 0 ? HealthStore.shared.weight : profile.startWeight
        let losingWeight = profile.targetWeight > 0 && profile.targetWeight < currentWeight
        let goalContext = losingWeight ? "For your weight-loss plan, consider" : "Consider"
        let vegetarian = [.vegetarian, .vegan].contains(profile.eatingStyle)

        // Adult AMDR reference ranges describe dietary composition, not a personal
        // deficiency or a daily gram prescription. Evaluate only the logged meals.
        // https://www.canada.ca/en/health-canada/services/food-nutrition/healthy-eating/dietary-reference-intakes/tables/reference-values-macronutrients.html
        if carbs * 4 / energy > 0.65 {
            return "Shopping at \(store)? Your logged meals lean toward carbohydrates. \(goalContext) vegetables and \(vegetarian ? "tofu" : "eggs or yogurt") for your next meal."
        }
        if hour >= 14, protein * 4 / energy < 0.10 {
            return "Shopping at \(store)? Your logged meals include little protein. \(goalContext) adding \(vegetarian ? "tofu or lentils" : "turkey, eggs or yogurt") to your basket."
        }
        return nil
    }
}

struct MarketCoachSettingsView: View {
    @AppStorage(MarketCoachService.enabledKey) private var enabled = false
    @ObservedObject private var service = MarketCoachService.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Toggle("Nearby grocery suggestions", isOn: $enabled)
                Text("Find nearby grocery stores using Apple Maps and suggest foods based on your logged meals. Up to one suggestion a day, between 09:00 and 21:00. Nearby stores may be identified approximately.")
                    .foregroundStyle(.secondary)
            }
            Section("How suggestions work") {
                Text("Suggestions use your existing weight goal, Eating Style and the balance of your logged meals. No extra nutrient targets are needed.")
                Text("Meal estimates may be incomplete. Suggestions describe the foods you logged and offer ideas for your next meal.")
                    .font(.footnote).foregroundStyle(.secondary)
                Link("Nutrition reference ranges", destination: URL(string: "https://www.canada.ca/en/health-canada/services/food-nutrition/healthy-eating/dietary-reference-intakes/tables/reference-values-macronutrients.html")!)
            }
            Section("Location access") {
                Text(service.status)
                Button("Enable background visits") { service.requestBackgroundAccess() }
                    .disabled(!enabled)
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Text("Background suggestions require Always location access. iOS decides when visit updates arrive.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Grocery Suggestions")
        .onChange(of: enabled) { _, _ in
            service.configure(askPermission: enabled)
            if enabled { Task { await ReminderService.shared.refresh(requestPermission: true) } }
        }
        .onAppear { service.configure() }
    }
}
