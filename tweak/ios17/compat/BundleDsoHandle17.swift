// iOS 26's Foundation has an internal Bundle initializer for #dsohandle. The public
// Bundle(_dsoHandle:) is @_alwaysEmitIntoClient and, when an app is built with iOS 26 as its
// minimum, its availability check is constant true and it calls this internal symbol:
//   _$sSo8NSBundleC10FoundationE11__dsoHandleABSgSV_tcfC
// Antigravity imports that symbol. On iOS 17 it would be a zero-returning stand-in, so a resource
// lookup would receive nil. This is swift-foundation's own back-deployment body for older systems
// (Bundle.swift, init?(_dsoHandle:)), which uses only iOS 17 APIs. It is compiled with
// -module-abi-name Foundation so it has the same ABI name as the system's initializer.
import Foundation
import Darwin

extension Bundle {
    // @nonobjc: no ObjC selector is needed, and it avoids colliding with the selector of the
    // SDK's public init?(_dsoHandle:). The Swift ABI name is unaffected.
    @nonobjc
    public
    convenience init?(__dsoHandle handle: UnsafeRawPointer) {
        var info = Dl_info()
        guard dladdr(handle, &info) != 0, let name = info.dli_fname else { return nil }

        var binaryURL = URL(fileURLWithPath: String(cString: name))
        binaryURL.resolveSymlinksInPath()
        let folderURL = binaryURL.deletingLastPathComponent()

        let couldBeBundle: (URL) -> Bool = { url in
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey]) else { return false }
            return values.isDirectory == true && values.isReadable == true
        }

        // MyFramework.framework/MyFramework or MyFramework.framework/Versions/A/MyFramework
        let frameworkPathFromLibraryPath: (URL) -> URL? = { folder in
            if folder.pathExtension == "framework" {
                if couldBeBundle(folder) { return folder }
            } else {
                let versionPath = folder.deletingLastPathComponent()
                if versionPath.lastPathComponent == "Versions" {
                    let upper = versionPath.deletingLastPathComponent()
                    if (upper.pathExtension == "framework" || upper.pathExtension == "axbundle") && couldBeBundle(upper) { return upper }
                }
            }
            return nil
        }

        // MyApp.app/MyApp (or Contents/MacOS/MyApp and Support Files/Executables/MyApp on macOS).
        let bundlePathFromExecutablePath: (URL) -> URL = { folder in
            let executablesPath = folder.deletingLastPathComponent()
            let last = executablesPath.lastPathComponent
            if last == "Contents" {
                let wrapper = executablesPath.deletingLastPathComponent()
                if couldBeBundle(wrapper) { return wrapper }
            } else if last == "Executables" {
                let support = executablesPath.deletingLastPathComponent()
                if support.lastPathComponent == "Support Files" {
                    let wrapper = support.deletingLastPathComponent()
                    if couldBeBundle(wrapper) { return wrapper }
                }
            }
            return folder
        }

        let bundleURL = frameworkPathFromLibraryPath(folderURL) ?? bundlePathFromExecutablePath(folderURL)
        self.init(url: bundleURL)
    }
}
