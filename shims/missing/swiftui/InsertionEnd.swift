// Use extended grapheme clusters. An index saved before a programmatic
// replacement may no longer be a character boundary in the current text.
func encoreInsertionEnd17(_ old: String, _ new: String, _ selection: Range<String.Index>?) -> String.Index {
    if let range = selection,
       range.lowerBound >= old.startIndex, range.upperBound <= old.endIndex,
       let start = range.lowerBound.samePosition(in: old),
       let end = range.upperBound.samePosition(in: old) {
        let head = old[..<start], tail = old[end...]
        if new.hasPrefix(String(head)), new.hasSuffix(String(tail)),
           let point = new.index(new.endIndex, offsetBy: -tail.count, limitedBy: new.startIndex),
           new.distance(from: new.startIndex, to: point) >= head.count {
            return point
        }
    }
    var first = old.startIndex, next = new.startIndex
    while first < old.endIndex && next < new.endIndex && old[first] == new[next] {
        old.formIndex(after: &first)
        new.formIndex(after: &next)
    }
    var last = old.endIndex, point = new.endIndex
    while last > first && point > next {
        let left = old.index(before: last), right = new.index(before: point)
        guard old[left] == new[right] else { break }
        last = left
        point = right
    }
    return point
}
