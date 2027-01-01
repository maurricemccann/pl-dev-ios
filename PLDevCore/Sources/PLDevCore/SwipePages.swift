/// A row of pages driven by one value: where it sits while a finger drags, and where it lands on release.
public enum SwipePages {
    /// In pages. A drag to the left (negative) goes forward; it never passes the neighbour or the allowed ends.
    public static func position(page: Int, drag: Double, width: Double, in range: ClosedRange<Int>) -> Double {
        guard width > 0 else { return Double(page) }
        let low = min(page, max(range.lowerBound, page - 1)), high = max(page, min(range.upperBound, page + 1))
        return min(max(Double(page) - drag / width, Double(low)), Double(high))
    }

    /// `predicted` is where the finger is heading. A third of the width turns the page; anything less goes back.
    public static func settle(page: Int, predicted: Double, width: Double, in range: ClosedRange<Int>) -> Int {
        if predicted < -width / 3, page < range.upperBound { return page + 1 }
        if predicted > width / 3, page > range.lowerBound { return page - 1 }
        return page
    }
}
