import KeyboardCore
import KeyboardStore

@MainActor
final class ClipboardDragPreparation {
    typealias Content = ClipboardHistory.Item.Content

    private struct Request {
        let content: Content
        let epoch: Int
        let maximumBytes: Int
    }

    private let store: ClipboardStore
    private let canDrag: @MainActor () -> Bool
    private let maximumItems: Int
    private let maximumBytes: Int
    private var generation: Int?
    private var epoch = 0
    private var visible: [Content] = []
    private var preferred: Content?
    private var attempted: [Content: Int] = [:]
    private var ready: [Content: ClipboardStore.ProviderBatch] = [:]
    private(set) var pending: Task<Void, Never>?

    var byteCount: Int { ready.values.reduce(0) { $0 + $1.byteCount } }

    init(
        store: ClipboardStore, maximumItems: Int = 12,
        maximumBytes: Int = ClipboardStore.maximumRepresentationBytes,
        canDrag: @escaping @MainActor () -> Bool
    ) {
        self.store = store
        self.maximumItems = max(0, min(12, maximumItems))
        self.maximumBytes = max(0, min(ClipboardStore.maximumRepresentationBytes, maximumBytes))
        self.canDrag = canDrag
    }

    func synchronize(_ contents: [Content], generation: Int, prioritizing content: Content? = nil) {
        guard canDrag() else { return invalidate() }
        if self.generation != generation {
            invalidate()
            self.generation = generation
        }
        var seen: Set<Content> = []
        var next = contents.filter { seen.insert($0).inserted }
        if let content, next.contains(content), preferred != content {
            preferred = content
            if ready[content] == nil {
                epoch += 1
                ready.removeAll()
                attempted.removeAll()
            }
        }
        if let preferred, let index = next.firstIndex(of: preferred) {
            next.insert(next.remove(at: index), at: 0)
        } else {
            preferred = nil
        }
        visible = Array(next.prefix(maximumItems))
        let allowed = Set(visible)
        ready = ready.filter { allowed.contains($0.key) }
        attempted = attempted.filter { allowed.contains($0.key) }
        start()
    }

    func batch(for content: Content) -> ClipboardStore.ProviderBatch? {
        guard canDrag() else {
            invalidate()
            return nil
        }
        guard visible.contains(content) else { return nil }
        return ready[content]
    }

    func invalidate() {
        epoch += 1
        generation = nil
        visible.removeAll()
        preferred = nil
        attempted.removeAll()
        ready.removeAll()
    }

    private func nextRequest() -> Request? {
        guard canDrag() else {
            invalidate()
            return nil
        }
        let remaining = maximumBytes - byteCount
        guard remaining > 0,
            let content = visible.first(where: { ready[$0] == nil && (attempted[$0] ?? -1) < remaining })
        else { return nil }
        attempted[content] = remaining
        return Request(content: content, epoch: epoch, maximumBytes: remaining)
    }

    private func start() {
        guard pending == nil, let first = nextRequest() else { return }
        let store = store
        pending = Task { [weak self] in
            var next: Request? = first
            while let request = next {
                if self?.isCurrent(request) == true {
                    let batch = await store.itemProviders(request.content, maximumBytes: request.maximumBytes)
                    self?.received(batch, for: request)
                }
                next = self?.nextRequest()
            }
            self?.pending = nil
        }
    }

    private func isCurrent(_ request: Request) -> Bool {
        canDrag() && request.epoch == epoch && visible.contains(request.content)
    }

    private func received(_ batch: ClipboardStore.ProviderBatch?, for request: Request) {
        guard canDrag() else { return invalidate() }
        guard request.epoch == epoch, visible.contains(request.content), let batch,
            batch.byteCount <= maximumBytes - byteCount
        else { return }
        ready[request.content] = batch
    }
}
