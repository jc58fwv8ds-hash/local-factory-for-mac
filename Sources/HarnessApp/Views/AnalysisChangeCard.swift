import SwiftUI

/// The entry under an analysis request: the result table computed by DuckDB, and the SQL that produced it.
struct AnalysisChangeCard: View {
    let change: AnalysisChange
    @State private var isShowingQuery = false

    var body: some View {
        FactoryEntry(label: "Factory — 集計") {
            VStack(alignment: .leading, spacing: 10) {
                switch change.status {
                case .running:
                    FactoryProgress(text: "集計の方法を考えています")
                case .failed(let message):
                    FactoryAttention(title: "集計できませんでした", lines: [message], isFailure: true)
                case .ready:
                    if let result = change.result {
                        ScrollView(.horizontal) {
                            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 7) {
                                GridRow { ForEach(result.columns, id: \.self) { Text($0).foregroundStyle(FactoryDesign.muted) } }
                                ForEach(Array(result.rows.prefix(50).enumerated()), id: \.offset) { _, row in
                                    Rectangle().fill(FactoryDesign.glassLine).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                                    GridRow { ForEach(Array(row.enumerated()), id: \.offset) { Text($0.element).monospacedDigit() } }
                                }
                            }
                            .font(.harness(size: 12.5)).foregroundStyle(FactoryDesign.rowText)
                        }
                        if result.rows.count > 50 { Text("ほか \(result.rows.count - 50) 行").factoryCaption() }
                        Text("数値は表のデータから DuckDB が計算したものです。").factoryCaption()
                    }
                    if isShowingQuery {
                        Text(change.query).font(.system(size: 11.5, design: .monospaced)).lineSpacing(4)
                            .foregroundStyle(FactoryDesign.caption).textSelection(.enabled)
                    }
                    FactoryLinks {
                        Button(isShowingQuery ? "集計に使った SQL を閉じる" : "集計に使った SQL") { isShowingQuery.toggle() }
                    }
                }
            }
        }
    }
}
