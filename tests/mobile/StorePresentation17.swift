@main struct CheckStorePresentation17 {
    struct Plan {
        var id: String
        var caption: String
    }
    static func main() {
        let records = [Plan(id: "y", caption: "Annual"), Plan(id: "m", caption: "Monthly"),
                       Plan(id: "m", caption: "Duplicate"), Plan(id: "extra", caption: "Unrequested")]
        let rows = StoreCatalog17.ordered(records, ids: ["m", "not-returned", "y", "m"], by: \.id)
        precondition(rows.map(\.caption) == ["Monthly", "Annual"])
        precondition(StoreCatalog17.ordered(records, ids: [], by: \.id).isEmpty)

        var grouped = 0
        let groups = StoreCatalog17.partition(records, by: \.id) { record -> String? in
            grouped += 1
            return record.id == "y" ? "year" : nil
        }
        precondition(grouped == records.count && groups.count == 2)
        precondition(groups[0].0 == "year" && groups[0].1 == ["y"])
        precondition(groups[1].0 == nil && groups[1].1 == ["m", "extra"])

        let original = StoreCatalog17.keys(["annual", "monthly", "monthly"])
        let refreshed = StoreCatalog17.keys(["monthly", "weekly", "monthly", "annual"])
        precondition(Set(original).count == 3)
        precondition(refreshed.firstIndex(of: original[0]) == 3)
        precondition(refreshed.firstIndex(of: original[1]) == 0)
        precondition(refreshed.firstIndex(of: original[2]) == 2)
        precondition(!StoreCatalog17.keys(["weekly"]).contains(original[0]))
        print("Verified plan filtering, ordering, duplicates and group selection identity")
    }
}
