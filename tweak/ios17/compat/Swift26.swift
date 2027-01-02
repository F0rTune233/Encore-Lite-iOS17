// The standard library of iOS 26: AsyncThrowingStream.Continuation is Equatable there.
// Module Swift (module-abi-name). SerialExecutor.isIsolatingCurrentContext is already in
// shims/missing/runtime/ExecutorDefaults.swift, so it is not repeated here.
import _Concurrency

extension AsyncThrowingStream.Continuation: Equatable {
    // One reference to the stream's storage.
    public static func == (a: Self, b: Self) -> Bool { unsafeBitCast(a, to: UInt.self) == unsafeBitCast(b, to: UInt.self) }
}

// Swift 6.2 Task / UnsafeCurrentTask priority escalation (iOS 26+).
// iOS 17's libswift_Concurrency has no public priority-escalation API; no-op safely.
extension Task {
    @_silgen_name("$sScT16escalatePriority2toyScP_tF")
    public func encoreEscalatePriority17(to newPriority: TaskPriority) {}
}

extension UnsafeCurrentTask {
    @_silgen_name("$sSct16escalatePriority2toyScP_tF")
    public func encoreEscalatePriority17(to newPriority: TaskPriority) {}
}
