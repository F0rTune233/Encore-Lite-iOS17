// MapKit 18.0 & 26.0 Swift overlay additions on iOS 17.0.
// Built with -module-name EncoreMapKit26 -module-abi-name MapKit
// and -enable-experimental-feature ModuleSelector.
import Foundation
import MapKit

extension MKAddressRepresentations {
    public var region: Locale.Region? {
        if responds(to: Selector(("_encoreRegionCode"))),
           let code = value(forKey: "_encoreRegionCode") as? String,
           !code.isEmpty {
            return Locale.Region(code)
        }
        guard let name = regionName, !name.isEmpty else { return nil }
        let locale = Locale.current
        for candidate in Locale.Region.isoRegions {
            if locale.localizedString(forRegionCode: candidate.identifier)?
                .caseInsensitiveCompare(name) == .orderedSame {
                return candidate
            }
        }
        return nil
    }
}
