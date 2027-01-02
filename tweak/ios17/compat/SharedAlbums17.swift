import Foundation

enum AlbumSelection17 {
    // Respect limited access. Never replace a partially readable selection
    // with a smaller set or silently switch the destination to a local album.
    static func identifiers(_ items: [String?]) -> [String]? {
        guard !items.isEmpty else { return nil }
        var seen = Set<String>()
        var result = [String]()
        for item in items {
            guard let id = item, !id.isEmpty else { return nil }
            if seen.insert(id).inserted { result.append(id) }
        }
        return result
    }

    static func matches(_ ids: [String], fetched: [String]) -> Bool {
        !ids.isEmpty && ids.count == fetched.count && Set(ids) == Set(fetched)
    }
}

#if !ENCORE_ALBUM_TEST
import SwiftUI
import Photos
import PhotosUI
import _PhotosUI_SwiftUI

private typealias Outcome17 = Result<Void, any Error>
private final class AlbumRequest17: @unchecked Sendable {
    // The Photos change block runs before its completion handler.
    var submitted = false
}

@MainActor private struct AlbumSheet17: View {
    @Binding var presented: Bool
    let items: [String?]
    let library: PHPhotoLibrary
    let preferred: String?
    let completion: ((Outcome17) -> Void)?
    @State private var loadedItems: [String?]?
    @State private var albums: [PHAssetCollection] = []
    @State private var selection: String?
    @State private var posting = false
    @State private var completed = false
    @State private var unavailable = false
    private var chinese: Bool { Locale.preferredLanguages.first?.hasPrefix("zh") == true }

    private var authorized: Bool {
        guard library === PHPhotoLibrary.shared(),
              Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") as? String != nil else { return false }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    private func load() {
        guard authorized, AlbumSelection17.identifiers(items) != nil else { unavailable = true; return }
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil)
        var choices: [PHAssetCollection] = []
        for i in 0..<collections.count {
            let album = collections.object(at: i)
            if album.canPerform(.addContent), let title = album.localizedTitle, !title.isEmpty { choices.append(album) }
        }
        loadedItems = items
        albums = choices
        selection = choices.first(where: { $0.localIdentifier == preferred })?.localIdentifier
        unavailable = choices.isEmpty
    }

    private func finish(_ result: Outcome17) {
        guard !completed else { return }
        completed = true
        if presented { presented = false }
        completion?(result)
    }

    private func post() {
        guard !posting, !completed, presented else { return }
        guard loadedItems == items, authorized, let ids = AlbumSelection17.identifiers(items),
              let album = albums.first(where: { $0.localIdentifier == selection }),
              album.assetCollectionSubtype == .albumCloudShared, album.canPerform(.addContent) else {
            finish(.failure(CocoaError(.featureUnsupported))); return
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        let found = (0..<assets.count).map { assets.object(at: $0).localIdentifier }
        guard AlbumSelection17.matches(ids, fetched: found) else {
            finish(.failure(CocoaError(.fileReadNoPermission))); return
        }
        posting = true
        let request = AlbumRequest17()
        library.performChanges({
            guard album.canPerform(.addContent), let edit = PHAssetCollectionChangeRequest(for: album) else { return }
            edit.addAssets(assets)
            request.submitted = true
        }, completionHandler: { success, error in
            DispatchQueue.main.async {
                if let error { finish(.failure(error)) }
                else if success && request.submitted { finish(.success(())) }
                else { finish(.failure(CocoaError(.featureUnsupported))) }
            }
        })
    }

    var body: some View {
        NavigationStack {
            List {
                if unavailable {
                    Text(chinese ? "当前系统无法直接添加这些项目。请在“照片”中选择项目，再使用“添加到共享相簿”。" :
                         "These items cannot be added here. Select them in Photos and use Add to Shared Album.")
                } else {
                    Section {
                        ForEach(albums, id: \.localIdentifier) { album in
                            Button {
                                selection = album.localIdentifier
                            } label: {
                                HStack {
                                    Text(album.localizedTitle ?? "")
                                    Spacer()
                                    if selection == album.localIdentifier { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } footer: {
                        let count = AlbumSelection17.identifiers(items)?.count ?? 0
                        Text(chinese ? "所选的 \(count) 项将对相簿订阅者可见。" :
                             "The \(count) selected items will be visible to album subscribers.")
                    }
                }
            }
            .navigationTitle(chinese ? "添加到共享相簿" : "Add to Shared Album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(chinese ? "关闭" : "Close") {
                        finish(.failure(CocoaError(unavailable ? .featureUnsupported : .userCancelled)))
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if posting { ProgressView() }
                    else if !unavailable {
                        Button(chinese ? "发布" : "Post") { post() }.disabled(selection == nil)
                    }
                }
            }
            .disabled(posting)
        }
        .interactiveDismissDisabled(posting)
        .onAppear { load() }
        .onDisappear { if !posting { finish(.failure(CocoaError(.userCancelled))) } }
    }
}

extension View {
    @MainActor public func postToPhotosSharedAlbumSheet(isPresented: Binding<Bool>, items: [PhotosPickerItem],
            photoLibrary: PHPhotoLibrary, defaultAlbumIdentifier: String? = nil,
            completion: ((Result<Void, any Error>) -> Void)? = nil) -> some View {
        sheet(isPresented: isPresented) {
            AlbumSheet17(presented: isPresented, items: items.map(\.itemIdentifier), library: photoLibrary,
                         preferred: defaultAlbumIdentifier, completion: completion)
        }
    }
    @MainActor public func postToPhotosSharedAlbumSheet(isPresented: Binding<Bool>, items: [PHPickerResult],
            photoLibrary: PHPhotoLibrary, defaultAlbumIdentifier: String? = nil,
            completion: ((Result<Void, any Error>) -> Void)? = nil) -> some View {
        sheet(isPresented: isPresented) {
            AlbumSheet17(presented: isPresented, items: items.map(\.assetIdentifier), library: photoLibrary,
                         preferred: defaultAlbumIdentifier, completion: completion)
        }
    }
}
#endif
