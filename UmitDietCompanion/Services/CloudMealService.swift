import FirebaseAuth
import Foundation
import UIKit

/// Explicit AI fallback only. Catalog searches never call this service.
@MainActor
struct CloudMealService {
    struct Food: Decodable {
        let name: String
        let grams: Double
        let caloriesPer100g: Double
        let proteinPer100g: Double
        let carbohydratesPer100g: Double
        let fatPer100g: Double
        let fiberPer100g: Double?
    }
    struct Result: Decodable {
        let clarification: String?
        let foods: [Food]
        let source: String
        let remaining: Int
    }
    enum Failure: LocalizedError {
        case signIn, input, server(String)
        var errorDescription: String? {
            switch self {
            case .signIn: "Sign in to Zindivo to use AI analysis."
            case .input: "Choose either a meal description or a photo."
            case .server(let message): message
            }
        }
    }
    func analyze(text: String? = nil, image: UIImage? = nil) async throws -> Result {
        let description = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard description.isEmpty != (image == nil), description.count <= 2000 else { throw Failure.input }
        guard let user = AccountService.shared.user,
              AccountService.shared.canUseLocalData else { throw Failure.signIn }
        let token = try await user.getIDToken()
        var payload: [String: String] = [:]
        if let image {
            guard let data = MealUploadImage.jpegData(for: image) else { throw Failure.input }
            payload["image"] = "data:image/jpeg;base64," + data.base64EncodedString()
        } else { payload["text"] = description }
        var request = URLRequest(url: URL(string: "https://zindivo-api.unsoyumit.workers.dev/v1/meal-analysis")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw Failure.server("Invalid server response.") }
        guard response.statusCode == 200 else {
            struct ErrorBody: Decodable { let error: String }
            throw Failure.server((try? JSONDecoder().decode(ErrorBody.self, from: data).error) ?? "Analysis is unavailable. Please try later.")
        }
        return try JSONDecoder().decode(Result.self, from: data)
    }
}
