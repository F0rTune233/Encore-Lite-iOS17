// The standard library of iOS 26: AsyncThrowingStream.Continuation is Equatable there.
// Module Swift (module-abi-name). SerialExecutor.isIsolatingCurrentContext is already in
// shims/missing/runtime/ExecutorDefaults.swift, so it is not repeated here.
import _Concurrency

extension AsyncThrowingStream.Continuation: Equatable {
    // One reference to the stream's storage.
    public static func == (a: Self, b: Self) -> Bool { unsafeBitCast(a, to: UInt.self) == unsafeBitCast(b, to: UInt.self) }
}
