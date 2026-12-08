# Install the catalog player and the device diagnostics into the generated app.
import os
import pathlib


def once(text, old, new, label):
    assert text.count(old) == 1, "pattern not found exactly once: " + label
    return text.replace(old, new)


here = pathlib.Path(__file__).resolve().parent
hv = pathlib.Path("src/safari/iOS (App)/HelpView.swift")
s = hv.read_text(encoding="utf-8")

s = once(s, '''                Text("Синхронизация с расширением")
            }
''', '''                Text("Синхронизация с расширением")
            }

            if #available(iOS 16.0, *) {
                DiagnosticChecksSection()
            }
''', "diagnostics checks")
# The online episode uses the same player as a local file. Its progress key comes from the catalog,
# since the stream URL points at a proxy and can change between sessions.
begin = s.index("struct NativeVideoPlayerScreen: View {")
end = s.index("\nenum EmbeddedSubtitles", begin)
player = s[begin:end]
player = once(player, '''    let url: URL
''', '''    let url: URL
    let online: BetterMelon.Playback?
    @State private var onlineFailed = false

    private var mediaKey: String { online?.key ?? VideoKey.of(url) }
''', "online player input")
player = once(player, '''    init(url: URL) {
        self.url = url
        let options = NativeVideoPlayerScreen.makeOptions()
        options.startPlayTime = NativeVideoPlayerScreen.startTime(for: url)
''', '''    init(url: URL, online: BetterMelon.Playback? = nil) {
        self.url = url
        self.online = online
        let options = NativeVideoPlayerScreen.makeOptions()
        options.startPlayTime = NativeVideoPlayerScreen.startTime(for: online?.key ?? VideoKey.of(url))
''', "online player initial position")
player = player.replace("VideoKey.of(url)", "mediaKey")
player = player.replace("online?.key ?? mediaKey", "online?.key ?? VideoKey.of(url)")
player = once(player, '''    static func startTime(for url: URL) -> Double {
        let name = mediaKey
''', '''    static func startTime(for name: String) -> Double {
''', "player resume key")
player = once(player, '                Text(url.lastPathComponent)\n',
              '                Text(online?.title ?? url.lastPathComponent)\n', "player title")
player = once(player, '''        info[MPMediaItemPropertyTitle] = [title, JimakuName.episodeTag(name)].compactMap { $0 }.joined(separator: " · ")
''', '''        info[MPMediaItemPropertyTitle] = online?.title ?? [title, JimakuName.episodeTag(name)].compactMap { $0 }.joined(separator: " · ")
''', "lock screen title")
player = once(player, """            if controlsVisible {
                controlsLayer
            }
""", """            if controlsVisible {
                controlsLayer
            }
            if onlineFailed {
                VStack(spacing: 12) {
                    Text("Не удалось воспроизвести серию.")
                    Button("Вернуться к сериям") { dismiss() }
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
""", "stream playback error")
player = once(player, """        if let layer = coordinator.playerLayer {
            let player = layer.player
            if playing != player.isPlaying {
""", """        if let layer = coordinator.playerLayer {
            if online != nil, layer.state == .error, !onlineFailed {
                onlineFailed = true
            }
            let player = layer.player
            if playing != player.isPlaying {
""", "detect stream playback error")
player = once(player, '''    private func checkEnd() {
''', '''    private func checkEnd() {
        guard online == nil else { return }
''', "local next episode")
player = once(player, '''        syncMessage = HighlightData.diagnostic()
        if let sidecar''', '''        syncMessage = HighlightData.diagnostic()
        if let online {
            await loadOnlineSubtitles(online)
            return
        }
        if let sidecar''', "online subtitles")
player = once(player, '''    private func generatedSubtitleURL() -> URL? {
''', '''    @MainActor
    private func loadOnlineSubtitles(_ playback: BetterMelon.Playback) async {
        let files = playback.subtitles.map { JimakuService.FileEntry(url: $0.url, name: $0.name, size: $0.size) }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("bettermelon-subtitles", isDirectory: true)
        let previousChoice = UserDefaults.standard.string(forKey: subChoiceKey)
        for file in JimakuService.pickFiles(files, release: nil).prefix(3) {
            guard !Task.isCancelled else { break }
            let ext = (file.name as NSString).pathExtension.lowercased()
            let target = folder.appendingPathComponent(playback.key + ".ja").appendingPathExtension(ext)
            do {
                if !FileManager.default.fileExists(atPath: target.path) {
                    let downloaded = try await JimakuService.download(file, key: nil)
                    defer { try? FileManager.default.removeItem(at: downloaded) }
                    try Task.checkCancellation()
                    guard !EmbeddedSubtitles.cues(fromFile: downloaded).isEmpty else { continue }
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try Data(contentsOf: downloaded).write(to: target, options: .atomic)
                }
                let cues = EmbeddedSubtitles.cues(fromFile: target)
                guard !cues.isEmpty else { continue }
                externalURLs.append(target)
                if UserDefaults.standard.string(forKey: subChoiceKey) == previousChoice,
                   previousChoice == nil || previousChoice == "file:" + target.lastPathComponent {
                    activeExternal = target
                    externalCues = cues
                    usingExternal = true
                    coordinator.subtitleModel.selectedSubtitleInfo = nil
                }
                break
            } catch {
                if Task.isCancelled { break }
            }
        }
        guard !Task.isCancelled else { return }
        await NativeVideoEngine.autoSelectJapanese(coordinator: coordinator, pickSubtitle: false)
    }

    private func generatedSubtitleURL() -> URL? {
''', "load online subtitles in the native player")
s = s[:begin] + player + s[end:]
s = once(s, "static func download(_ file: FileEntry, key: String) async throws -> URL {",
         "static func download(_ file: FileEntry, key: String?) async throws -> URL {", "public subtitle download")

s += "\n" + (here / "BetterMelon.swift").read_text(encoding="utf-8")
swift = (here / "v230-stream.swift").read_text(encoding="utf-8")
s = s.rstrip("\n") + "\n" + swift.replace("@@BUILD@@", os.environ.get("GITHUB_RUN_NUMBER", "локальная"))
hv.write_text(s, encoding="utf-8")
