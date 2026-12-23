import SwiftUI

/// One section of the details column: name at the left, its state at the right, its content below, a line under it.
struct InspectorSection<Content: View>: View {
    let title: String
    var state = ""
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).factoryLabel(tracking: 3)
                Spacer(minLength: 0)
                Text(state).font(.harness(size: 11)).tracking(0.6).monospacedDigit().foregroundStyle(FactoryDesign.caption)
            }
            content
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryLine(.bottom)
    }
}

/// Work that stopped half way, with the way back into it.
struct InspectorNotice<Links: View>: View {
    let title: String
    var state = ""
    let lines: [String]
    @ViewBuilder let links: Links

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FactoryAttention(title: state.isEmpty ? title : "\(title)　\(state)", lines: lines)
            FactoryLinks { links }
        }
        .padding(.vertical, 4)
    }
}

extension InspectorNotice where Links == EmptyView {
    init(title: String, state: String = "", lines: [String]) {
        self.init(title: title, state: state, lines: lines) { EmptyView() }
    }
}

extension Date {
    /// 「3 時間前」 in the notices of the details column.
    var factoryAgo: String { formatted(.relative(presentation: .named)) }
}
