import PhotosUI
import SwiftUI

/// Optional fallback after the food library, never an automatic paid request.
struct CloudMealAnalysisView: View {
    @Environment(\.dismiss) private var dismiss
    let onSelect: ([CatalogMealItem]) -> Void
    init(initialText: String = "", onSelect: @escaping ([CatalogMealItem]) -> Void) {
        self.onSelect = onSelect
        let parsed = AIMealPortion.parse(initialText)
        _text = State(initialValue: parsed?.food ?? initialText)
        _quantity = State(initialValue: parsed?.quantity ?? "")
        _unit = State(initialValue: parsed?.unit ?? .grams)
    }

    @State private var photoMode = false
    @State private var text = ""
    @State private var quantity = ""
    @State private var unit: AIMealPortion.Unit = .grams
    @State private var analyzedQuantity: Double?
    @State private var analyzedUnit: AIMealPortion.Unit?
    @FocusState private var foodFocused: Bool
    private var textPrompt: String? { AIMealPortion.prompt(food: text, quantity: quantity, unit: unit) }
    @State private var selection: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var busy = false
    @State private var loadingPhoto = false
    @State private var error: String?
    @State private var result: CloudMealService.Result?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Use AI when you cannot find the right food in the library. Your description or photo will be sent to OpenAI through Zindivo’s service.")
                    Text("Up to 10 AI attempts per day (UTC). Failed attempts may count. Results are estimates; check foods and portions before saving.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Input") {
                    Picker("Input", selection: $photoMode) {
                        Text("Text").tag(false)
                        Text("Photo").tag(true)
                    }.pickerStyle(.segmented)
                    if photoMode {
                        PhotosPicker(selection: $selection, matching: .images) { Label("Choose photo", systemImage: "photo") }
                        if loadingPhoto { ProgressView("Loading photo…") }
                        if let image { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200) }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Food").font(.caption).foregroundStyle(.secondary)
                            TextField("e.g. California sushi", text: $text, axis: .vertical)
                                .focused($foodFocused)
                                .onSubmit { importPortion() }
                                .accessibilityIdentifier("aiMealDescription")
                        }
                        HStack {
                            Text("Amount")
                            Spacer()
                            TextField("Required", text: $quantity)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("aiMealAmount")
                        }
                        Picker("Unit", selection: $unit) {
                            ForEach(AIMealPortion.Unit.allCases) { value in Text(L10n.text(value.title)).tag(value) }
                        }
                        .accessibilityIdentifier("aiMealUnit")
                        if unit != .grams {
                            Text("Weight for pieces, servings and bowls will be estimated. Use grams if known.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if let result, result.clarification == nil, !result.foods.isEmpty {
                            Text("Changing the amount updates these estimates without another AI request.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Button("Send to AI") { Task { await analyze() } }
                        .disabled(busy || loadingPhoto || (photoMode ? image == nil : textPrompt == nil))
                }.disabled(busy)
                if busy { ProgressView("Analyzing…") }
                if let error { Text(L10n.text(error)).foregroundStyle(.red) }
                if let result {
                    if let question = result.clarification, !question.isEmpty {
                        Section("More information needed") { Text(question); Text("Update your description before requesting another analysis.").font(.footnote) }
                    } else if !result.foods.isEmpty {
                        Section(photoMode ? "Are these foods correct?" : "Review AI estimate") {
                            ForEach(Array(adjustedFoods(result).enumerated()), id: \.offset) { _, food in
                                VStack(alignment: .leading) {
                                    Text(food.name).font(.headline)
                                    Text("≈ \(Int(food.grams.rounded())) g · \(Int((food.caloriesPer100g * food.grams / 100).rounded())) kcal")
                                }
                            }
                            Text("AI estimate · \(result.remaining) attempts remaining today").font(.footnote).foregroundStyle(.secondary)
                            Button("Use these foods & adjust portions") { accept(result) }
                                .disabled(!photoMode && AIMealPortion.number(quantity) == nil)
                            Button("Not correct — edit input") { self.result = nil }
                        }
                    }
                }
            }
            .navigationTitle("AI meal analysis").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.disabled(busy) } }
            .interactiveDismissDisabled(busy)
            .onChange(of: photoMode) { _, _ in result = nil; error = nil }
            .onChange(of: text) { _, _ in result = nil }
            .onChange(of: foodFocused) { _, focused in if !focused { importPortion() } }
            .onChange(of: unit) { _, _ in result = nil }
            .task(id: selection) {
                image = nil; result = nil
                guard let selection else { return }
                loadingPhoto = true
                defer { loadingPhoto = false }
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self), !Task.isCancelled,
                          let loaded = UIImage(data: data) else { return }
                    image = loaded
                } catch { self.error = "The photo could not be loaded." }
            }
        }
    }
    private func analyze() async {
        importPortion()
        guard photoMode || textPrompt != nil else { return }
        foodFocused = false
        analyzedQuantity = AIMealPortion.number(quantity)
        analyzedUnit = unit
        busy = true; error = nil; result = nil
        defer { busy = false }
        do { result = try await CloudMealService().analyze(text: photoMode ? nil : textPrompt, image: photoMode ? image : nil) }
        catch { self.error = error.localizedDescription }
    }
    private func importPortion() {
        guard !photoMode, quantity.isEmpty, let parsed = AIMealPortion.parse(text) else { return }
        text = parsed.food; quantity = parsed.quantity; unit = parsed.unit
    }
    private func adjustedFoods(_ result: CloudMealService.Result) -> [CloudMealService.Food] {
        guard !photoMode, analyzedUnit == unit, let original = analyzedQuantity,
              let amount = AIMealPortion.number(quantity) else { return result.foods }
        let ratio = amount / original
        return result.foods.map { f in
            CloudMealService.Food(name: f.name, grams: f.grams * ratio,
                caloriesPer100g: f.caloriesPer100g, proteinPer100g: f.proteinPer100g,
                carbohydratesPer100g: f.carbohydratesPer100g, fatPer100g: f.fatPer100g, fiberPer100g: f.fiberPer100g)
        }
    }
    private func accept(_ result: CloudMealService.Result) {
        let items = adjustedFoods(result).map { value -> CatalogMealItem in
            let food = CatalogFood(id: "ai-\(UUID().uuidString)", name: value.name, category: .other,
                aliases: [], unit: "g", gramsPerUnit: 1, defaultQuantity: value.grams,
                caloriesPer100g: value.caloriesPer100g, proteinPer100g: value.proteinPer100g,
                carbohydratesPer100g: value.carbohydratesPer100g, fatPer100g: value.fatPer100g,
                fiberPer100g: value.fiberPer100g, sourceName: "AI estimate", sourceURL: nil, method: "ai_estimate")
            var item = CatalogMealItem(category: .other); item.select(food); return item
        }
        guard !items.isEmpty, items.allSatisfy({ $0.food?.isValid == true && $0.grams != nil }) else {
            error = "The estimated portions are invalid. Please edit your input."; return
        }
        onSelect(items); dismiss()
    }
}
