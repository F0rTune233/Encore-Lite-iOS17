// Observation.Observations (Swift 6.2 / iOS 26): an async sequence that emits again whenever an
// @Observable property read by its closure changes. iOS 17.0's libswiftObservation has
// ObservationRegistrar and withObservationTracking, but not Observations.
//
// Antigravity 1.1 (minimum iOS 26) imports the six concrete symbols below. The patcher makes them
// weak; the missing async function pointer (next(...)Tu) is then NULL and the app dereferences it.
// This compiles Apple's Swift 6.2 implementation (release/6.2's Observations.swift), with one
// deliberate change:
//
//  * No AsyncSequence / AsyncIteratorProtocol conformance descriptors are emitted. Swift 6.0
//    changed those protocols (Failure associated type, next(isolation:)) and iOS 17.0 still has
//    the Swift 5.9 layouts, so a Swift 6 witness table for them is not ABI-compatible. Antigravity
//    does not import either conformance descriptor; it calls makeAsyncIterator() and
//    next(isolation:) directly. Leaving the conformances off keeps its direct calls working without
//    registering witness tables that the iOS 17 runtime would misread. A client that needs the
//    conformance would need a separate Swift 5.9-shaped backport.
//
// The Swift 6.2 source is used because the CI toolchain is Swift 6.3.3 and iOS 17.0 has the
// Swift 5.9 withObservationTracking(_:onChange:) it calls. The Swift 6.4 source's newer
// withObservationTracking(options:_:onChange:) branch is not needed and would reference
// Observation symbols that iOS 17 does not have.
//
// The locking helper is a copy of Observation/Locking.swift from swift-6.4.2, whose os_unfair_lock
// implementation needs no private symbols (the 6.2 version calls _swift_observation_lock_*, which
// iOS 17.0 does not export). Internal names are changed so it cannot collide with
// libswiftObservation's own _ManagedCriticalState. Compiled with -module-abi-name Observation, so
// the public names are Apple's.
import _Concurrency
import Observation
import Darwin

// MARK: - Local _ManagedCriticalState (Observation/Locking.swift)

struct EncoreObservationLock {
  typealias Primitive = os_unfair_lock
  typealias PlatformLock = UnsafeMutablePointer<Primitive>
  let platformLock: PlatformLock

  private init(_ platformLock: PlatformLock) {
    self.platformLock = platformLock
  }

  fileprivate static func initialize(_ platformLock: PlatformLock) {
    platformLock.initialize(to: os_unfair_lock())
  }

  fileprivate static func deinitialize(_ platformLock: PlatformLock) {
    platformLock.deinitialize(count: 1)
  }

  fileprivate static func lock(_ platformLock: PlatformLock) {
    os_unfair_lock_lock(platformLock)
  }

  fileprivate static func unlock(_ platformLock: PlatformLock) {
    os_unfair_lock_unlock(platformLock)
  }

  static func allocate() -> EncoreObservationLock {
    let platformLock = PlatformLock.allocate(capacity: 1)
    initialize(platformLock)
    return EncoreObservationLock(platformLock)
  }

  func deinitialize() {
    EncoreObservationLock.deinitialize(platformLock)
    platformLock.deallocate()
  }

  func lock() { EncoreObservationLock.lock(platformLock) }
  func unlock() { EncoreObservationLock.unlock(platformLock) }
}

struct _EncoreObservationManagedCriticalState<State> {
  private final class LockedBuffer: ManagedBuffer<State, EncoreObservationLock.Primitive> {
    deinit {
      withUnsafeMutablePointerToElements { EncoreObservationLock.deinitialize($0) }
    }
  }

  private let buffer: ManagedBuffer<State, EncoreObservationLock.Primitive>

  init(_ initial: State) {
    buffer = LockedBuffer.create(minimumCapacity: 1) { buffer in
      buffer.withUnsafeMutablePointerToElements { EncoreObservationLock.initialize($0) }
      return initial
    }
  }

  func withCriticalRegion<R>(_ critical: (inout State) throws -> R) rethrows -> R {
    try buffer.withUnsafeMutablePointers { header, lock in
      EncoreObservationLock.lock(lock)
      defer { EncoreObservationLock.unlock(lock) }
      return try critical(&header.pointee)
    }
  }
}

extension _EncoreObservationManagedCriticalState: @unchecked Sendable where State: Sendable {}

