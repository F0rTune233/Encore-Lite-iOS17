// iOS 26 Slider ticks & enabledBounds compatibility for iOS 17.0. Module SwiftUI (module-abi-name).
// Compiled with -enable-experimental-feature ModuleSelector.
import Foundation
import SwiftUI

public protocol SliderTickContent<Value> {
    associatedtype Value: BinaryFloatingPoint
    associatedtype Body: RandomAccessCollection where Body.Element == EncoreSliderTicks26::SliderTick<Value>
    var body: Body { get }
}

public struct SliderTick<V: BinaryFloatingPoint>: EncoreSliderTicks26::SliderTickContent, Identifiable, Comparable, Equatable {
    public struct ID: Hashable, @unchecked Sendable {
        let value: V
    }

    public typealias Value = V
    public typealias Body = [EncoreSliderTicks26::SliderTick<V>]

    let value: V
    let label: AnyView?

    public var id: ID { ID(value: value) }
    public var body: [EncoreSliderTicks26::SliderTick<V>] { [self] }

    public init(_ value: V) {
        self.value = value
        self.label = nil
    }

    public init(_ titleResource: LocalizedStringResource, _ value: V) {
        self.value = value
        self.label = AnyView(Text(titleResource))
    }

    public init(_ titleKey: LocalizedStringKey, _ value: V) {
        self.value = value
        self.label = AnyView(Text(titleKey))
    }

    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, _ value: V) {
        self.value = value
        self.label = AnyView(Text(title))
    }

    public init<Label: View>(_ value: V, @ViewBuilder label: () -> Label) {
        self.value = value
        self.label = AnyView(label())
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
}

extension Optional: EncoreSliderTicks26::SliderTickContent where Wrapped: EncoreSliderTicks26::SliderTickContent {
    public typealias Value = Wrapped.Value
    public typealias TicksCollection = [EncoreSliderTicks26::SliderTick<Wrapped.Value>]
    public typealias Body = [EncoreSliderTicks26::SliderTick<Wrapped.Value>]

    public var body: [EncoreSliderTicks26::SliderTick<Wrapped.Value>] {
        map { Array($0.body) } ?? []
    }
}

extension _ConditionalContent: EncoreSliderTicks26::SliderTickContent
    where TrueContent: EncoreSliderTicks26::SliderTickContent,
          FalseContent: EncoreSliderTicks26::SliderTickContent,
          TrueContent.Value == FalseContent.Value {
    public typealias Value = TrueContent.Value
    public typealias Body = [EncoreSliderTicks26::SliderTick<TrueContent.Value>]

    public var body: [EncoreSliderTicks26::SliderTick<TrueContent.Value>] {
        for child in Mirror(reflecting: self).children {
            for branch in Mirror(reflecting: child.value).children {
                if let yes = branch.value as? TrueContent, branch.label == "trueContent" { return Array(yes.body) }
                if let no = branch.value as? FalseContent, branch.label == "falseContent" { return Array(no.body) }
            }
        }
        return []
    }
}

public struct TupleSliderTickContent<V: BinaryFloatingPoint, T>: EncoreSliderTicks26::SliderTickContent {
    public typealias Value = V
    public typealias TicksCollection = [EncoreSliderTicks26::SliderTick<V>]
    public typealias Body = [EncoreSliderTicks26::SliderTick<V>]

    public var value: T
    private let ticks: [EncoreSliderTicks26::SliderTick<V>]

    init(_ value: T, ticks: [EncoreSliderTicks26::SliderTick<V>]) {
        self.value = value
        self.ticks = ticks
    }

    public var body: [EncoreSliderTicks26::SliderTick<V>] { ticks }
}

public struct SliderTickContentForEach<Data: RandomAccessCollection, ID: Hashable, Content: EncoreSliderTicks26::SliderTickContent>: EncoreSliderTicks26::SliderTickContent {
    public typealias Value = Content.Value
    public typealias Body = [EncoreSliderTicks26::SliderTick<Content.Value>]

    private let ticks: [EncoreSliderTicks26::SliderTick<Content.Value>]

    public var body: [EncoreSliderTicks26::SliderTick<Content.Value>] { ticks }

    public init<V>(
        _ data: Range<Int>,
        @EncoreSliderTicks26::SliderTickBuilder<V> content: @escaping (Int) -> Content
    ) where Data == Range<Int>, Content.Value == V {
        self.ticks = data.flatMap { Array(content($0).body) }
    }

    public init<V: Identifiable>(
        _ data: Data,
        @EncoreSliderTicks26::SliderTickBuilder<V> content: @escaping (V) -> Content
    ) where Data.Element == V, ID == V.ID, Content.Value == V {
        self.ticks = data.flatMap { Array(content($0).body) }
    }

    public init<V>(
        _ data: Data,
        id: KeyPath<V, ID>,
        @EncoreSliderTicks26::SliderTickBuilder<V> content: @escaping (V) -> Content
    ) where Data.Element == V, Content.Value == V {
        self.ticks = data.flatMap { Array(content($0).body) }
    }
}

