import SwiftUI

/// The pieces of an entry: a line of links, an index table, lines that need the user's eye. One form for every card,
/// screen and sheet of the window.
struct FactoryLinks<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { content }
            VStack(alignment: .leading, spacing: 4) { content }   // the narrow details column
        }
        .padding(.leading, -2).padding(.top, 6).padding(.bottom, -6)
    }
}

/// `table.idx`: number, text, state at the right end, a thin line below.
struct FactoryIndexLine: View {
    enum Tone { case normal, done, now }

    var number: String?
    let title: String
    var state = ""
    var tone = Tone.normal
    var stateWidth: CGFloat = 92

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if let number {
                Text(number).font(.harness(size: 10)).tracking(2)
                    .foregroundStyle(FactoryDesign.muted)
                    .frame(width: 44, alignment: .leading)
            }
            Text(title).font(.harness(size: 13)).lineSpacing(4)
                .foregroundStyle(tone == .done ? FactoryDesign.muted : FactoryDesign.rowText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(state.uppercased()).font(.harness(size: 10)).tracking(2.6)
                .foregroundStyle(tone == .now ? FactoryDesign.live : tone == .done ? FactoryDesign.muted : FactoryDesign.dim)
                .liveGlow(tone == .now)
                .frame(minWidth: stateWidth, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .factoryLine(.bottom)
    }
}

/// Name at the left, value at the right: settings, measurements, facts.
struct FactoryValueLine: View {
    let name: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text(name).foregroundStyle(FactoryDesign.caption)
            Spacer(minLength: 0)
            Text(value).monospacedDigit().foregroundStyle(FactoryDesign.link).multilineTextAlignment(.trailing)
        }
        .font(.harness(size: 11)).tracking(0.6)
        .padding(.vertical, 5)
        .factoryLine(.bottom)
    }
}

/// What the user should look at before going on. The words carry it; the only mark is a line at the left.
struct FactoryAttention: View {
    let title: String
    var lines: [String] = []
    var isFailure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.harness(size: 11)).tracking(1.6)
                .foregroundStyle(isFailure ? FactoryDesign.failed : Color.white)
            ForEach(lines, id: \.self) { line in
                Text(line).font(.harness(size: 12.5)).lineSpacing(5).foregroundStyle(FactoryDesign.link)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 14).padding(.vertical, 2)
        .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
        .overlay(alignment: .leading) {
            Rectangle().fill(isFailure ? FactoryDesign.failed : FactoryDesign.selectionLine).frame(width: 1)
        }
    }
}

/// A job that runs: a thin line that fills when its share is known, and what it is doing now.
struct FactoryProgress: View {
    var share: Double?
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 0) {
                Text("●").foregroundStyle(FactoryDesign.live).liveGlow()
                Text("　" + text).foregroundStyle(FactoryDesign.caption)
            }
            .font(.harness(size: 11)).tracking(0.7).monospacedDigit()
            if let share {
                GeometryReader { place in
                    Rectangle().fill(FactoryDesign.glassLineStrong)
                    Rectangle().fill(FactoryDesign.live).frame(width: place.size.width * min(1, max(0, share)))
                }
                .frame(maxWidth: FactoryText.entryWidth).frame(height: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One value that becomes another: file names, cells.
struct FactoryChangeLine: View {
    var place: String?
    let before: String
    let after: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let place { Text(place).foregroundStyle(FactoryDesign.muted).frame(width: 120, alignment: .leading) }
            Text(before).foregroundStyle(FactoryDesign.caption).frame(maxWidth: .infinity, alignment: .leading)
            Text("→").foregroundStyle(FactoryDesign.arrow)
            Text(after).foregroundStyle(FactoryDesign.rowText).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11.5, design: .monospaced)).lineLimit(1).truncationMode(.middle)
        .padding(.vertical, 6)
        .factoryLine(.bottom)
    }
}

/// A line to write one value into, with what is done with it at its right end.
struct FactoryLineField<Links: View>: View {
    let prompt: String
    @Binding var text: String
    @ViewBuilder let links: Links

    var body: some View {
        HStack(spacing: 18) {
            FactoryField(prompt: prompt, text: $text, size: 13)
            links
        }
        .padding(.vertical, 6)
        .factoryLine(.bottom, FactoryDesign.glassLineStrong)
        .frame(maxWidth: FactoryText.entryWidth)
    }
}

/// Something long that is closed until asked for.
struct FactoryFold<Content: View>: View {
    let title: String
    @State var isOpen = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("\(title)　\(isOpen ? "−" : "＋")") { isOpen.toggle() }.padding(.leading, -2)
                .accessibilityValue(isOpen ? "開いています" : "閉じています")
            if isOpen { content }
        }
    }
}
