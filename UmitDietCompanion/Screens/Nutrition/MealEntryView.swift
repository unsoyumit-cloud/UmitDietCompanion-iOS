import SwiftUI

struct MealEntryView: View {
    @Environment(\.dismiss) private var dismiss
    var onMealSaved: (Meal) -> Void = { _ in }
    var mealDate: Date = Date()
    var editingMeal: Meal? = nil

    init(mealDate: Date = Date(), editingMeal: Meal? = nil,
         initialItems: [CatalogMealItem]? = nil, onMealSaved: @escaping (Meal) -> Void = { _ in }) {
        self.onMealSaved = onMealSaved
        self.mealDate = editingMeal?.createdAt ?? mealDate
        self.editingMeal = editingMeal
        _mealType = State(initialValue: editingMeal?.type ?? .lunch)
        _items = State(initialValue: initialItems ?? FoodCategory.defaults(for: .lunch).map { CatalogMealItem(category: $0) })
    }
    @State private var mealType: MealType = .lunch
    @State private var items = FoodCategory.defaults(for: .lunch).map { CatalogMealItem(category: $0) }
    @State private var picker: FoodPickerRequest?
    @State private var error: String?
    @State private var isSaving = false
    @State private var confirmDiscard = false
    @State private var showAI = false
    private var hasSelection: Bool { items.contains { $0.food != nil } }
    private var canSave: Bool { hasSelection && items.filter { $0.food != nil }.allSatisfy { $0.grams != nil } && !isSaving }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text("Zindivo").font(.largeTitle.bold()).padding(.top, 8)
                    Picker("Meal", selection: $mealType) {
                        ForEach([MealType.breakfast, .lunch, .dinner, .snack], id: \.rawValue) { type in
                            Text(L10n.text(type.rawValue.capitalized)).tag(type)
                        }
                    }.pickerStyle(.segmented)
                        .onChange(of: mealType) { _, type in
                            let selected = items.filter { $0.food != nil }
                            let existing = Set(selected.map(\.category))
                            items = selected + FoodCategory.defaults(for: type).filter { !existing.contains($0) }.map { CatalogMealItem(category: $0) }
                        }
                    Text("Choose foods and portions").foregroundStyle(.secondary)
                    Text(mealDate.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                    ForEach($items) { item in foodCard(item: item) }
                    Button { picker = FoodPickerRequest(rowID: nil, category: nil) } label: {
                        Label("Add food", systemImage: "plus").font(.headline).padding(8)
                    }
                    Button("Can’t find your food? Try AI analysis") { showAI = true }
                        .font(.subheadline)
                    Text("Drinks are recorded in Liquids. Portions are estimates; you can enter grams.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let error { Text(L10n.text(error)).font(.footnote).foregroundStyle(.red) }
                    if let loadError = FoodCatalogStore.shared.loadError { Text(loadError).font(.footnote).foregroundStyle(.red) }
                    VStack(spacing: 4) {
                        Text("Zindivo food library")
                        Link("Ingredient references: USDA FoodData Central", destination: URL(string: "https://fdc.nal.usda.gov/")!)
                        Link("Red lentil reference: CoFID 2021 · OGL v3.0", destination: URL(string: "https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid")!)
                        Text("Branded foods use their named manufacturer labels. Recipes and portions are estimates. Fiber is shown when available.").foregroundStyle(.secondary)
                    }.font(.caption)
                }.padding()
            }
            .background(AppTheme.Colors.dashboardBackground)
            .navigationTitle(editingMeal == nil ? "Add Meal" : "Edit Meal").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { if hasSelection { confirmDiscard = true } else { dismiss() } }
            } }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let n = try? CatalogMealBuilder.nutrition(items: items) {
                        Text("\(Int((n.calories ?? 0).rounded())) kcal · \(Int((n.protein ?? 0).rounded())) g protein")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button(action: save) { Text(isSaving ? "Saving…" : "Save Meal").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8) }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(!canSave)
                }.padding().background(.regularMaterial)
            }
            .sheet(item: $picker) { request in
                FoodLibraryPicker(initialCategory: request.category, onSelect: { food in
                    if let id = request.rowID, let index = items.firstIndex(where: { $0.id == id }) { items[index].select(food) }
                    else { var item = CatalogMealItem(category: food.category); item.select(food); items.append(item) }
                }, onSelectAI: { estimatedItems in
                    guard let first = estimatedItems.first else { return }
                    if let id = request.rowID, let index = items.firstIndex(where: { $0.id == id }) {
                        items[index] = first
                        items.append(contentsOf: estimatedItems.dropFirst())
                    } else {
                        items.append(contentsOf: estimatedItems)
                    }
                })
            }
            .sheet(isPresented: $showAI) {
                CloudMealAnalysisView { estimatedItems in
                    items = items.filter { $0.food != nil } + estimatedItems
                }
            }
            .confirmationDialog("Discard this meal?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .interactiveDismissDisabled(hasSelection)
        }
    }
    private func foodCard(item: Binding<CatalogMealItem>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(item.wrappedValue.category.emoji).font(.title2)
                Text(L10n.text(item.wrappedValue.category.title)).font(.title3.bold())
                Spacer()
                Button { let id = item.wrappedValue.id; items.removeAll { $0.id == id } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.accessibilityLabel("Remove \(item.wrappedValue.food?.name ?? item.wrappedValue.category.title)")
            }
            Button { picker = FoodPickerRequest(rowID: item.wrappedValue.id, category: item.wrappedValue.category) } label: {
                HStack {
                    Text(item.wrappedValue.food?.name ?? "Select a food (optional)")
                        .foregroundStyle(item.wrappedValue.food == nil ? .secondary : .primary).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").foregroundStyle(.secondary)
                }.padding(12).background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.25)))
            }.buttonStyle(.plain)
            if let food = item.wrappedValue.food {
                Text("Amount").font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button { adjust(item, direction: -1) } label: { Image(systemName: "minus.circle.fill").font(.title2) }.accessibilityLabel("Decrease amount")
                    TextField("Amount", text: item.quantityText).keyboardType(.decimalPad).multilineTextAlignment(.center)
                        .textFieldStyle(.roundedBorder).frame(minWidth: 48, maxWidth: 80)
                    Button { adjust(item, direction: 1) } label: { Image(systemName: "plus.circle.fill").font(.title2) }.accessibilityLabel("Increase amount")
                    Spacer(minLength: 0)
                    Picker("Unit", selection: Binding(get: { item.wrappedValue.useGrams }, set: { item.wrappedValue.switchUnit(toGrams: $0) })) {
                        if food.unit != "g" { Text(L10n.text(food.unit)).lineLimit(1).tag(false) }
                        Text("g").tag(true)
                    }
                    .pickerStyle(.menu)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .accessibilityLabel("Portion unit")
                }
                if let grams = item.wrappedValue.grams, let calories = item.wrappedValue.calories {
                    Text("≈ \(CatalogMealItem.format(grams)) g · \(Int(calories.rounded())) kcal").font(.caption).foregroundStyle(.secondary)
                } else { Text("Enter a valid amount greater than zero.").font(.caption).foregroundStyle(.red) }
                if food.method == "ai_estimate" {
                    Text("AI estimate · check the food and adjust its portion before saving.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if food.method == "recipe_estimate" {
                    Text("Reference recipe · actual preparation may vary.").font(.caption).foregroundStyle(.secondary)
                }
                if food.method == "manufacturer_label" {
                    Text("Manufacturer label · this product only. Use the package label if it differs.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if food.method == "reference_proxy" {
                    Text(food.referenceNotes ?? "Approximate reference. Enter the weighed amount in grams.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if item.wrappedValue.category == .salad {
                    Text("Values follow the listed recipe. Add extra oil as a separate food.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(16).background(AppTheme.Colors.cardBackground, in: RoundedRectangle(cornerRadius: 22))
    }
    private func adjust(_ item: Binding<CatalogMealItem>, direction: Double) {
        let step = item.wrappedValue.useGrams ? 5.0 : 0.5
        item.wrappedValue.quantityText = CatalogMealItem.format(max(step, (item.wrappedValue.quantity ?? 0) + direction * step))
    }
    private func save() {
        guard canSave else { return }
        isSaving = true
        do { let meal = try CatalogMealBuilder.save(items: items, type: mealType, date: mealDate, replacing: editingMeal); onMealSaved(meal); dismiss() }
        catch { self.error = error.localizedDescription; isSaving = false }
    }
}
private struct FoodPickerRequest: Identifiable {
    let id = UUID()
    let rowID: UUID?
    let category: FoodCategory?
}
private struct FoodAIRequest: Identifiable {
    let id = UUID()
    let query: String
}
private struct FoodLibraryPicker: View {
    @Environment(\.dismiss) private var dismiss
    let initialCategory: FoodCategory?
    let onSelect: (CatalogFood) -> Void
    let onSelectAI: ([CatalogMealItem]) -> Void
    @State private var aiRequest: FoodAIRequest?
    @State private var pendingAIItems: [CatalogMealItem]?
    @State private var search = ""
    @State private var category: FoodCategory?
    @State private var showCustom = false
    @State private var foods: [CatalogFood] = []
    private var filtered: [CatalogFood] {
        foods.filter { (!search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || category == nil || $0.category == category) && $0.matches(search) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Category", selection: $category) {
                        Text("All foods").tag(FoodCategory?.none)
                        ForEach(FoodCategory.allCases) { Text("\($0.emoji) \($0.title)").tag(Optional($0)) }
                    }
                    Button { showCustom = true } label: { Label("Create custom food", systemImage: "plus.circle") }
                }
                if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Searching all categories").font(.caption).foregroundStyle(.secondary)
                }
                if filtered.isEmpty {
                    ContentUnavailableView("No matching foods", systemImage: "magnifyingglass",
                        description: Text("Try another name, create a custom food, or review an AI estimate."))
                    Button {
                        aiRequest = FoodAIRequest(query: search.trimmingCharacters(in: .whitespacesAndNewlines))
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                            Text("Analyze with AI")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("foodSearchAnalyzeWithAI")
                }
                ForEach(filtered) { food in
                    Button { onSelect(food); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(food.name).foregroundStyle(.primary)
                            Text("\(food.category.title) · \(Int(food.caloriesPer100g.rounded())) kcal / 100 g").font(.caption).foregroundStyle(.secondary)
                            if food.method == "recipe_estimate" { Text("Recipe estimate").font(.caption2).foregroundStyle(.secondary) }
                            if food.method == "manufacturer_label" { Text("Manufacturer label · named product").font(.caption2).foregroundStyle(.secondary) }
                            if food.method == "reference_proxy" { Text("Approximate reference · enter grams").font(.caption2).foregroundStyle(.secondary) }
                            if food.method == "user_provided" { Text("User-entered nutrition").font(.caption2).foregroundStyle(.secondary) }
                        }.padding(.vertical, 3)
                    }
                }
                Section {
                    Text("Zindivo food library").font(.headline)
                    Link("USDA FoodData Central", destination: URL(string: "https://fdc.nal.usda.gov/")!)
                    Text("Reference recipes, not exact measurements of your meal.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $search, prompt: "Search foods, e.g. salatalık or hıyar")
            .navigationTitle("Food Library").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { category = initialCategory; foods = FoodCatalogStore.shared.foods }
            .sheet(item: $aiRequest, onDismiss: {
                guard let selected = pendingAIItems else { return }
                pendingAIItems = nil
                onSelectAI(selected)
                dismiss()
            }) { request in
                CloudMealAnalysisView(initialText: request.query) { selected in
                    pendingAIItems = selected
                }
            }
            .sheet(isPresented: $showCustom, onDismiss: { foods = FoodCatalogStore.shared.foods }) {
                CustomCatalogFoodView(initialName: search) { food in onSelect(food); dismiss() }
            }
        }
    }
}
private struct CustomCatalogFoodView: View {
    @Environment(\.dismiss) private var dismiss
    let initialName: String
    let onSave: (CatalogFood) -> Void
    @State private var name = ""
    @State private var category: FoodCategory = .other
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var fiber = ""
    @State private var error: String?
    private func number(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite, value >= 0 else { return nil }
        return value
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Food") {
                    TextField("Name", text: $name)
                    Picker("Category", selection: $category) { ForEach(FoodCategory.allCases) { Text(L10n.text($0.title)).tag($0) } }
                }
                Section {
                    field("Calories (kcal)", text: $calories)
                    field("Protein (g)", text: $protein)
                    field("Carbs (g)", text: $carbs)
                    field("Fat (g)", text: $fat)
                    field("Fiber (g, optional)", text: $fiber)
                } header: { Text("Nutrition per 100 g") }
                  footer: { Text("Use the package label or a known recipe. Leave fiber blank if unknown. Enter 0 for a real zero.") }
                if let error { Text(L10n.text(error)).foregroundStyle(.red) }
            }
            .navigationTitle("Custom Food").navigationBarTitleDisplayMode(.inline)
            .onAppear { name = initialName }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
    }
    private func field(_ label: String, text: Binding<String>) -> some View {
        HStack { Text(label); TextField(label.hasPrefix("Fiber") ? "Optional" : "Required", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
    }
    private func save() {
        guard let kcal = number(calories), let p = number(protein), let c = number(carbs), let f = number(fat),
              fiber.isEmpty || number(fiber) != nil, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "Enter a name and valid nutrition values per 100 g."; return
        }
        let food = CatalogFood(id: "custom-\(UUID().uuidString)", name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category, aliases: [], unit: "g", gramsPerUnit: 1, defaultQuantity: 100,
            caloriesPer100g: kcal, proteinPer100g: p, carbohydratesPer100g: c, fatPer100g: f,
            fiberPer100g: fiber.isEmpty ? nil : number(fiber), sourceName: "Custom food", sourceURL: nil)
        do { try FoodCatalogStore.shared.addCustom(food); onSave(food); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}
