import Foundation

/// A folder's name nearly right (2026-12-24: a plan wrote every path under 「ShokubutsuMizuyariKanriSuri4」 instead of
/// 「…Suru4」; a new folder is allowed, so the changed file was saved beside the project instead of in it, and nothing said so).
extension ArtifactPlanDirectoryPolicy {
    /// The path with each folder that is not there, but is one or two letters off a single one that is, spelt as that one.
    /// Digits and capitals must be the same (「FeatureA」 and 「FeatureB」, 「App2」 and 「App3」 are different on purpose).
    /// The file's own name is left as it is.
    public static func correctedSpelling(of path: String, directories: [String]) -> String {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 1 else { return path }
        for index in 0..<(parts.count - 1) {
            let above = parts.prefix(index).joined(separator: "/")
            let beside = directories.filter { $0 != "." && parent($0) == above }.map { ($0 as NSString).lastPathComponent }
            if beside.contains(where: { $0.lowercased() == parts[index].lowercased() }) { continue }
            guard let name = nearest(to: parts[index], in: beside) else { return parts.joined(separator: "/") }
            parts[index] = name
        }
        return parts.joined(separator: "/")
    }

    private static func parent(_ directory: String) -> String {
        directory.split(separator: "/").dropLast().joined(separator: "/")
    }

    private static func nearest(to name: String, in names: [String]) -> String? {
        let limit = name.count / 8
        guard limit > 0 else { return nil }
        let marks = { (text: String) in text.filter { $0.isNumber || $0.isUppercase } }
        let near = names.filter { marks($0) == marks(name) && distance($0, name) <= limit }
        return near.count == 1 ? near[0] : nil
    }

    /// How many letters must be put in, taken out or changed to make one word the other.
    static func distance(_ left: String, _ right: String) -> Int {
        let right = Array(right)
        var row = Array(0...right.count)
        for (index, letter) in left.enumerated() {
            var above = row[0]
            row[0] = index + 1
            for column in right.indices {
                let changed = above + (right[column] == letter ? 0 : 1)
                above = row[column + 1]
                row[column + 1] = min(changed, above + 1, row[column] + 1)
            }
        }
        return row[right.count]
    }
}
