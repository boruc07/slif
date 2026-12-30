/// Number of separate edits between two texts, for the "10 fixes" label.
public func countEdits(_ old: String, _ new: String) -> Int {
    let a = old.split(whereSeparator: \.isWhitespace), b = new.split(whereSeparator: \.isWhitespace)
    guard a.count < 2000, b.count < 2000 else { return 0 }
    var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in stride(from: a.count - 1, through: 0, by: -1) {
        for j in stride(from: b.count - 1, through: 0, by: -1) {
            table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
        }
    }
    var i = 0, j = 0, edits = 0, inEdit = false
    while i < a.count || j < b.count {
        if i < a.count, j < b.count, a[i] == b[j] { i += 1; j += 1; inEdit = false; continue }
        if !inEdit { edits += 1; inEdit = true }
        if j >= b.count || (i < a.count && table[i + 1][j] >= table[i][j + 1]) { i += 1 } else { j += 1 }
    }
    return edits
}
