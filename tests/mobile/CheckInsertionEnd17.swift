@main struct CheckInsertionEnd17 {
    static func main() {
        func check(_ old: String, _ new: String, _ expected: String, _ selection: Range<Int>? = nil) {
            let range = selection.map { old.index(old.startIndex, offsetBy: $0.lowerBound)..<old.index(old.startIndex, offsetBy: $0.upperBound) }
            let point = encoreInsertionEnd17(old, new, range)
            precondition(String(new[..<point]) == expected)
        }
        check("", "文", "文")
        check("abc", "ac", "a")
        check("abc", "", "")
        check("ab", "a👩🏽‍💻b", "a👩🏽‍💻")
        check("aa", "aaa", "a", 0..<0)
        check("aabb", "a瓜b", "a瓜", 1..<3)
        check("abcdef", "abcde!", "abcde!", 0..<1)
        print("Verified edit positions for replacements, repeated characters and emoji")
    }
}
