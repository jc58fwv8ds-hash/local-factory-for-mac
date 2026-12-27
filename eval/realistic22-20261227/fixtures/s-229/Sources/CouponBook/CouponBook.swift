/// Tracks coupon codes and whether each has been redeemed.
public final class CouponBook {
    private var percentOff: [String: Int] = [:]
    private var redeemed: Set<String> = []

    public init() {}

    @discardableResult
    public func addCoupon(code: String, percentOff value: Int) -> Bool {
        guard (1...100).contains(value) else { return false }
        percentOff[code] = value
        return true
    }

    /// BUG: does not check `redeemed` at all, so the same code can be redeemed more than once.
    @discardableResult
    public func redeem(code: String) -> Bool {
        guard percentOff[code] != nil else { return false }
        redeemed.insert(code)
        return true
    }

    public func isRedeemed(_ code: String) -> Bool {
        redeemed.contains(code)
    }
}
