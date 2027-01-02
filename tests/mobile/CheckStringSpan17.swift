import Foundation

@main struct TestStringSpan {
    static func main() {
        for value in ["", "a", "你好", "🙂ab🧑🏾", "123456789012345", "abcdefghijklmnop",
                      String(repeating: "👨‍👩‍👦ب中e\u{301}", count: 2), "a\0b"] {
            let foreign = NSString(string: value) as String
            for text in [value, foreign] {
                let bytes = Array(text.utf8)
                withUnsafePointer(to: text.utf8) { view in
                    let (ptr, n) = encoreStringBytes(view)
                    precondition(Array(UnsafeRawBufferPointer(start: ptr, count: n)) == bytes)
                }
                for start in 0...bytes.count {
                    for end in start...bytes.count {
                        let slice = text.utf8.dropFirst(start).prefix(end - start)
                        withUnsafePointer(to: slice) { view in
                            let (ptr, n) = encoreSubstringBytes(view)
                            precondition(n == end - start)
                            precondition(UnsafeRawBufferPointer(start: ptr, count: n).elementsEqual(bytes[start..<end]))
                        }
                    }
                }
            }
        }
    }
}
