// Replacing one symbol by another as iOS 18 does. iOS 17 has the plain replacement only. Module Symbols (module-abi-name).
import Symbols

private let plain: ReplaceSymbolEffect = .replace

// The same as properties of a value, which iOS 17 has; the compiler takes them for the static ones.
extension ReplaceSymbolEffect {
    @_silgen_name("$s7Symbols19ReplaceSymbolEffectV4upUpACvg") fileprivate func upUpOfIOS17() -> ReplaceSymbolEffect
    @_silgen_name("$s7Symbols19ReplaceSymbolEffectV6downUpACvg") fileprivate func downUpOfIOS17() -> ReplaceSymbolEffect
    @_silgen_name("$s7Symbols19ReplaceSymbolEffectV5offUpACvg") fileprivate func offUpOfIOS17() -> ReplaceSymbolEffect
}

extension ReplaceSymbolEffect {
    public static var upUp: ReplaceSymbolEffect { plain.upUpOfIOS17() }
    public static var downUp: ReplaceSymbolEffect { plain.downUpOfIOS17() }
    public static var offUp: ReplaceSymbolEffect { plain.offUpOfIOS17() }
    public struct MagicReplace: SymbolEffect, ContentTransitionSymbolEffect, Hashable, Sendable {
        let fallback: ReplaceSymbolEffect
        public var configuration: SymbolEffectConfiguration { fallback.configuration }
    }
    public func magic(fallback: ReplaceSymbolEffect) -> ReplaceSymbolEffect.EncoreSymbols17::MagicReplace { .init(fallback: fallback) }
}

// The effects iOS 18 and 26 added move like the nearest one iOS 17 has, forwarding
// layer/whole/direction choices that iOS 17's BounceSymbolEffect and PulseSymbolEffect support.
public struct WiggleSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect {
    private var base: BounceSymbolEffect = .bounce
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var clockwise: Self { self }
    public var counterClockwise: Self { self }
    public var left: Self { self }
    public var right: Self { self }
    public var up: Self { var c = self; c.base = base.up; return c }
    public var down: Self { var c = self; c.base = base.down; return c }
    public var forward: Self { self }
    public var backward: Self { self }
    public func custom(angle: Double) -> Self { self }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
}
public struct RotateSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect {
    private var base: PulseSymbolEffect = .pulse
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var clockwise: Self { self }
    public var counterClockwise: Self { self }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
}
public struct BreatheSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect {
    private var base: PulseSymbolEffect = .pulse
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var plain: Self { var c = self; c.base = base.wholeSymbol; return c }
    public var pulse: Self { var c = self; c.base = base.byLayer; return c }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
}
public struct DrawOnSymbolEffect: SymbolEffect, TransitionSymbolEffect {
    private var base: AppearSymbolEffect = .appear
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
    public var individually: Self { var c = self; c.base = base.byLayer; return c }
}
public struct DrawOffSymbolEffect: SymbolEffect, TransitionSymbolEffect {
    private var base: DisappearSymbolEffect = .disappear
    public init() {}
    public var configuration: SymbolEffectConfiguration { base.configuration }
    public var byLayer: Self { var c = self; c.base = base.byLayer; return c }
    public var wholeSymbol: Self { var c = self; c.base = base.wholeSymbol; return c }
    public var individually: Self { var c = self; c.base = base.byLayer; return c }
    public var nonReversed: Self { self }
    public var reversed: Self { var c = self; c.base = base.down; return c }
}
extension SymbolEffect where Self == DrawOnSymbolEffect {
    public static var drawOn: Self { Self() }
}
extension SymbolEffect where Self == DrawOffSymbolEffect {
    public static var drawOff: Self { Self() }
}
extension SymbolEffectOptions {
    public struct RepeatBehavior: Sendable {
        let count: Int?
        public static var continuous: Self { Self(count: nil) }
        public static func periodic(_ count: Int? = nil, delay: Double? = nil) -> Self { Self(count: count) }
    }
    public static func `repeat`(_ behavior: SymbolEffectOptions.EncoreSymbols17::RepeatBehavior) -> SymbolEffectOptions {
        behavior.count.map { SymbolEffectOptions.default.repeat($0) } ?? SymbolEffectOptions.default.repeating
    }
    public func `repeat`(_ behavior: SymbolEffectOptions.EncoreSymbols17::RepeatBehavior) -> SymbolEffectOptions { behavior.count.map { self.repeat($0) } ?? self.repeating }
}
