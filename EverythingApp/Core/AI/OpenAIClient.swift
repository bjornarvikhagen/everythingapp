import Foundation

/// Minimal OpenAI Responses API client shared by every AI feature. Each call sends a
/// system + user message and gets back JSON matching a strict schema.
struct OpenAIClient {
    let apiKey: String
    var model = "gpt-6.1-sol"
    var session: URLSession = .shared

    /// Reads `OpenAIAPIKey` / `OpenAIModel` from Info.plist, which the build fills in
    /// from `Config/Secrets.xcconfig`. Returns nil when no key is configured.
    static func fromBundle(_ bundle: Bundle = .main) -> OpenAIClient? {
        guard let key = bundle.object(forInfoDictionaryKey: "OpenAIAPIKey") as? String,
              !key.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        var client = OpenAIClient(apiKey: key)
        if let model = bundle.object(forInfoDictionaryKey: "OpenAIModel") as? String, !model.isEmpty {
            client.model = model
        }
        return client
    }

    /// `images` are JPEG data sent alongside the user message.
    func json<Reply: Decodable>(
        _ type: Reply.Type,
        system: String,
        user: String,
        images: [Data] = [],
        schemaName: String,
        schema: [String: Any],
        reasoningEffort: String = "low",
        timeout: TimeInterval = 60
    ) async throws -> Reply {
        let userContent: Any = images.isEmpty ? user : [["type": "input_text", "text": user]] + images.map {
            ["type": "input_image", "image_url": "data:image/jpeg;base64,\($0.base64EncodedString())"]
        }
        let body: [String: Any] = [
            "model": model,
            "reasoning": ["effort": reasoningEffort],
            "input": [
                ["role": "system", "content": system],
                ["role": "user", "content": userContent],
            ],
            "text": [
                "format": [
                    "type": "json_schema",
                    "name": schemaName,
                    "strict": true,
                    "schema": schema,
                ],
            ],
        ]

        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let apiError = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
            throw OpenAIError.http(status: status, message: apiError?.error.message)
        }

        let reply = try JSONDecoder().decode(ResponsesReply.self, from: data)
        let contents = reply.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        if let refusal = contents.first(where: { $0.type == "refusal" })?.refusal {
            throw OpenAIError.refused(refusal)
        }
        guard let json = contents.first(where: { $0.type == "output_text" })?.text,
              let jsonData = json.data(using: .utf8) else {
            throw OpenAIError.emptyReply
        }
        return try JSONDecoder().decode(Reply.self, from: jsonData)
    }

    /// Builds a strict-mode object schema: every property required, no extras.
    nonisolated static func object(_ properties: [String: Any]) -> [String: Any] {
        [
            "type": "object",
            "properties": properties,
            "required": Array(properties.keys),
            "additionalProperties": false,
        ]
    }
}

enum OpenAIError: LocalizedError {
    case http(status: Int, message: String?)
    case refused(String)
    case emptyReply

    var errorDescription: String? {
        switch self {
        case .http(let status, let message): "OpenAI error \(status): \(message ?? "unknown error")"
        case .refused(let reason): "The model declined: \(reason)"
        case .emptyReply: "The model returned no result."
        }
    }
}

private struct APIErrorEnvelope: Decodable {
    struct Body: Decodable { let message: String }
    let error: Body
}

private struct ResponsesReply: Decodable {
    struct Item: Decodable {
        let type: String
        let content: [Content]?
    }
    struct Content: Decodable {
        let type: String
        let text: String?
        let refusal: String?
    }
    let output: [Item]
}
