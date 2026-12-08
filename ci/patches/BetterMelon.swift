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

extension BetterMelon {
    struct Subtitle: Decodable {
        let url: String
        let name: String
        let size: Int
    }

    struct Playback {
        let url: URL
        let key: String
        let title: String
        let subtitles: [Subtitle]
    }

    private struct WatchInfo: Decodable {
        struct Anime: Decodable { let id: Int }
        let anime: Anime
        let episode: Episode
        let subtitles: [Subtitle]?
    }

    private struct WatchSource: Decodable {
        struct Payload: Decodable {
            struct Stream: Decodable {
                let source: URL
                let origin: String?
                let referer: String?
            }
            let source: Stream?
        }
        let data: Payload?
    }

    enum PlaybackError: LocalizedError {
        case unavailable

        var errorDescription: String? { "Bettermelon не предоставил видео для этой серии." }
    }

    static func parsePlayback(_ html: String, episode: Episode, title: String) throws -> Playback {
        // The watch page serializes episode metadata and the selected source as Next.js Flight records.
        let pattern = #"self\.__next_f\.push\((\[[^\r\n]*?\])\)</script>"#
        let decoder = JSONDecoder()
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(html.startIndex..., in: html)
        let records = regex.matches(in: html, range: range).compactMap { match -> String? in
            guard let payloadRange = Range(match.range(at: 1), in: html),
                  let script = try? JSONSerialization.jsonObject(with: Data(html[payloadRange].utf8)) as? [Any],
                  script.first as? Int == 1, script.count == 2 else { return nil }
            return script[1] as? String
        }.joined()
        var info: WatchInfo?
        var stream: WatchSource.Payload.Stream?
        for record in records.split(separator: "\n") {
            guard let separator = record.firstIndex(of: ":") else { continue }
            let payload = record[record.index(after: separator)...]
            guard payload.first == "{" else { continue }
            let data = Data(payload.utf8)
            if let entry = try? decoder.decode(WatchInfo.self, from: data),
               entry.anime.id == episode.anilistId, entry.episode.anilistId == episode.anilistId,
               entry.episode.number == episode.number {
                info = entry
            }
            if let candidate = (try? decoder.decode(WatchSource.self, from: data))?.data?.source,
               candidate.source.scheme == "https", candidate.source.host != nil,
               candidate.source.user == nil, candidate.source.password == nil,
               candidate.source.pathExtension.lowercased() == "m3u8" {
                stream = candidate
            }
        }
        guard let info, let stream else { throw PlaybackError.unavailable }
        var proxy = URLComponents(string: "https://proxy.bettermelon.ru/proxy")!
        proxy.queryItems = [URLQueryItem(name: "url", value: stream.source.absoluteString)]
        if let origin = stream.origin { proxy.queryItems?.append(URLQueryItem(name: "origin", value: origin)) }
        if let referer = stream.referer { proxy.queryItems?.append(URLQueryItem(name: "referer", value: referer)) }
        // URLSearchParams on the site escapes literal plus signs in nested URLs.
        proxy.percentEncodedQuery = proxy.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = proxy.url else { throw PlaybackError.unavailable }
        return Playback(url: url, key: "bettermelon-\(episode.anilistId)-\(episode.numberText)",
                        title: "\(title) · Серия \(episode.numberText)", subtitles: info.subtitles ?? [])
    }

    @available(iOS 16.0, macOS 13.0, *)
    static func playback(for episode: Episode, title: String) async throws -> Playback {
        let request = URLRequest(url: episode.watchURL, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.url?.host == episode.watchURL.host,
              let html = String(data: data, encoding: .utf8) else { throw PlaybackError.unavailable }
        return try parsePlayback(html, episode: episode, title: title)
    }
}
