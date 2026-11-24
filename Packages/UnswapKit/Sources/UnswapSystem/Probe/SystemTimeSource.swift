import Darwin
import Foundation
import UnswapCore

public struct SystemTimeSource: TimeSource {
    public init() {}

    public func now() -> TimeReading {
        TimeReading(
            wall: .seconds(Date().timeIntervalSince1970),
            continuous: .nanoseconds(MachTime.nanoseconds(forTicks: mach_continuous_time())),
            suspending: .nanoseconds(MachTime.nanoseconds(forTicks: mach_absolute_time()))
        )
    }
}
