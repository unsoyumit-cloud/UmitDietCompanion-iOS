import SwiftUI

struct ProfileSetupGate: View {
    @State private var hasProfile = PersistenceService.loadCurrentProfileHistory() != nil
    @AppStorage(OnboardingState.pendingConnectionsKey) private var pendingConnections = false

    var body: some View {
        if !hasProfile {
            NavigationStack {
                ProfileSetupView { hasProfile = true }
            }
        } else if pendingConnections {
            NavigationStack {
                HealthConnectionsSetupView { pendingConnections = false }
            }
        } else {
            ContentView()
        }
    }
}

private struct ProfileSetupView: View {
    let onSaved: () -> Void
    @State private var draft = OnboardingDraft(name: AccountService.shared.displayName)
    @State private var step = 0
    @State private var message: String?
    @State private var selectingBirthDate = false
    @State private var selectedBirthDate = Calendar.current.date(byAdding: .year, value: -18, to: Date())!
    @FocusState private var editing: Bool

    var body: some View {
        Form {
            Section {
                Text(step == 0 ? "Let’s get to know you" : "Choose your starting goals")
                    .font(.title2.bold())
                Text(step == 0
                     ? "Enter your own details to personalize Zindivo. You can edit them later in Settings."
                     : "Water, steps and sleep have editable starting values. Calories and monthly weight loss are optional.")
                    .foregroundStyle(.secondary)
                Text("Step \(step + 1) of 3").font(.footnote).foregroundStyle(.secondary)
            }
            if step == 0 {
                Section("Personal") {
                    TextField("Your name", text: $draft.name).textContentType(.givenName).focused($editing)
                        .accessibilityIdentifier("onboarding.name")
                    Button {
                        selectedBirthDate = draft.birthDate ?? selectedBirthDate
                        selectingBirthDate = true
                    } label: {
                        LabeledContent("Date of birth",
                                       value: draft.birthDate?.formatted(date: .abbreviated, time: .omitted) ?? "Choose")
                    }
                    .accessibilityIdentifier("onboarding.birthDate")
                    Picker("Gender", selection: $draft.gender) {
                        Text("Choose").tag(nil as Gender?)
                        ForEach(Gender.allCases, id: \.self) { Text(L10n.text($0.rawValue)).tag(Optional($0)) }
                    }
                    .accessibilityIdentifier("onboarding.gender")
                }
                Section("Body") {
                    numberField("Height", text: $draft.height, unit: "cm")
                    numberField("Current weight", text: $draft.currentWeight, unit: "kg")
                    numberField("Target weight", text: $draft.targetWeight, unit: "kg")
                }
                Section("Lifestyle") {
                    Picker("Activity level", selection: $draft.activityLevel) {
                        Text("Choose").tag(nil as ActivityLevel?)
                        ForEach(ActivityLevel.allCases, id: \.self) { Text(L10n.text($0.rawValue)).tag(Optional($0)) }
                    }
                    .accessibilityIdentifier("onboarding.activity")
                    Picker("Eating style", selection: $draft.eatingStyle) {
                        Text("Choose").tag(nil as EatingStyle?)
                        ForEach(EatingStyle.allCases, id: \.self) { Text(L10n.text($0.rawValue)).tag(Optional($0)) }
                    }
                    .accessibilityIdentifier("onboarding.eatingStyle")
                    Text("Intermittent Fasting uses lunch and dinner reminders, with breakfast reminders turned off.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Section("Daily goals") {
                    numberField("Water", text: $draft.waterGoal, unit: "ml")
                    numberField("Steps", text: $draft.stepGoal, unit: "steps")
                    numberField("Sleep", text: $draft.sleepGoal, unit: "hours")
                    numberField("Food calories (optional)", text: $draft.calorieGoal, unit: "kcal")
                }
                Section("Weight goal") {
                    numberField("Monthly loss (optional)", text: $draft.monthlyLoss, unit: "kg")
                    Text("For a weight-loss goal, choose 0–4 kg per month. Leaving this empty keeps the calorie deficit target unset.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let profile = try? draft.makeProfile(), profile.dailyEnergyDeficitGoal > 0 {
                        Text("Calculated daily deficit target: \(profile.dailyEnergyDeficitGoal) kcal")
                    }
                }
            }
            if let message {
                Section { Text(L10n.text(message)).foregroundStyle(.red).accessibilityIdentifier("onboarding.error") }
            }
            Section {
                Button(step == 0 ? "Continue" : "Save Profile") { advance() }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("onboarding.continue")
                if step == 1 {
                    Button("Back") { step = 0; message = nil }
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Set Up Zindivo")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $selectingBirthDate) {
            NavigationStack {
                DatePicker("Date of birth", selection: $selectedBirthDate, in: ...Date(),
                           displayedComponents: .date)
                    .datePickerStyle(.graphical).padding()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Use This Date") {
                                draft.birthDate = selectedBirthDate
                                selectingBirthDate = false
                            }
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { selectingBirthDate = false }
                        }
                    }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = false }
            }
        }
    }

    private func numberField(_ title: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(L10n.text(title))
            Spacer()
            TextField("Enter", text: text)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .frame(maxWidth: 100).focused($editing)
                .accessibilityIdentifier("onboarding.\(title)")
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func advance() {
        editing = false
        do {
            if step == 0 {
                _ = try draft.personalDetails()
                message = nil
                step = 1
                return
            }
            let profile = try draft.makeProfile()
            if let existing = PersistenceService.loadCurrentProfileHistory() {
                HealthStore.shared.acceptInitialProfile(existing)
                onSaved()
                return
            }
            UserDefaults.standard.set(true, forKey: OnboardingState.pendingConnectionsKey)
            UserDefaults.standard.set(false, forKey: AppHealthSync.key)
            UserDefaults.standard.set(false, forKey: GarminConnectClient.syncEnabledKey)
            let history = try PersistenceService.createInitialProfile(profile)
            HealthStore.shared.acceptInitialProfile(history)
            onSaved()
        } catch {
            message = (error as? OnboardingDraft.ValidationError)?.localizedDescription
                ?? "Your profile couldn’t be saved. Please try again."
        }
    }
}