// MARK: - Task cancellation while awaiting willChange (Swift 6.2 Observations.swift)

@usableFromInline
@_silgen_name("swift_task_addCancellationHandler")
func _taskAddCancellationHandler(handler: () -> Void) -> UnsafeRawPointer

@usableFromInline
@_silgen_name("swift_task_removeCancellationHandler")
func _taskRemoveCancellationHandler(record: UnsafeRawPointer)

func withIsolatedTaskCancellationHandler<T: Sendable>(
  operation: @isolated(any) () async throws -> T,
  onCancel handler: @Sendable () -> Void,
  isolation: isolated (any Actor)? = #isolation
) async rethrows -> T {
  // Unconditionally add the cancellation record to the task. If the task was already cancelled,
  // the handler runs right away.
  let record = _taskAddCancellationHandler(handler: handler)
  defer { _taskRemoveCancellationHandler(record: record) }

  return try await operation()
}

// MARK: - Observation.Observations (Observation/Observations.swift)

/// An asynchronous sequence generated from a closure that tracks the transactional changes of @Observable types.
@available(SwiftStdlib 6.2, *)
public struct Observations<Element: Sendable, Failure: Error>: Sendable {
  public enum Iteration: Sendable {
    case next(Element)
    case finish
  }

  struct State {
    enum Continuation {
      case cancelled
      case active(UnsafeContinuation<Void, Never>)
      func resume() {
        switch self {
        case .cancelled: break
        case .active(let continuation): continuation.resume()
        }
      }
    }
    var id = 0
    var continuations: [Int: Continuation] = [:]
    var dirty = false

    // Create a generation id for the unique identification of the continuations; this allows
    // the shared awaiting of the willSets.
    static func generation(_ state: _EncoreObservationManagedCriticalState<State>) -> Int {
      state.withCriticalRegion { state in
        defer { state.id &+= 1 }
        return state.id
      }
    }

    // The cancellation of awaiting on willSet only ferries in resuming early; the caller checks
    // whether the task is actually cancelled after awaiting the willSet.
    static func cancel(_ state: _EncoreObservationManagedCriticalState<State>, id: Int) {
      state.withCriticalRegion { state in
        guard let continuation = state.continuations.removeValue(forKey: id) else {
          // No continuation was active (e.g. cancelled at the start). Put a tombstone in to gate
          // a later resumption.
          state.continuations[id] = .cancelled
          return nil as Continuation?
        }
        return continuation
      }?.resume()
    }

    // Fire off all awaiting willChange continuations so they are no longer pending.
    static func emitWillChange(_ state: _EncoreObservationManagedCriticalState<State>) {
      let continuations = state.withCriticalRegion { state in
        // If there are no continuations, mark the state dirty; unconditionally setting it would
        // produce duplicate events (one for dirty and one for the continuation).
        if state.continuations.count == 0 {
          state.dirty = true
        }
        defer {
          state.continuations.removeAll()
        }
        return state.continuations.values
      }
      for continuation in continuations {
        continuation.resume()
      }
    }

    // Install a willChange continuation into the set of continuations; the id must be locally
    // unique to the active calls of next.
    static func willChange(
      isolation iterationIsolation: isolated (any Actor)? = #isolation,
      state: _EncoreObservationManagedCriticalState<State>,
      id: Int
    ) async {
      // Swift 6.2 calls the isolated overload; it is available since iOS 13 in the Swift 5.9
      // runtime and does not need a newer libswift_Concurrency.
      return await withUnsafeContinuation(isolation: iterationIsolation) { continuation in
        state.withCriticalRegion { state in
          defer { state.dirty = false }
          switch state.continuations[id] {
          case .cancelled:
            return continuation as UnsafeContinuation<Void, Never>?
          case .active:
            // The Iterator itself is not shared across isolations; a shared id is an internal
            // bookkeeping failure.
            fatalError("Iterator incorrectly shared across task isolations")
          case .none:
            if state.dirty {
              return continuation
            } else {
              state.continuations[id] = .active(continuation)
              return nil
            }
          }
        }?.resume()
      }
    }
  }

  // @isolated(any) closures cannot be composed and retain or forward their isolation.
  enum Emit {
    case iteration(@isolated(any) @Sendable () throws(Failure) -> Iteration)
    case element(@isolated(any) @Sendable () throws(Failure) -> Element)

