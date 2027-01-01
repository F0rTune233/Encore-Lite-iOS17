// NWPath.linkQuality (iOS 26, e.g. CLEAR's widget). Module Network (module-abi-name).
import Network

extension NWPath {
    public enum LinkQuality: Hashable, Sendable {
        case unknown, minimal, moderate, good
    }
    public var linkQuality: EncoreNetwork26::NWPath.LinkQuality { .unknown }
}
