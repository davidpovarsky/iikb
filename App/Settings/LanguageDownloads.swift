import Foundation
import KeyboardStore

/// The languages' word data, downloaded on a tap from where the manifest says, checked against its size and SHA-256
/// before it's put in place (`LanguageFiles`, `Download`), so the keyboard never reads a file cut short or changed on the
/// way. A download that fails keeps what it got and goes on from there on Try Again; Cancel drops it.
@Observable final class LanguageDownloads {
    static let shared = LanguageDownloads()

    enum State: Equatable {
        case absent
        case downloading(Double)
        case failed(String)
        case ready
    }

    let items = LanguageFiles.downloads
    private(set) var states: [String: State] = [:]
    private var running: [String: Task<Void, Never>] = [:]
    private var resumeData: [String: Data] = [:]
    /// Downloads started from a tap on the language itself, which it becomes once it's here.
    private var picking: Set<String> = []
    var picked: (String) -> Void = { _ in }
    private var merging: Task<Void, Never>?

    private init() {}

    func state(of id: String) -> State {
        ["en", "he"].contains(id) ? .ready : states[id] ?? .absent
    }

    /// What's on disk now, keeping a download under way. A list an older build downloaded is downloaded again as this
    /// build's manifest names it, while the keyboard goes on with the old one until it's here.
    func reload() {
        for (id, item) in items where running[id] == nil {
            if LanguageFiles.isCurrent(id, as: item),
                LanguageFiles.networkDownloads[id] == nil || LanguageFiles.isNetworkCurrent(id)
            {
                states[id] = .ready
            } else if LanguageFiles.has(id) {
                download(id)
            } else if states[id] == nil || states[id] == .ready {
                states[id] = .absent
            }
        }
        merge()
    }

    /// Serialize app-side dictionary creation; no large merge runs inside the keyboard extension.
    func merge() {
        merging = Task { [merging] in
            await merging?.value
            let ids = SettingsModel.shared.settings.languages.map(\.id)
            let changed = await Task.detached(priority: .utility) { LanguageFiles.merge(ids) }.value
            if changed { SettingsModel.shared.update { _ in } }
        }
    }

    func download(_ id: String, thenPick: Bool = false) {
        if thenPick { picking.insert(id) }
        guard let item = items[id], running[id] == nil else { return }
        states[id] = .downloading(0)
        running[id] = Task { [weak self] in
            let result: Result<Void, Download.Failure>
            let needsWords = !LanguageFiles.isCurrent(id, as: item)
            let model = LanguageFiles.isNetworkCurrent(id) ? nil : LanguageFiles.networkDownloads[id]
            let wordBytes = needsWords ? item.size : 0
            let total = Double(max(1, wordBytes + (model?.size ?? 0)))
            var asset = id + ".lexicon"
            do throws(Download.Failure) {
                if needsWords {
                    try await LanguageFiles.install(id, from: item, resumingFrom: self?.resumeData[asset]) { done in
                        Task { @MainActor in
                            guard let self, case .downloading = self.states[id] else { return }
                            self.states[id] = .downloading(Double(wordBytes) * done / total)
                        }
                    }
                }
                if let model, !Task.isCancelled {
                    asset = id + ".network"
                    try await LanguageFiles.installNetwork(id, resumingFrom: self?.resumeData[asset]) { done in
                        Task { @MainActor in
                            guard let self, case .downloading = self.states[id] else { return }
                            self.states[id] = .downloading((Double(wordBytes) + Double(model.size) * done) / total)
                        }
                    }
                }
                result = .success(())
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            self?.finish(id, result, asset: asset)
        }
    }

    func cancel(_ id: String) {
        running[id]?.cancel()
        running[id] = nil
        resumeData[id + ".lexicon"] = nil
        resumeData[id + ".network"] = nil
        picking.remove(id)
        states[id] = LanguageFiles.has(id) ? .ready : .absent
    }

    func remove(_ id: String) {
        cancel(id)
        LanguageFiles.remove(id)
        states[id] = .absent
        merge()
    }

    private func finish(_ id: String, _ result: Result<Void, Download.Failure>, asset: String) {
        guard running[id] != nil else { return }
        running[id] = nil
        switch result {
        case .success:
            resumeData[id + ".lexicon"] = nil
            resumeData[id + ".network"] = nil
            states[id] = .ready
            if picking.remove(id) != nil { picked(id) }
            SettingsModel.shared.update { _ in }
            merge()
        case .failure(let failure):
            resumeData[asset] = failure.resumeData
            states[id] = .failed(failure.reason)
            // The optional model must never prevent a verified dictionary from being used.
            if asset.hasSuffix(".network"), LanguageFiles.has(id) {
                if picking.remove(id) != nil { picked(id) }
                SettingsModel.shared.update { _ in }
                merge()
            }
        }
    }
}
