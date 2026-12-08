import SwiftUI

@available(iOS 16.0, *)
struct BetterMelonEpisodes: View {
    let animeID: Int
    @State private var episodes: [BetterMelon.Episode] = []
    let title: String
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        List {
            if loading {
                ProgressView("Загружаю серии…")
            } else if failed {
                Text("Не удалось загрузить серии с Bettermelon.")
                Button("Повторить") { attempt += 1 }
            } else if episodes.isEmpty {
                Text("На Bettermelon пока нет серий этого аниме.")
            } else {
                ForEach(episodes) { episode in
                    NavigationLink {
                        BetterMelonEpisodeView(episode: episode, title: title)
                    } label: {
                        VStack(alignment: .leading) {
                            Text("Серия " + episode.numberText)
                            if let title = episode.title {
                                Text(title).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Серии")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) {
            loading = true
            failed = false
            do {
                let found = try await BetterMelon.episodes(for: animeID)
                try Task.checkCancellation()
                episodes = found
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            loading = false
        }
    }
}

@available(iOS 16.0, *)
private struct BetterMelonEpisodeView: View {
    let episode: BetterMelon.Episode
    let title: String

    @State private var playback: BetterMelon.Playback?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let playback {
                NativeVideoPlayerScreen(url: playback.url, online: playback)
            } else if let error {
                VStack(spacing: 12) {
                    Text(error)
                    Button("Повторить") { attempt += 1 }
                }
                .padding()
            } else {
                ProgressView("Подключаю видео…")
            }
        }
        .task(id: attempt) {
            error = nil
            do {
                let found = try await BetterMelon.playback(for: episode, title: title)
                try Task.checkCancellation()
                playback = found
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error is BetterMelon.PlaybackError
                    ? error.localizedDescription : "Не удалось загрузить видео с Bettermelon."
            }
        }
    }
}

/// Настройки → Диагностика → «Проверки»: each check says what works on this phone. A new check is one more line in
/// `all`.
@available(iOS 16.0, *)
enum DiagnosticChecks {
    /// the run number of the GitHub build (the app version stays the same between builds)
    static let build = "@@BUILD@@"

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    @MainActor
    static let all: [(String, @MainActor () async throws -> String)] = [
        ("Сборка", {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            return "\(version) (сборка \(build)), iOS \(UIDevice.current.systemVersion), \(UIDevice.current.model)"
        }),
        ("Свободное место", {
            let values = try URL(fileURLWithPath: NSHomeDirectory())
                .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            let free = values.volumeAvailableCapacityForImportantUsage ?? 0
            return "\(free / 1_000_000_000) ГБ"
        }),
        ("Ключ Jimaku", {
            guard JimakuKeychain.read() != nil else { throw Failure(message: "нет ключа: «+» → «Ключ Jimaku»") }
            return "есть"
        }),
        ("Поиск в Jimaku", {
            guard let key = JimakuKeychain.read() else { throw Failure(message: "нет ключа") }
            let found = try await JimakuService.search("Frieren", key: key)
            guard !found.isEmpty else { throw Failure(message: "ответ пустой") }
            return "найдено \(found.count)"
        }),
        ("Серии Bettermelon", {
            let episodes = try await BetterMelon.episodes(for: 154587)
            guard !episodes.isEmpty else { throw Failure(message: "список серий пуст") }
            return "Frieren: серий — \(episodes.count)"
        }),
        ("Показ экрана поверх приложения", {
            guard let top = topController() else { throw Failure(message: "нет окна") }
            let probe = UIHostingController(rootView: Text("Проверка показа"))
            top.present(probe, animated: true)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let shown = probe.view.window != nil
            probe.dismiss(animated: true)
            guard shown else { throw Failure(message: "экран не появился над \(type(of: top))") }
            return "работает над \(type(of: top))"
        }),
    ]

    /// The screen on top of the app: modal screens shown by UIKit are presented from it.
    @MainActor
    static func topController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        guard var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else { return nil }
        while let shown = top.presentedViewController, !shown.isBeingDismissed {
            top = shown
        }
        return top
    }

    @MainActor
    static func runAll() async -> String {
        var lines: [String] = []
        for (name, check) in all {
            do {
                lines.append("✓ \(name): " + (try await check()))
            } catch {
                lines.append("✗ \(name): \(error.localizedDescription)")
            }
        }
        let text = lines.joined(separator: "\n")
        CrashTrail.mark("проверки:\n" + text)
        return text
    }
}

@available(iOS 16.0, *)
struct DiagnosticChecksSection: View {
    @State private var report = ""
    @State private var running = false

    var body: some View {
        Section {
            if !report.isEmpty {
                Text(report)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                Button("Скопировать") {
                    UIPasteboard.general.string = report
                }
            }
            Button(running ? "Проверяю…" : "Запустить проверки") {
                running = true
                Task {
                    report = await DiagnosticChecks.runAll()
                    running = false
                }
            }
            .disabled(running)
        } header: {
            Text("Проверки")
        } footer: {
            Text("Результат проверок записывается в журнал выше.")
        }
    }
}
