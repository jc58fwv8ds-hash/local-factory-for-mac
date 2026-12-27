public struct WorkerRoster: Sendable {
    public private(set) var workers: [Worker]
    public init(workers: [Worker]) { self.workers = workers }
    public func contains(_ worker: Worker) -> Bool { workers.contains(worker) }
}
