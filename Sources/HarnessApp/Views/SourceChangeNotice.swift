import HarnessCore
import SwiftUI

struct SourceChangeNotice: View {
    let summary: SourceChangeSummary

    var body: some View {
        InspectorNotice(title: "ソースに変更があります", lines: [summary.summaryText] + summary.samplePaths.prefix(3)
            + (summary.samplePaths.count > 3 ? ["ほか \(summary.samplePaths.count - 3) 件"] : []))
    }
}
