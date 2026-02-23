import Foundation
import UIKit

struct NutritionEstimate: Identifiable {
    let id = UUID()
    var name: String
    var serving: String
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double
    var sugar: Double
    var sodium: Double
    var confidence: Double
    var notes: String
}

enum NutritionAIError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "OpenAI API key missing. Add OPENAI_API_KEY to Info.plist."
        case .invalidResponse:
            return "Could not read nutrition data from the AI response."
        case .emptyResult:
            return "No nutrition result returned."
        }
    }
}

actor NutritionAIService {
    static let shared = NutritionAIService()

    private let session = URLSession.shared
    private let endpoint = URL(string: "https://api.openai.com/v1/chat/completions")!

    private var apiKey: String? {
        if let key = Bundle.main.object(forInfoDictionaryKey: "OPENAI_API_KEY") as? String, !key.isEmpty {
            return key
        }
        let envKey = ProcessInfo.processInfo.environment["OPENAI_API_KEY"]
        if let envKey, !envKey.isEmpty {
            return envKey
        }
        return nil
    }

    func analyze(description: String?, image: UIImage?) async throws -> NutritionEstimate {
        guard let apiKey else { throw NutritionAIError.missingAPIKey }

        let prompt = "Estimate nutrition for the food shown or described. Return ONLY JSON with keys: name, serving, calories, protein_g, carbs_g, fat_g, fiber_g, sugar_g, sodium_mg, confidence (0-1), notes. Use numeric values."

        var content: [[String: Any]] = [["type": "text", "text": prompt]]

        if let description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            content.append(["type": "text", "text": "Description: \(description)"])
        }

        if let image, let imageData = image.jpegData(compressionQuality: 0.8) {
            let base64 = imageData.base64EncodedString()
            let imagePayload: [String: Any] = [
                "type": "image_url",
                "image_url": ["url": "data:image/jpeg;base64,\(base64)", "detail": "low"]
            ]
            content.append(imagePayload)
        }

        let body: [String: Any] = [
            "model": "gpt-4o-mini",
            "messages": [
                ["role": "system", "content": "You are a nutrition analyst for a fitness app."],
                ["role": "user", "content": content]
            ],
            "temperature": 0.2,
            "max_tokens": 400
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await session.data(for: request)
        let response = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
        guard let contentText = response.choices.first?.message.content else {
            throw NutritionAIError.invalidResponse
        }

        let jsonString = extractJSON(from: contentText)
        guard let jsonData = jsonString.data(using: .utf8) else {
            throw NutritionAIError.invalidResponse
        }

        let payload = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        guard let payload else { throw NutritionAIError.invalidResponse }

        let estimate = NutritionEstimate(
            name: payload.string("name", fallback: "Food"),
            serving: payload.string("serving", fallback: ""),
            calories: payload.double("calories"),
            protein: payload.double("protein_g"),
            carbs: payload.double("carbs_g"),
            fat: payload.double("fat_g"),
            fiber: payload.double("fiber_g"),
            sugar: payload.double("sugar_g"),
            sodium: payload.double("sodium_mg"),
            confidence: payload.double("confidence"),
            notes: payload.string("notes", fallback: "")
        )

        if estimate.calories <= 0 && estimate.protein <= 0 && estimate.carbs <= 0 && estimate.fat <= 0 {
            throw NutritionAIError.emptyResult
        }

        return estimate
    }

    private func extractJSON(from content: String) -> String {
        if let start = content.firstIndex(of: "{") , let end = content.lastIndex(of: "}") {
            return String(content[start...end])
        }
        return content
    }
}

private struct OpenAIChatResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}

private extension Dictionary where Key == String, Value == Any {
    func double(_ key: String) -> Double {
        if let value = self[key] as? Double { return value }
        if let value = self[key] as? Int { return Double(value) }
        if let value = self[key] as? String { return Double(value) ?? 0 }
        return 0
    }

    func string(_ key: String, fallback: String) -> String {
        if let value = self[key] as? String { return value }
        return fallback
    }
}
