#include "rewrite.h"
#include <fstream>
#include <cassert>
#include <iostream>
#include <iterator>

struct Platform17 : ExportSource {
    std::vector<std::string> swift{"/usr/lib/swift/libswiftObservation.dylib"};
    const std::string symbols = "/System/Library/Frameworks/Symbols.framework/Symbols";
    const std::string mapkit = "/System/Library/Frameworks/MapKit.framework/MapKit";
    const std::string coreloc = "/System/Library/Frameworks/CoreLocation.framework/CoreLocation";
    bool listed(const std::string &path) override { return path == swift.front() || path == symbols || path == mapkit || path == coreloc; }
    bool ships(const std::string &path) override { return listed(path); }
    bool has(const std::string &path, const std::string &name) override {
        if (path == swift.front()) return name == "_registrar" || name == "_weakNative";
        if (path == symbols) return name == "_nativeSymbol";
        if (path == mapkit) return name == "_nativeMapSymbol";
        if (path == coreloc) return name == "_OBJC_CLASS_$_CLLocation";
        return false;
    }
    const std::vector<std::string> &overlays() override { return swift; }
};

int main(int argc, char **argv) {
    assert(argc == 2);
    std::ifstream in(argv[1], std::ios::binary);
    assert(in);
    Bytes data(std::istreambuf_iterator<char>{in}, std::istreambuf_iterator<char>{});
    Platform17 platform;
    RewriteSettings config;
    config.compatPath = "/usr/lib/EncoreTest.dylib";
    config.compatExports = {"_registrar", "_weakNative", "_nativeSymbol", "_laterObservation", "_newSymbol", "_weakLater"};
    RewriteReport report;
    auto out = encore_rewrite_macho(std::move(data), config, {}, platform, false, report);
    auto entries = encore_parse_imports(out).entries;
    assert(entries.size() == 8);
    for (auto &item : entries) {
        if (item.name == "_OBJC_CLASS_$_CLLocation") {
            assert(!item.weak && item.library == platform.coreloc);
            continue;
        }
        const bool native = item.name == "_registrar" || item.name == "_nativeSymbol" || item.name == "_weakNative" || item.name == "_nativeMapSymbol";
        assert(item.weak == (item.name == "_weakNative" || item.name == "_weakLater"));
        if (native) assert(platform.has(item.library, item.name));
        else assert(item.library == config.compatPath);
    }
    assert(!report.weakened && report.redirected == 4 && !report.standIns);
    std::cout << "Native references preserved, moved CoreLocation symbol resolved, and later symbols redirected\n";
}