// Mirror SwiftUI's frozen _ConditionalContent.Storage layout without requiring View conformances.
@frozen private enum EncoreConditionalTickStorage<TrueContent, FalseContent> {
    case trueContent(TrueContent)
    case falseContent(FalseContent)
}

private func makeConditionalTick<TrueContent, FalseContent>(
    _ storage: EncoreConditionalTickStorage<TrueContent, FalseContent>
) -> _ConditionalContent<TrueContent, FalseContent> {
    precondition(
        MemoryLayout<EncoreConditionalTickStorage<TrueContent, FalseContent>>.size
            == MemoryLayout<_ConditionalContent<TrueContent, FalseContent>>.size
    )
    let raw = UnsafeMutableRawPointer.allocate(
        byteCount: max(1, MemoryLayout<EncoreConditionalTickStorage<TrueContent, FalseContent>>.size),
        alignment: MemoryLayout<EncoreConditionalTickStorage<TrueContent, FalseContent>>.alignment
    )
    defer { raw.deallocate() }
    raw.initializeMemory(as: EncoreConditionalTickStorage<TrueContent, FalseContent>.self, repeating: storage, count: 1)
    return raw.assumingMemoryBound(to: _ConditionalContent<TrueContent, FalseContent>.self).move()
}

@resultBuilder
public struct SliderTickBuilder<V: BinaryFloatingPoint> {
    public static func buildExpression<C: EncoreSliderTicks26::SliderTickContent>(
        _ content: C
    ) -> some EncoreSliderTicks26::SliderTickContent<V> where C.Value == V {
        content
    }

    public static func buildIf<C: EncoreSliderTicks26::SliderTickContent>(
        _ content: C
    ) -> some EncoreSliderTicks26::SliderTickContent<V> where C.Value == V {
        content
    }

    public static func buildEither<TrueContent: EncoreSliderTicks26::SliderTickContent, FalseContent: EncoreSliderTicks26::SliderTickContent>(
        first component: TrueContent
    ) -> _ConditionalContent<TrueContent, FalseContent> where TrueContent.Value == V, TrueContent.Body == FalseContent.Body {
        makeConditionalTick(.trueContent(component))
    }

    public static func buildEither<TrueContent: EncoreSliderTicks26::SliderTickContent, FalseContent: EncoreSliderTicks26::SliderTickContent>(
        second component: FalseContent
    ) -> _ConditionalContent<TrueContent, FalseContent> where TrueContent.Value == V, TrueContent.Body == FalseContent.Body {
        makeConditionalTick(.falseContent(component))
    }

    public static func buildBlock() -> some EncoreSliderTicks26::SliderTickContent<V> {
        EncoreSliderTicks26::TupleSliderTickContent<V, ()>((), ticks: [])
    }

