import Darwin

public enum MachTime {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        let result = mach_timebase_info(&info)
        precondition(result == KERN_SUCCESS && info.denom != 0)
        return info
    }()

    public static func nanoseconds(forTicks ticks: UInt64) -> UInt64 {
        nanoseconds(forTicks: ticks, numerator: timebase.numer, denominator: timebase.denom)
    }

    static func nanoseconds(forTicks ticks: UInt64, numerator: UInt32, denominator: UInt32) -> UInt64 {
        let product = ticks.multipliedFullWidth(by: UInt64(numerator))
        let divisor = UInt64(denominator)
        guard product.high < divisor else { return UInt64.max }
        return divisor.dividingFullWidth(product).quotient
    }
}
