import Foundation
import HarnessCore

/// A run that carries its own few lines (VagueRequest): nobody asked for more, so no model changes anything in it.
extension FileChangeAutopilot {
    /// At its own work; the project as it was before is repaired like before any request.
    var makesSmallRewrites: Bool { (afterPassing == nil || checksWritten) && carriesSmallRewrites }
    var carriesSmallRewrites: Bool { !VagueRequest.rewrites(in: Self.currentRequest(root: rootPath)).isEmpty }

    static let othersAreAsked = "\nほかは、上の「決めてほしいこと」に答えてもらってから直します。"

    /// The build or the tests no longer pass with them: they are taken out again instead of repaired, and the run ends.
    func takeSmallRewritesBack() {
        let request = Self.currentRequest(root: rootPath)
        var back: [String] = [], left: [String] = []
        for path in Set(VagueRequest.rewrites(in: request).map(\.path)).sorted() {
            let file = URL(fileURLWithPath: rootPath).appendingPathComponent(path), name = file.lastPathComponent
            let now = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            if let old = VagueRequest.undone(now, path: path, by: request) {
                if (try? old.write(to: file, atomically: true, encoding: .utf8)) != nil { back.append(name) } else { left.append(name) }
            } else if VagueRequest.rewritten(now, path: path, by: request) == nil {   // else not written yet
                left.append(name)
            }
        }
        finish("小さな直しを入れてみましたが、ビルドかテストに通らなくなったので"
            + (left.isEmpty ? "、元に戻しました(\(back.joined(separator: "、")))。アプリは直す前のままです。"
               : "元に戻そうとしましたが、\(left.joined(separator: "、")) は中が変わっていて戻せませんでした。")
            + Self.othersAreAsked, good: false)
    }
}