    public static func buildBlock<C0: EncoreSliderTicks26::SliderTickContent>(
        _ c0: C0
    ) -> some EncoreSliderTicks26::SliderTickContent<V> where C0.Value == V {
        c0
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1
    ) -> some EncoreSliderTicks26::SliderTickContent<V> where C0.Value == V, C1.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1)>(
            (c0, c1),
            ticks: Array(c0.body) + Array(c1.body)
        )
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent,
        C2: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1, _ c2: C2
    ) -> some EncoreSliderTicks26::SliderTickContent<V> where C0.Value == V, C1.Value == V, C2.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1, C2)>(
            (c0, c1, c2),
            ticks: Array(c0.body) + Array(c1.body) + Array(c2.body)
        )
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent,
        C2: EncoreSliderTicks26::SliderTickContent,
        C3: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3
    ) -> some EncoreSliderTicks26::SliderTickContent<V>
        where C0.Value == V, C1.Value == V, C2.Value == V, C3.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1, C2, C3)>(
            (c0, c1, c2, c3),
            ticks: Array(c0.body) + Array(c1.body) + Array(c2.body) + Array(c3.body)
        )
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent,
        C2: EncoreSliderTicks26::SliderTickContent,
        C3: EncoreSliderTicks26::SliderTickContent,
        C4: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4
    ) -> some EncoreSliderTicks26::SliderTickContent<V>
        where C0.Value == V, C1.Value == V, C2.Value == V, C3.Value == V, C4.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1, C2, C3, C4)>(
            (c0, c1, c2, c3, c4),
            ticks: Array(c0.body) + Array(c1.body) + Array(c2.body) + Array(c3.body) + Array(c4.body)
        )
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent,
        C2: EncoreSliderTicks26::SliderTickContent,
        C3: EncoreSliderTicks26::SliderTickContent,
        C4: EncoreSliderTicks26::SliderTickContent,
        C5: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5
    ) -> some EncoreSliderTicks26::SliderTickContent<V>
        where C0.Value == V, C1.Value == V, C2.Value == V, C3.Value == V, C4.Value == V, C5.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1, C2, C3, C4, C5)>(
            (c0, c1, c2, c3, c4, c5),
            ticks: Array(c0.body) + Array(c1.body) + Array(c2.body) + Array(c3.body) + Array(c4.body) + Array(c5.body)
        )
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent,
        C2: EncoreSliderTicks26::SliderTickContent,
        C3: EncoreSliderTicks26::SliderTickContent,
        C4: EncoreSliderTicks26::SliderTickContent,
        C5: EncoreSliderTicks26::SliderTickContent,
        C6: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6
    ) -> some EncoreSliderTicks26::SliderTickContent<V>
        where C0.Value == V, C1.Value == V, C2.Value == V, C3.Value == V, C4.Value == V, C5.Value == V, C6.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1, C2, C3, C4, C5, C6)>(
            (c0, c1, c2, c3, c4, c5, c6),
            ticks: Array(c0.body) + Array(c1.body) + Array(c2.body) + Array(c3.body) + Array(c4.body) + Array(c5.body)
                + Array(c6.body)
        )
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent,
        C2: EncoreSliderTicks26::SliderTickContent,
        C3: EncoreSliderTicks26::SliderTickContent,
        C4: EncoreSliderTicks26::SliderTickContent,
        C5: EncoreSliderTicks26::SliderTickContent,
        C6: EncoreSliderTicks26::SliderTickContent,
        C7: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7
    ) -> some EncoreSliderTicks26::SliderTickContent<V>
        where C0.Value == V, C1.Value == V, C2.Value == V, C3.Value == V, C4.Value == V, C5.Value == V, C6.Value == V,
              C7.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1, C2, C3, C4, C5, C6, C7)>(
            (c0, c1, c2, c3, c4, c5, c6, c7),
            ticks: Array(c0.body) + Array(c1.body) + Array(c2.body) + Array(c3.body) + Array(c4.body) + Array(c5.body)
                + Array(c6.body) + Array(c7.body)
        )
    }

    public static func buildBlock<
        C0: EncoreSliderTicks26::SliderTickContent,
        C1: EncoreSliderTicks26::SliderTickContent,
        C2: EncoreSliderTicks26::SliderTickContent,
        C3: EncoreSliderTicks26::SliderTickContent,
        C4: EncoreSliderTicks26::SliderTickContent,
        C5: EncoreSliderTicks26::SliderTickContent,
        C6: EncoreSliderTicks26::SliderTickContent,
        C7: EncoreSliderTicks26::SliderTickContent,
        C8: EncoreSliderTicks26::SliderTickContent
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8
    ) -> some EncoreSliderTicks26::SliderTickContent<V>
        where C0.Value == V, C1.Value == V, C2.Value == V, C3.Value == V, C4.Value == V, C5.Value == V, C6.Value == V,
              C7.Value == V, C8.Value == V {
        EncoreSliderTicks26::TupleSliderTickContent<V, (C0, C1, C2, C3, C4, C5, C6, C7, C8)>(
            (c0, c1, c2, c3, c4, c5, c6, c7, c8),
            ticks: Array(c0.body) + Array(c1.body) + Array(c2.body) + Array(c3.body) + Array(c4.body) + Array(c5.body)
                + Array(c6.body) + Array(c7.body) + Array(c8.body)
        )
    }
}

private func clampedSliderBinding<V: BinaryFloatingPoint>(
    _ value: Binding<V>,
    enabledBounds: ClosedRange<V>?
) -> Binding<V> {
    guard let enabledBounds else { return value }
    return Binding(
        get: { value.wrappedValue },
        set: { newValue, transaction in
            let clamped = min(max(newValue, enabledBounds.lowerBound), enabledBounds.upperBound)
            value.transaction(transaction).wrappedValue = clamped
        }
    )
}

extension Slider {
    nonisolated public init<V, CurrentValueLabel>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V: BinaryFloatingPoint, V.Stride: BinaryFloatingPoint, CurrentValueLabel: View {
        self.init(
            value: clampedSliderBinding(value, enabledBounds: enabledBounds),
            in: bounds,
            label: label,
            minimumValueLabel: minimumValueLabel,
            maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged
        )
    }

    nonisolated public init<V, CurrentValueLabel, Ticks>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        @EncoreSliderTicks26::SliderTickBuilder<V> ticks: () -> Ticks,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V: BinaryFloatingPoint, V.Stride: BinaryFloatingPoint, CurrentValueLabel: View,
            Ticks: EncoreSliderTicks26::SliderTickContent, Ticks.Value == V {
        _ = ticks()
        self.init(
            value: clampedSliderBinding(value, enabledBounds: enabledBounds),
            in: bounds,
            label: label,
            minimumValueLabel: minimumValueLabel,
            maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged
        )
    }

    nonisolated public init<V, CurrentValueLabel>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        step: V.Stride,
        neutralValue: V? = nil,
        enabledBounds: ClosedRange<V>? = nil,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        tick: (V) -> EncoreSliderTicks26::SliderTick<V>? = { EncoreSliderTicks26::SliderTick($0) },
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V: BinaryFloatingPoint, V.Stride: BinaryFloatingPoint, CurrentValueLabel: View {
        self.init(
            value: clampedSliderBinding(value, enabledBounds: enabledBounds),
            in: bounds,
            step: step,
            label: label,
            minimumValueLabel: minimumValueLabel,
            maximumValueLabel: maximumValueLabel,
            onEditingChanged: onEditingChanged
        )
    }
}
