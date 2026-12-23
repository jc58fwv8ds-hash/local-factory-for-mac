import HarnessCore
import SwiftUI

/// The picture of a work, or what stands in its place while there is none.
struct WorkPicture: View {
    let work: Work
    let facts: WorkFacts
    var textSize: CGFloat = 11

    var body: some View {
        GeometryReader { place in
            Group {
                if work.state == .ready, let image = facts.facts(for: work.file)?.thumbnail {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    words.frame(maxWidth: .infinity, maxHeight: .infinity).background(FactoryDesign.emptyTile)
                }
            }
            .frame(width: place.size.width, height: place.size.height)
            .clipped()
        }
        .task(id: work.file) { if work.state == .ready { await facts.load(work.file) } }
    }

    @ViewBuilder private var words: some View {
        VStack(spacing: 7) {
            switch work.state {
            case .ready: EmptyView()
            case .missing:
                Text("ファイルが\n見つかりません").lineSpacing(5).foregroundStyle(FactoryDesign.action)
                Text(work.file?.lastPathComponent ?? "").font(.harness(size: textSize - 1)).foregroundStyle(FactoryDesign.muted)
                    .lineLimit(1).truncationMode(.middle)
            case .running:
                Text("● 生成中").foregroundStyle(FactoryDesign.live).liveGlow()
            case .failed: Text("生成できませんでした").foregroundStyle(FactoryDesign.action)
            case .stopped: Text("止めました").foregroundStyle(FactoryDesign.caption)
            }
        }
        .font(.harness(size: textSize)).tracking(0.7)
        .multilineTextAlignment(.center)
        .padding(8)
    }
}

/// A tile of the Images screen: the picture with its number and kind below. The selected original and marked derived
/// works turn white. A click selects, ⌘-click marks, a double click opens it large.
struct WorkTile: View {
    let work: Work
    @Bindable var works: WorksModel
    let width: CGFloat
    var isDerived = false

    private var isMarked: Bool { works.marked.contains(work.id) }
    private var isSelected: Bool { works.selectedID == work.id }
    private var isLight: Bool { isSelected || isMarked }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WorkPicture(work: work, facts: works.facts)
                .frame(width: width, height: width * 4 / 3)
                .overlay { Rectangle().strokeBorder(line, lineWidth: 1) }
            caption
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .tileHover()
        .opacity(work.parentIsMissing ? 0.35 : 1)
        .sandCrumble(enabled: isLight)
        .onTapGesture(count: 2) { if work.state == .ready { works.openID = work.id } }
        .simultaneousGesture(TapGesture().modifiers(.command).onEnded { works.toggleMark(work) })
        .simultaneousGesture(TapGesture().onEnded {
            if !NSEvent.modifierFlags.contains(.command) { works.selectedID = work.id }
        })
        .help(work.instruction)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(work.number) \(work.title) \(work.kindName)")
        .accessibilityAddTraits(isLight ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { works.selectedID = work.id }
        .accessibilityAction(named: isMarked ? "選択から外す" : "まとめて選ぶ") { works.toggleMark(work) }
    }

    private var line: Color {
        isLight ? .white : work.state == .missing ? FactoryDesign.selectionLine : FactoryDesign.tileLine
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(isDerived ? "\(work.number) \(work.kindName)\(isMarked ? " ✓" : "")" : "\(work.number) \(work.title)\(isMarked ? " ✓" : "")")
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !isDerived { Text(work.kindName).fixedSize() }
            }
            if work.parentIsMissing { Text("元が見つからない") }
        }
        .font(.harness(size: 11)).tracking(0.55).lineLimit(isDerived ? 2 : 1)
        .foregroundStyle(isLight ? Color.black : FactoryDesign.caption)
        .padding(.horizontal, isDerived && !isLight ? 0 : isDerived ? 7 : 8)
        .padding(.top, isDerived ? 5 : 7).padding(.bottom, isDerived ? 5 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isLight ? Color.white : .clear)
        .padding(.top, isDerived ? 6 : 0)
    }
}

extension Work {
    /// What it is, in one word: made from nothing, or a change of another work.
    var kindName: String {
        switch state {
        case .running: "生成中"
        case .failed: "失敗"
        case .stopped: "中止"
        case .ready, .missing: parentID == nil ? "生成" : "加工"
        }
    }

    var dateText: String {
        madeAt.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)（\(weekday: .abbreviated)）\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                                   locale: Locale(identifier: "ja_JP"), timeZone: .current, calendar: .current))
    }
}

extension WorksModel {
    func toggleMark(_ work: Work) {
        if marked.remove(work.id) == nil { marked.insert(work.id) }
    }
}
