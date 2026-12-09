import Foundation

/// Read-only client for the Hevy public API (https://api.hevyapp.com/docs).
/// Requires a Hevy Pro API key, from hevy.com > Settings > Developer.
struct HevyClient {
    let apiKey: String
    var session: URLSession = .shared

    private static let baseURL = URL(string: "https://api.hevyapp.com/v1/")!
    private static let pageSize = 10 // API maximum for workouts and routines

    enum HevyError: LocalizedError {
        case unauthorized
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .unauthorized: return "Hevy rejected the API key. Check it and try again."
            case .http(let code): return "Hevy returned an error (HTTP \(code))."
            }
        }
    }

    func allWorkouts() async throws -> [HevyWorkout] {
        try await allPages(path: "workouts") { (page: HevyWorkoutPage) in (page.workouts, page.pageCount) }
    }

    func allRoutines() async throws -> [HevyRoutine] {
        try await allPages(path: "routines") { (page: HevyRoutinePage) in (page.routines, page.pageCount) }
    }

    private func allPages<Page: Decodable, Item>(
        path: String,
        unwrap: (Page) -> ([Item], Int)
    ) async throws -> [Item] {
        var items: [Item] = []
        var page = 1
        var pageCount = 1
        repeat {
            // Hevy answers 404 when there are no items at all.
            guard let decoded: Page = try await get(path, page: page) else { break }
            let (pageItems, count) = unwrap(decoded)
            items += pageItems
            pageCount = count
            page += 1
        } while page <= pageCount
        return items
    }

    private func get<T: Decodable>(_ path: String, page: Int) async throws -> T? {
        var components = URLComponents(url: Self.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "pageSize", value: String(Self.pageSize)),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(apiKey, forHTTPHeaderField: "api-key")
        request.setValue("application/json", forHTTPHeaderField: "accept")

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return try Self.decoder.decode(T.self, from: data)
        case 404: return nil
        case 401, 403: throw HevyError.unauthorized
        default: throw HevyError.http(status)
        }
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: string) ?? ISO8601DateFormatter().date(from: string) {
                return date
            }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date: \(string)"))
        }
        return decoder
    }()
}

// MARK: - API types

struct HevyWorkoutPage: Decodable {
    let page: Int
    let pageCount: Int
    let workouts: [HevyWorkout]
}

struct HevyRoutinePage: Decodable {
    let page: Int
    let pageCount: Int
    let routines: [HevyRoutine]
}

struct HevyWorkout: Decodable {
    let id: String
    let title: String
    let startTime: Date
    let endTime: Date?
    let exercises: [HevyExercise]
}

struct HevyRoutine: Decodable {
    let id: String
    let title: String
    let createdAt: Date?
    let exercises: [HevyExercise]
}

struct HevyExercise: Decodable {
    let index: Int
    let title: String
    let exerciseTemplateId: String?
    let sets: [HevySet]
}

struct HevySet: Decodable {
    let index: Int
    let type: String?
    let weightKg: Double?
    let reps: Int?
}
