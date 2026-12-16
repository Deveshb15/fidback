/// The ink on screen for the view you're marking up, across displays, in the order you drew it.
public struct Sheet<Display: Hashable> {
    public private(set) var marks: [(display: Display, mark: Mark)] = []

    public init() {}

    public var isEmpty: Bool { marks.isEmpty }

    public func marks(on display: Display) -> [Mark] {
        marks.filter { $0.display == display }.map(\.mark)
    }

    public mutating func add(_ mark: Mark, on display: Display) {
        marks.append((display, mark))
    }

    /// Removes the last mark drawn on any display; returns where it was so that display can redraw.
    @discardableResult
    public mutating func undo() -> Display? {
        marks.popLast()?.display
    }

    /// Everything on screen, grouped by display, for one shot per display. Leaves the sheet empty.
    public mutating func take() -> [Display: [Mark]] {
        defer { marks = [] }
        return Dictionary(grouping: marks, by: \.display).mapValues { $0.map(\.mark) }
    }

    /// Puts back ink whose shot failed, under anything drawn since, so nothing is lost and order holds.
    public mutating func restore(_ ink: [Mark], on display: Display) {
        marks.insert(contentsOf: ink.map { (display, $0) }, at: 0)
    }
}