private struct HealthConnectionsSetupView: View {
    let onFinished: () -> Void
    @AppStorage(AppHealthSync.key) private var appleHealth = false
    @AppStorage(GarminConnectClient.syncEnabledKey) private var garminSync = false
    @AppStorage(ReminderService.waterKey) private var waterReminders = false
    @AppStorage(ReminderService.mealsKey) private var mealReminders = false
    @State private var requestingHealth = false
    @State private var healthMessage: String?

    var body: some View {
        Form {
            Section {
                Text("Connect your health sources").font(.title2.bold())
                Text("Step 3 of 3").font(.footnote).foregroundStyle(.secondary)
                Text("Connections are optional. You can log meals and drinks without connecting a watch.")
            }
            Section("Apple Health") {
                if appleHealth {
                    Label("Apple Health sync enabled", systemImage: "checkmark.circle")
                    Text("Available readings depend on the permissions you selected in Health.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button("Enable Apple Health") {
                        requestingHealth = true
                        appleHealth = true
                        Task {
                            defer { requestingHealth = false }
                            do { try await HealthKitService().requestAuthorization() }
                            catch {
                                appleHealth = false
                                healthMessage = "Apple Health access couldn’t be requested. You can try again later in Settings."
                            }
                        }
                    }
                    .disabled(requestingHealth)
                }
                if requestingHealth { ProgressView() }
                if let healthMessage { Text(healthMessage).foregroundStyle(.secondary) }
            }
            Section("Garmin") {
                NavigationLink("Connect Garmin") { GarminConnectView() }
                if GarminConnectClient.shared.isAuthenticated {
                    Toggle("Sync Garmin data", isOn: $garminSync)
                }
            }
            Section("Optional reminders") {
                Toggle("Water reminders", isOn: $waterReminders)
                Toggle("Meal log reminders", isOn: $mealReminders)
                Text("Water reminders run every two hours from 09:00 to 21:00. Meal reminders follow your eating style. If you enable reminders, iPhone will ask for notification permission when you finish.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button("Start Using Zindivo") {
                    onFinished()
                    Task {
                        await ReminderService.shared.refresh(requestPermission: waterReminders || mealReminders)
                    }
                }
                    .frame(maxWidth: .infinity)
                    .disabled(requestingHealth)
                Text("You can manage connections and reminders in Settings.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Health Connections")
        .navigationBarTitleDisplayMode(.inline)
    }
}