    var isolation: (any Actor)? {
      switch self {
      case .iteration(let closure): closure.isolation
      case .element(let closure): closure.isolation
      }
    }
  }

  let state: _EncoreObservationManagedCriticalState<State>
  let emit: Emit

  internal init(emit: Emit) {
    self.emit = emit
    self.state = _EncoreObservationManagedCriticalState(State())
  }

  /// Constructs an asynchronous sequence for a given closure by tracking changes of @Observable
  /// types. The emit closure is responsible for extracting a value out of one or many such types.
  public init(
    @_inheritActorContext _ emit: @escaping @isolated(any) @Sendable () throws(Failure) -> Element
  ) {
    self.init(emit: .element(emit))
  }

  /// Constructs an asynchronous sequence whose emit closure returns .next(value) or .finish and
  /// keeps being called until it returns .finish or throws.
  public static func untilFinished(
    @_inheritActorContext _ emit: @escaping @isolated(any) @Sendable () throws(Failure) -> Iteration
  ) -> Observations<Element, Failure> {
    .init(emit: .iteration(emit))
  }

  public struct Iterator {
    // The state ivar stores the critical region for mutation state and identifies termination
    // of this sequence.
    var state: _EncoreObservationManagedCriticalState<State>?
    let emit: Emit
    var started = false

    // Primary implementation of the tracking; it is called on the isolation of the construction.
    fileprivate static func trackEmission(
      isolation trackingIsolation: isolated (any Actor)?,
      state: _EncoreObservationManagedCriticalState<State>,
      emit: Emit
    ) throws(Failure) -> Iteration {
      // The Swift 5.9 withObservationTracking does not handle a throwing closure, so ferry the
      // result through Result; an error is also an iteration state transition and terminates the
      // sequence.
      let result = withObservationTracking {
        switch emit {
        case .element(let element):
          Result(catching: element).map { Iteration.next($0) }
        case .iteration(let iteration):
          Result(catching: iteration)
        }
      } onChange: { [state] in
        // Resume every awaiting continuation that waits for a willSet.
        State.emitWillChange(state)
      }
      return try result.get()
    }

    fileprivate mutating func terminate(throwing failure: Failure? = nil, id: Int) throws(Failure) -> Element? {
      // Purely defensive against leaking iteration generation ids.
      state?.withCriticalRegion { state in
        state.continuations.removeValue(forKey: id)
      }?.resume()
      // Flag the sequence as terminal by clearing the state.
      state = nil
      if let failure {
        throw failure
      } else {
        return nil
      }
    }

    fileprivate mutating func trackEmission(
      isolation iterationIsolation: isolated (any Actor)?,
      state: _EncoreObservationManagedCriticalState<State>,
      id: Int
    ) async throws(Failure) -> Element? {
      guard !Task.isCancelled else {
        // The task was cancelled while awaiting a willChange; terminate properly.
        return try terminate(id: id)
      }
      // Start by tracking the emission directly on the isolation of the construction.
      switch try await Iterator.trackEmission(isolation: emit.isolation, state: state, emit: emit) {
      case .finish: return try terminate(id: id)
      case .next(let element): return element
      }
    }

    public mutating func next(
      isolation iterationIsolation: isolated (any Actor)? = #isolation
    ) async throws(Failure) -> Element? {
      // Early exit if the sequence is terminal already.
      guard let state else { return nil }
      // Set up an id for this generation.
      let id = State.generation(state)
      do {
        // Either tracking has never started and we prime the pump for this iterator, or it has
        // started and we await a change.
        if !started {
          started = true
          return try await trackEmission(isolation: iterationIsolation, state: state, id: id)
        } else {
          // Wait for willChange (not the value itself). The next await for the emission then
          // resumes at the trailing edge of the mutation, bounding the transaction by the
          // isolation of the mutation.
          await withIsolatedTaskCancellationHandler(operation: {
            await State.willChange(isolation: iterationIsolation, state: state, id: id)
          }, onCancel: {
            // Ensure to clean out the continuation upon cancellation.
            State.cancel(state, id: id)
          }, isolation: iterationIsolation)
          return try await trackEmission(isolation: iterationIsolation, state: state, id: id)
        }
      } catch {
        // The user's closure threw a failure: propagate it and terminate the sequence.
        return try terminate(throwing: error, id: id)
      }
    }
  }

  public func makeAsyncIterator() -> Iterator {
    Iterator(state: state, emit: emit)
  }
}
