import Foundation
@main struct CheckAlbums17 {
    static func main() {
        precondition(AlbumSelection17.identifiers([]) == nil)
        precondition(AlbumSelection17.identifiers(["a", nil]) == nil)
        precondition(AlbumSelection17.identifiers(["a", ""]) == nil)
        precondition(AlbumSelection17.identifiers(["b", "a", "b"]) == ["b", "a"])
        precondition(!AlbumSelection17.matches([], fetched: []))
        precondition(!AlbumSelection17.matches(["a", "b"], fetched: ["a"]))
        precondition(!AlbumSelection17.matches(["a", "b"], fetched: ["a", "c"]))
        precondition(AlbumSelection17.matches(["a", "b"], fetched: ["b", "a"]))
    }
}
