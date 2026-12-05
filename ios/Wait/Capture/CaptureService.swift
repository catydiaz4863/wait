import Foundation

/// One item as the backend's /v1/capture returns it. Dates and times are in my
/// local time ("2026-12-12", "19:00"); "" means not given. See backend/src/capture.ts.
struct CapturedItem: Codable, Equatable {
    var title: String
    var kind: String
    var importance: String
    var firmness: String
    var precision: String
    var date: String
    var time: String
    var endDate: String
    var endTime: String
    var partOfDay: String
    var waitingOn: String
    var note: String
}

struct CaptureResult {
    var items: [Item]
    /// A follow-up from wait., when something couldn't be understood. Usually nil.
    var question: String?
}

/// Sends what I typed to the backend, which asks Claude to turn it into items.
enum CaptureService {
    enum CaptureError: LocalizedError {
        case notConnected
        case budgetReached
        case aiNotConfigured
        case failed(String)
        case offline

        var errorDescription: String? {
            switch self {
            case .notConnected: return "Connect your backend in Settings to use this."
            case .budgetReached: return "Today's AI budget is used up. Add it yourself for now."
            case .aiNotConfigured: return "The backend has no Claude key yet (ANTHROPIC_API_KEY)."
            case .failed(let reason): return "Couldn't understand it right now (\(reason))."
            case .offline: return "You're offline."
            }
        }
    }

    private struct Request: Encodable {
        let text: String
        let now: String
        let timeZone: String
    }

    private struct Response: Decodable {
        let items: [CapturedItem]
        let question: String
    }

    private struct ErrorBody: Decodable {
        let error: String
    }

    @MainActor
    static func capture(_ text: String, now: Date = Date()) async throws -> CaptureResult {
        guard let config = SyncService.shared.config else { throw CaptureError.notConnected }

        let local = ISO8601DateFormatter()
        local.timeZone = .current
        local.formatOptions = [.withInternetDateTime]  // 2026-12-05T14:03:00-05:00

        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/capture"))
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(
            Request(text: text, now: local.string(from: now), timeZone: TimeZone.current.identifier))

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw CaptureError.offline
        }

        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let reason = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "HTTP \(code)"
            switch reason {
            case "daily_budget_reached": throw CaptureError.budgetReached
            case "ai_not_configured", "ai_key_invalid": throw CaptureError.aiNotConfigured
            default: throw CaptureError.failed(reason)
            }
        }

        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let items = decoded.items.compactMap { CaptureMapper.item(from: $0, calendar: .current) }
        let question = decoded.question.trimmingCharacters(in: .whitespacesAndNewlines)
        return CaptureResult(items: items, question: question.isEmpty ? nil : question)
    }
}

/// Turns a captured item into a real Item. Pure, unit-tested.
enum CaptureMapper {
    static func item(from captured: CapturedItem, calendar: Calendar) -> Item? {
        let title = captured.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        var item = Item(title: title)
        item.kind = Item.Kind(rawValue: captured.kind) ?? .task
        item.importance = Item.Importance(rawValue: captured.importance) ?? .nice
        item.firmness = item.kind == .plan ? (Item.Firmness(rawValue: captured.firmness) ?? .flexible) : .flexible
        item.status = item.kind == .loop ? .waiting : .open
        item.waitingOn = nonEmpty(captured.waitingOn)
        item.note = nonEmpty(captured.note)

        guard let day = day(captured.date, calendar: calendar) else {
            item.timePrecision = .none
            return item
        }

        switch captured.precision {
        case "exact":
            guard let start = moment(day, captured.time, calendar: calendar) else {
                item.timePrecision = .day
                item.startAt = day
                return item
            }
            item.timePrecision = .exact
            item.startAt = start
            if var end = moment(day, captured.endTime, calendar: calendar) {
                if end <= start { end = calendar.date(byAdding: .day, value: 1, to: end) ?? end }
                item.endAt = end
            }
        case "partOfDay":
            item.timePrecision = .partOfDay
            item.startAt = day
            item.partOfDay = PartOfDay(rawValue: captured.partOfDay) ?? .evening
        case "range":
            item.timePrecision = .range
            item.startAt = day
            if let end = self.day(captured.endDate, calendar: calendar), end > day {
                item.endAt = end
            } else {
                item.timePrecision = .day
            }
        default:
            item.timePrecision = .day
            item.startAt = day
        }
        return item
    }

    /// "2026-12-12" → midnight that day in my calendar.
    static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// The day plus "19:30".
    static func moment(_ day: Date, _ time: String, calendar: Calendar) -> Date? {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }

    private static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Spots text that looks private (health, IDs, banking) before it's sent anywhere.
/// A nudge, not a wall: I decide.
enum SensitiveCheck {
    private static let patterns = [
        #"\b(diagnos\w*|biopsy|lab results|test results|prescription|psychiatrist|therapist|therapy|std|sti|hiv|pregnan\w*|miscarriage)\b"#,
        #"\b(ssn|social security|passport number|password|pin code|routing number|account number|credit card)\b"#,
        #"\b\d{3}-\d{2}-\d{4}\b"#,  // looks like an SSN
    ]

    static func looksSensitive(_ text: String) -> Bool {
        patterns.contains { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }
}
