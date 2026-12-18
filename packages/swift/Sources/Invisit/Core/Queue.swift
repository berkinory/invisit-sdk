import Foundation

struct Batch: Sendable {
    let context: BatchContext
    let events: [AppEvent]
    let dropped: Dropped
}

/* Events waiting to be sent, each with the batch context it was captured under. The caps drop the
   oldest event first and count it, so the server can say how much the device threw away. */
struct EventQueue: Sendable {
    private struct Item: Sendable, Codable {
        let event: AppEvent
        let ctx: Int
        let at: Date
        let bytes: Int
    }

    private struct Stored: Codable {
        let v: Int
        let contexts: [BatchContext]
        let events: [Item]
        let dropped: Dropped
    }

    private var contexts: [BatchContext] = []
    private var items: [Item] = []
    private var bytes = 0
    private(set) var dropped = Dropped()

    var count: Int { items.count }

    init() {}

    /* A queue written by another release, or damaged, is started over rather than trusted. */
    init(data: Data) {
        guard let stored = try? JSON.decode(Stored.self, from: data), stored.v == 1,
              stored.events.allSatisfy({ stored.contexts.indices.contains($0.ctx) }) else { return }
        contexts = stored.contexts
        items = stored.events
        bytes = items.reduce(0) { $0 + $1.bytes }
        dropped = stored.dropped
    }

    mutating func push(_ event: AppEvent, context: BatchContext, at date: Date) {
        let size = (try? JSON.encode(event).count) ?? 256
        items.append(Item(event: event, ctx: index(of: context), at: date, bytes: size))
        bytes += size
        while items.count > QueueLimits.maxEvents || bytes > QueueLimits.maxBytes, items.count > 1 {
            bytes -= items.removeFirst().bytes
            dropped.overflow += 1
        }
    }

    /* The oldest events that share one context, within the limits given. */
    mutating func next(now: Date, maxEvents: Int, maxBytes: Int) -> Batch? {
        expire(now: now)
        guard let first = items.first else { return nil }
        var events: [AppEvent] = []
        var size = 0
        for item in items {
            if item.ctx != first.ctx || events.count == maxEvents { break }
            if !events.isEmpty && size + item.bytes > maxBytes { break }
            events.append(item.event)
            size += item.bytes
        }
        return Batch(context: contexts[first.ctx], events: events, dropped: dropped)
    }

    /* Removes what a batch carried, and the drop counts it reported. */
    mutating func settle(_ batch: Batch) {
        let sent = Set(batch.events.map(\.eventId))
        items.removeAll { sent.contains($0.event.eventId) }
        bytes = items.reduce(0) { $0 + $1.bytes }
        dropped.overflow = max(0, dropped.overflow - batch.dropped.overflow)
        dropped.expired = max(0, dropped.expired - batch.dropped.expired)
    }

    mutating func clear() {
        self = EventQueue()
    }

    /* The queue as written to disk, without the contexts no event uses any more. */
    mutating func encoded() -> Data? {
        let live = Set(items.map(\.ctx)).sorted()
        var remap: [Int: Int] = [:]
        for (new, old) in live.enumerated() { remap[old] = new }
        contexts = live.map { contexts[$0] }
        items = items.map { Item(event: $0.event, ctx: remap[$0.ctx]!, at: $0.at, bytes: $0.bytes) }
        return try? JSON.encode(Stored(v: 1, contexts: contexts, events: items, dropped: dropped))
    }

    private mutating func expire(now: Date) {
        let before = items.count
        items.removeAll { now.timeIntervalSince($0.at) >= QueueLimits.maxAge }
        let expired = before - items.count
        if expired > 0 {
            dropped.expired += expired
            bytes = items.reduce(0) { $0 + $1.bytes }
        }
    }

    private mutating func index(of context: BatchContext) -> Int {
        if let known = contexts.firstIndex(of: context) { return known }
        contexts.append(context)
        return contexts.count - 1
    }
}
