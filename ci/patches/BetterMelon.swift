import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum BetterMelon {
    struct Episode: Decodable, Identifiable {
        let anilistId: Int
        let number: Decimal
        let titles: [String: String?]?

        var id: Decimal { number }
        var numberText: String { NSDecimalNumber(decimal: number).stringValue }
        var title: String? {
            for language in ["ja_jp", "en_us", "en", "en_jp"] {
                if let text = titles?[language] ?? nil {
                    let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty { return title }
                }
            }
            return nil
        }
        var watchURL: URL {
            URL(string: "https://bettermelon.ru/watch/\(anilistId)/\(numberText)")!
        }
    }

    private struct Response: Decodable {
        struct Page: Decodable { let episodes: [Episode] }
        let success: Bool
        let data: Page?
    }

    static func animeID(_ link: String) -> Int? {
        guard let url = URL(string: link),
              ["anilist.co", "www.anilist.co"].contains(url.host?.lowercased()),
              ["https", "http"].contains(url.scheme?.lowercased()) else { return nil }
        let parts = url.path.split(separator: "/")
        guard parts.count >= 2, parts[0] == "anime", let id = Int(parts[1]), id > 0 else { return nil }
        return id
    }

    static func parse(_ data: Data, animeID: Int) throws -> [Episode] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.success, let page = response.data else { throw URLError(.badServerResponse) }
        var seen = Set<Decimal>()
        return page.episodes.filter {
            $0.anilistId == animeID && $0.number >= 0 && seen.insert($0.number).inserted
        }.sorted { $0.number < $1.number }
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func episodes(for animeID: Int, session: URLSession = .shared) async throws -> [Episode] {
        let url = URL(string: "https://api.bettermelon.ru/anime/\(animeID)/episodes")!
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 20))
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { return [] }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data, animeID: animeID)
    }
}
