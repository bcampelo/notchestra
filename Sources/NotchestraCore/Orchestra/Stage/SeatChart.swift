import Foundation

/// Where each agent sits on the stage (Palco): one fixed seat per agent of agents.json, in the order
/// of the catalog, on a semicircle behind the maestro. The seat (and with it the instrument) depends
/// only on the catalog, not on who plays this orchestra, so an agent sits in the same place in every
/// orchestra. Agents of a score that are not in the catalog sit after it, by id.
///
/// Seats run from the left end of the semicircle to the right end. Up to `singleRowLimit` seats fit
/// on one row; more seats alternate between a back row and a front row, so neighbors in the catalog
/// (often variants of the same CLI) do not sit on top of each other.
public struct SeatChart: Sendable, Equatable {
    /// Seats that fit on one row.
    public static let singleRowLimit = 7

    /// A point of the stage in unit coordinates: x from 0 (left) to 1 (right), y from 0 (back) to 1
    /// (front). The maestro stands at `maestro`, in front of the middle.
    public struct Point: Sendable, Equatable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public static let maestro = Point(x: 0.5, y: 0.94)

    public let seats: [String: Int]
    public let count: Int

    /// `catalog` in the order of agents.json; `extra` are the agents of the score (any order).
    public init(catalog: [String], extra: [String] = []) {
        var seats: [String: Int] = [:]
        for id in catalog where seats[id] == nil { seats[id] = seats.count }
        for id in Set(extra).subtracting(seats.keys).sorted() { seats[id] = seats.count }
        self.seats = seats
        count = seats.count
    }

    public func seat(of agentId: String) -> Int? { seats[agentId] }

    public func instrument(of agentId: String) -> Instrument? {
        seat(of: agentId).map { Instrument.of(seat: $0) }
    }

    /// Two rows once the seats do not fit on one.
    public var rows: Int { count > Self.singleRowLimit ? 2 : 1 }

    /// The place of a seat on the stage. The semicircle opens toward the audience: the middle seats
    /// are at the back, the ends come forward. The front row (odd seats with two rows) is a smaller arc.
    public func position(of seat: Int) -> Point {
        let slots = max(count, 1)
        // Spread over 160° (not the full half circle), so the ends do not reach the maestro's line.
        let t = slots == 1 ? 0.5 : Double(min(max(seat, 0), slots - 1)) / Double(slots - 1)
        let angle = (170 - 160 * t) * .pi / 180
        let front = rows == 2 && !seat.isMultiple(of: 2)
        let radiusX = front ? 0.36 : 0.46
        // The front row is a flatter arc well in front of the back row, so the two rows do not overlap.
        let radiusY = front ? 0.30 : 0.70
        let x = 0.5 + radiusX * cos(angle)
        let y = (front ? 0.80 : 0.78) - radiusY * sin(angle)
        return Point(x: x, y: y)
    }

    public func position(of agentId: String) -> Point? {
        seat(of: agentId).map(position(of:))
    }
}
