import Foundation
import Security

/// Sends the recognized text to the Anthropic API and returns a short
/// answer. The API key is read from the Keychain, set once on first launch
/// (see ContentView).
enum AIClient {

    static func ask(about recognizedText: String) async throws -> String {
        guard let apiKey = KeychainStore.load(key: "anthropic_api_key"), !apiKey.isEmpty else {
            throw AIError.missingAPIKey
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let prompt = """
        I pointed my phone camera at some text and this is what it read (OCR, may contain small errors):

        \"\(recognizedText)\"

        Answer in one or two short sentences, plain language, no markdown, \
        no lists — this will appear as a single line in a list on screen. If \
        it's a question, answer it. If it's a label, sign, or menu item, say \
        what it means or what matters about it. If the OCR text looks garbled, \
        say so briefly instead of guessing.
        """

        let body: [String: Any] = [
            "model": "claude-sonnet-5",
            "max_tokens": 300,
            "messages": [["role": "user", "content": prompt]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AIError.badResponse
        }

        let decoded = try JSONDecoder().decode(MessagesResponse.self, from: data)
        return decoded.content.first?.text ?? "I didn't get an answer back."
    }

    enum AIError: LocalizedError {
        case missingAPIKey
        case badResponse

        var errorDescription: String? {
            switch self {
            case .missingAPIKey: "No API key set yet. Open the app once and add it."
            case .badResponse: "I couldn't reach the AI service just now."
            }
        }
    }

    private struct MessagesResponse: Decodable {
        struct Block: Decodable { let text: String }
        let content: [Block]
    }
}

/// Minimal Keychain wrapper — the API key never touches disk in plain text.
enum KeychainStore {
    static func save(key: String, value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
