public enum PriceRounder {
    // BUG: truncates instead of rounding to the nearest cent.
    public static func toCents(_ amount: Double) -> Int {
        Int(amount)
    }
}
