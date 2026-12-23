import HarnessCore
import SwiftUI

struct RecentProjectActivitySection: View {
    let events: [ActivityEvent]
    @Binding var showsDetails: Bool

    var body: some View {
        InspectorSection(title: "Activity") {
            ForEach(events.prefix(showsDetails ? 8 : 3)) { event in
                VStack(alignment: .leading, spacing: 3) {
                    Text(event.title).font(.harness(size: 12.5))
                        .foregroundStyle(event.kind == .warning ? FactoryDesign.failed : FactoryDesign.rowText)
                        .lineLimit(showsDetails ? 3 : 1)
                    if showsDetails { Text(event.detail).factoryCaption().lineLimit(5) }
                }
                .padding(.vertical, 2)
            }
            Button(showsDetails ? "閉じる" : "詳しく見る") { showsDetails.toggle() }.padding(.leading, -2)
        }
    }
}
