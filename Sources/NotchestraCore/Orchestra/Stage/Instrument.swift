/// The simple instrument a musician of the stage holds. Each seat has its own, so two agents side by
/// side never hold the same one, and an agent keeps its instrument from one orchestra to the next
/// (`SeatChart`).
public enum Instrument: String, Sendable, CaseIterable {
    case violin
    case cello
    case flute
    case trumpet
    case harp
    case drum
    case horn
    case clarinet

    /// "Violino", for the hover and accessibility.
    public var title: String {
        switch self {
        case .violin: "Violino"
        case .cello: "Violoncelo"
        case .flute: "Flauta"
        case .trumpet: "Trompete"
        case .harp: "Harpa"
        case .drum: "Tambor"
        case .horn: "Trompa"
        case .clarinet: "Clarinete"
        }
    }

    /// The instrument of a seat.
    public static func of(seat: Int) -> Instrument {
        allCases[((seat % allCases.count) + allCases.count) % allCases.count]
    }
}
