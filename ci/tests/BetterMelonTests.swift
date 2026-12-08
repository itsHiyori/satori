import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private final class EpisodeResponse: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        precondition(url.host == "api.bettermelon.ru" && url.lastPathComponent == "episodes")
        let id = url.deletingLastPathComponent().lastPathComponent
        let status: Int
        let body: String
        switch id {
        case "21":
            status = 200
            body = #"{"success":true,"data":{"episodes":[{"anilistId":21,"number":1}]}}"#
        case "22":
            status = 404
            body = ""
        case "23":
            status = 200
            body = "<html>Maintenance</html>"
        case "24":
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        default:
            status = 503
            body = ""
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main
enum BetterMelonTests {
    static func main() async throws {
        precondition(BetterMelon.animeID("https://anilist.co/anime/21/ONE-PIECE/?ref=catalog") == 21)
        for invalid in ["https://anilist.co/manga/21", "https://example.com/anime/21", "https://anilist.co/anime/0"] {
            precondition(BetterMelon.animeID(invalid) == nil)
        }
        let fixture = """
        {"success":true,"data":{"episodes":[
          {"anilistId":21,"number":12.5,"titles":{"ja_jp":"  ","en_us":"Special"}},
          {"anilistId":21,"number":1,"titles":null},
          {"anilistId":21,"number":1},
          {"anilistId":22,"number":3}
        ]}}
        """
        let episodes = try BetterMelon.parse(Data(fixture.utf8), animeID: 21)
        precondition(episodes.map(\.numberText) == ["1", "12.5"])
        precondition(episodes[1].title == "Special")
        precondition(episodes[1].watchURL.absoluteString == "https://bettermelon.ru/watch/21/12.5")
        let empty = try BetterMelon.parse(Data(#"{"success":true,"data":{"episodes":[]}}"#.utf8), animeID: 21)
        precondition(empty.isEmpty)
        for invalid in ["{}", #"{"success":false}"#, #"{"success":true,"data":{}}"#] {
            precondition((try? BetterMelon.parse(Data(invalid.utf8), animeID: 21)) == nil)
        }
        let metadata = #"a:{"anime":{"id":21},"episode":{"anilistId":21,"number":12.5},"subtitles":[{"url":"https://jimaku.cc/sample.ass","name":"sample.ass","size":100}]}"#
        let source = #"b:{"data":{"provider":"demo","source":{"source":"https://video.example/master.m3u8?token=a+b&part=1","origin":"https://origin.example","referer":"https://origin.example/"}}}"#
        func flight(_ value: String) throws -> String {
            let payload = try JSONSerialization.data(withJSONObject: [1, value + "\n"])
            return "<script>self.__next_f.push(" + String(decoding: payload, as: UTF8.self) + ")</script>"
        }
        let page = try flight(metadata) + flight(source)
        let playback = try BetterMelon.parsePlayback(page, episode: episodes[1], title: "One Piece")
        precondition(playback.key == "bettermelon-21-12.5")
        precondition(playback.subtitles.count == 1 && playback.url.host == "proxy.bettermelon.ru")
        precondition(playback.url.absoluteString.contains("%2B"))
        let upstream = URLComponents(url: playback.url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        precondition(upstream == "https://video.example/master.m3u8?token=a+b&part=1")
        precondition((try? BetterMelon.parsePlayback(page, episode: episodes[0], title: "")) == nil)
        let unavailable = try flight(metadata) + flight(#"b:{"data":{"source":null}}"#)
        precondition((try? BetterMelon.parsePlayback(unavailable, episode: episodes[1], title: "")) == nil)
        if #available(macOS 12.0, iOS 15.0, *) {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [EpisodeResponse.self]
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            let missing = try await BetterMelon.episodes(for: 22, session: session)
            precondition(missing.isEmpty)
            for id in [23, 24, 25] {
                let result = try? await BetterMelon.episodes(for: id, session: session)
                precondition(result == nil)
            }
            let recovered = try await BetterMelon.episodes(for: 21, session: session)
            precondition(recovered.map(\.numberText) == ["1"])
        }
    }
}
