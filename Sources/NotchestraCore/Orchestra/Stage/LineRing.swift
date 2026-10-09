/// Circular buffer of the last `capacity` elements. Each tile of the stage keeps only the last lines
/// of its agents here; the full log stays in the `RunStore`.
public struct LineRing<Element: Sendable & Equatable>: Sendable, Equatable {
    public let capacity: Int
    private var storage: [Element] = []
    /// Index of the oldest element once the buffer is full.
    private var head = 0
    /// Elements appended since the start (or the last `removeAll`), including the dropped ones.
    public private(set) var appended = 0

    public init(capacity: Int) {
        precondition(capacity > 0, "LineRing needs room for at least one element")
        self.capacity = capacity
        storage.reserveCapacity(capacity)
    }

    public mutating func append(_ element: Element) {
        appended += 1
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[head] = element
            head = (head + 1) % capacity
        }
    }

    /// Oldest first.
    public var elements: [Element] {
        guard storage.count == capacity, head > 0 else { return storage }
        return Array(storage[head...] + storage[..<head])
    }

    public var count: Int { storage.count }
    public var isEmpty: Bool { storage.isEmpty }

    public var last: Element? {
        guard !storage.isEmpty else { return nil }
        return storage.count < capacity ? storage.last : storage[(head + capacity - 1) % capacity]
    }

    public mutating func removeAll() {
        storage.removeAll(keepingCapacity: true)
        head = 0
        appended = 0
    }

    public static func == (lhs: LineRing, rhs: LineRing) -> Bool {
        lhs.capacity == rhs.capacity && lhs.appended == rhs.appended && lhs.elements == rhs.elements
    }
}
