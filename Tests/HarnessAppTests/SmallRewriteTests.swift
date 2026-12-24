import Foundation
import Testing
@testable import HarnessCore

/// What may be changed for 「いい感じに直して」 without asking (2026-12-24): read from the lines themselves, not from what the model says.
struct SmallRewriteTests {
    /// The file of the run that lost its delete button, cut down.
    private static let row = """
    import SwiftUI

    struct PlantRowView: View {
        let plant: Plant
        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(plant.name)
                    .font(.title)
                Text("残り\\(days)日")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text("合計 \\(total)円")
                Button("水をあげた") { onWater() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button("あとで") { later() }
            }
            .padding(4)
            .swipeActions { Button("削除", role: .destructive) { onDelete(plant) } }
        }
    }
    """

    private static let watering = "Button(\"水をあげた\") { onWater() }\n    .buttonStyle(.borderedProminent)\n    .controlSize(.small)"

    private func accepted(_ before: String, _ after: String, in file: String = row) -> SmallRewrite? {
        SmallRewrite.accepted(path: "Row.swift", before: before, after: after, in: file)
    }

    @Test(arguments: [
        (".font(.caption)", ".font(.subheadline)", "「残り…日」の小さい文字を大きくする"),
        (".foregroundStyle(.tertiary)", ".foregroundStyle(.secondary)", "「残り…日」の薄い灰色の文字を濃くする"),
        (".foregroundStyle(.tertiary)", ".foregroundColor(.secondary)", "「残り…日」の薄い灰色の文字を濃くする"),
        (".padding(4)", ".padding(12)", "詰まった余白を広げる"),
        ("VStack(alignment: .leading, spacing: 6) {", "VStack(alignment: .leading, spacing: 12) {", "詰まった余白を広げる"),
        (".controlSize(.small)", ".controlSize(.large)", "「水をあげた」のボタンを大きくする"),
        (#"Text("合計 \(total)円")"#, #"Text("合計 \(total.formatted())円")"#, "「合計 …円」の数を3桁ごとに区切る"),
        (#"Text("残り\(days)日")"#, "Text(\"残り\\(days)日\")\n    .monospacedDigit()", "「残り…日」の変わる数字の幅をそろえる"),
    ] as [(String, String, String)])
    func whatAnybodyWouldTakeIsTaken(_ change: (before: String, after: String, words: String)) throws {
        // `.controlSize` is judged with the button it stands at.
        let whole = change.before == ".controlSize(.small)" ? "Button(\"水をあげた\") { onWater() }\n    .buttonStyle(.borderedProminent)\n    " : ""
        let own = change.before.hasPrefix(".font") || change.before.hasPrefix(".foreground") ? "Text(\"残り\\(days)日\")\n    .font(.caption)\n    .foregroundStyle(.tertiary)" : nil
        let before = own ?? whole + change.before
        let rewrite = try #require(accepted(before, own?.replacingOccurrences(of: change.before, with: change.after) ?? whole + change.after))
        #expect(rewrite.changes == [change.words])
        let written = try #require(rewrite.applied(to: Self.row))
        #expect(written != Self.row && rewrite.undone(in: written) == Self.row)
        // The indentation is the file's own, whatever the model wrote.
        #expect(written.components(separatedBy: "\n").allSatisfy { ReplaceEdit.leading($0) % 4 == 0 })
        #expect(rewrite.applied(to: written) == nil)   // never a second time
    }

    /// Everything the first run did without being asked, and what the measured answers tried.
    @Test(arguments: [
        ("Text(plant.name)", #"Text("🌱 " + plant.name)"#),                                                          // other words
        (#"Text("残り\(days)日")"#, #"Text("あと\(days)日")"#),
        (#"Button("あとで") { later() }"#, ""),                                                                       // a button gone
        (#"Button("あとで") { later() }"#, #"Button("あとで") { onWater() }"#),                                       // does something else
        (#".swipeActions { Button("削除", role: .destructive) { onDelete(plant) } }"#, ""),
        (#".swipeActions { Button("削除", role: .destructive) { onDelete(plant) } }"#, ".padding(8)"),
        (".foregroundStyle(.tertiary)", ".foregroundStyle(.green)"),                                                   // a colour
        (".foregroundStyle(.tertiary)", ""),
        (".padding(4)", ".padding(4)"),                                                                                // nothing
        (".padding(4)", ".padding(2)"),                                                                                // smaller
        (".padding(4)", ".padding(60)"),
        (".padding(4)", ".padding(4)\n.background(.green)"),
        (".padding(4)", ".padding(inset)"),
        (".padding(4)", "   .padding( 4 )"),
        ("Text(plant.name)\n    .font(.title)", "Text(plant.name)"),
        ("VStack(alignment: .leading, spacing: 6) {", "VStack(alignment: .center, spacing: 12) {"),
        ("VStack(alignment: .leading, spacing: 6) {", "HStack(alignment: .leading, spacing: 12) {"),
        ("VStack(alignment: .leading, spacing: 6) {", "VStack(alignment: .leading, spacing: 48) {"),
        ("VStack(alignment: .leading, spacing: 6) {", "VStack(alignment: .leading, spacing: 2) {"),
        (Self.watering, Self.watering.replacingOccurrences(of: ".small", with: ".mini")),
        // The frame of the button above is not this one's.
        (Self.watering + "\nButton(\"あとで\") { later() }", Self.watering + "\nButton(\"あとで\") { later() }\n    .controlSize(.large)"),
        (#"Button("あとで") { later() }"#, "Button(\"あとで\") { later() }\n    .controlSize(.large)"),              // changes nothing there
        (#"Text("残り\(days)日")"#, #"Text("残り\(days.formatted())日")"#),                                           // no amount
        (#"Text("合計 \(total)円")"#, #"Text(total, format: .currency(code: "JPY"))"#),
        ("Text(plant.name)", "Text(plant.name)\n    .monospacedDigit()"),                                             // no number
        ("let plant: Plant", "var plant: Plant"),
        ("Text(plant.title)", "Text(plant.title)\n    .padding(8)"),                                                  // stands nowhere
    ] as [(String, String)])
    func anythingElseIsRefused(_ change: (before: String, after: String)) {
        #expect(accepted(change.before, change.after) == nil)
    }

    @Test func lettersGrowWithinTheirOwnKind() {
        let file = "Text(\"題\")\n    .font(.system(size: 11, weight: .bold))\nText(\"長い\")\n    .font(.footnote.monospaced())\nText(\"大\")\n    .font(.body)"
        func font(_ old: String, _ new: String) -> [String]? { accepted(".font(\(old))", ".font(\(new))", in: file)?.changes }
        #expect(font(".system(size: 11, weight: .bold)", ".system(size: 15, weight: .bold)") == ["小さい文字を大きくする"])
        #expect(font(".system(size: 11, weight: .bold)", ".system(size: 15, weight: .light)") == nil)
        #expect(font(".system(size: 11, weight: .bold)", ".system(size: 23, weight: .bold)") == nil)   // more than twice
        #expect(font(".system(size: 11, weight: .bold)", ".body") == nil)
        #expect(font(".footnote.monospaced()", ".callout.monospaced()") == ["小さい文字を大きくする"])
        #expect(font(".footnote.monospaced()", ".callout") == nil)
        #expect(font(".footnote.monospaced()", ".caption.monospaced()") == nil)
        #expect(font(".body", ".title") == nil)   // big enough
    }

    /// Of two alike nobody can say which became which.
    @Test func aPartWithTwoFontsKeepsThem() {
        #expect(accepted("Text(a)\n.font(.caption)", "Text(a)\n.font(.callout)\n.font(.subheadline)", in: "Text(a)\n.font(.caption)") == nil)
        let two = "Text(a)\n.font(.caption)\n.font(.footnote)"
        #expect(accepted(two, "Text(a)\n.font(.callout)", in: two) == nil)
    }

    @Test func onlyAPaleGreyGrowsDarker() {
        func grey(_ old: String, _ new: String = ".secondary") -> Bool {
            accepted("Text(a)\n.foregroundStyle(\(old))", "Text(a)\n.foregroundStyle(\(new))", in: "Text(a)\n.foregroundStyle(\(old))") != nil
        }
        #expect(grey(".quaternary") && grey("Color.gray.opacity(0.4)", ".primary"))
        #expect(!grey(".green") && !grey(".secondary", ".primary") && !grey(".white.opacity(0.6)"))
    }

    @Test func stacksGetRoomBetweenTheirParts() {
        func room(_ old: String, _ new: String) -> [String]? { accepted(old + " {", new + " {", in: old + " {\n    Text(a)\n}")?.changes }
        #expect(room("VStack", "VStack(spacing: 12)") == ["詰まった余白を広げる"])
        #expect(room("LazyHStack", "LazyHStack(spacing: 12)") == ["詰まった余白を広げる"])
        #expect(room("VStack", "VStack(spacing: 4)") == nil)              // less than the system leaves by itself
        #expect(room("VStack(spacing: 0)", "VStack(spacing: 8)") == nil)   // drawn without a gap on purpose
    }

    @Test func amountsAreKnownByTheirSign() {
        func grouped(_ text: String) -> [String]? {
            accepted("Text(\"\(text.replacingOccurrences(of: "#", with: "\\(n)"))\")", "Text(\"\(text.replacingOccurrences(of: "#", with: "\\(n.formatted())"))\")",
                     in: "Text(\"\(text.replacingOccurrences(of: "#", with: "\\(n)"))\")")?.changes
        }
        #expect(grouped("今日 #歩") == ["「今日 …歩」の数を3桁ごとに区切る"])
        #expect(grouped("¥#") == ["「¥…」の数を3桁ごとに区切る"])
        #expect(grouped("#月") == nil)
    }

    @Test func paddingsAreComparedSideBySide() {
        let file = "Text(a)\n    .padding(.horizontal, 4)\n    .padding(.top, 2)\nText(b)"
        func pad(_ new: String) -> [String]? {
            accepted("Text(a)\n    .padding(.horizontal, 4)\n    .padding(.top, 2)", "Text(a)\n" + new, in: file)?.changes
        }
        #expect(pad("    .padding(.horizontal, 12)\n    .padding(.top, 8)") == ["詰まった余白を広げる"])
        #expect(pad("    .padding(.horizontal, 12)\n    .padding(.top, 2)") == ["詰まった余白を広げる"])
        #expect(pad("    .padding(.horizontal, 12)\n    .padding(.bottom, 8)") == nil)   // the top one is gone
        #expect(pad("    .padding(.horizontal, 12)") == nil)
        #expect(pad("") == nil)
        #expect(pad("    .padding(.horizontal, 2)\n    .padding(.top, 8)") == nil)
        #expect(accepted("Text(b)", "Text(b)\n    .padding(.vertical, 8)", in: file)?.changes == ["詰まった余白を広げる"])
        #expect(accepted("Text(b)", "Text(b)\n    .padding(.vertical, 28)", in: file) == nil)
        #expect(accepted("Text(b)", "Text(b)\n    .padding(-8)", in: file) == nil)
    }

    /// The keyboard of numbers has no key that puts it away, no minus and no point.
    @Test func theNumberKeyboardOnlyWhereANumberIsReadAndTheKeyboardCanGo() {
        func field(_ title: String, _ use: String, _ kind: String, around: String = "Form", more: String = "") -> [String]? {
            let line = "TextField(\"\(title)\", text: $amount)\(more)"
            return accepted(line, line + "\n    .keyboardType(.\(kind))", in: "\(around) {\n    \(line)\n}\nlet value = \(use)")?.changes
        }
        #expect(field("金額", "Int(amount)", "numberPad") == ["「金額」の入力欄に数字のキーボードを出す"])
        #expect(field("金額", "Double(amount)", "decimalPad") == ["「金額」の入力欄に数字のキーボードを出す"])
        #expect(field("金額", "Double(amount)", "numberPad") == nil)       // no point on it
        #expect(field("金額", "amount.count", "numberPad") == nil)          // read as words
        #expect(field("気温", "Int(amount)", "numberPad") == nil)           // may be below zero
        #expect(field("金額", "Int(amount)", "numberPad", around: "VStack") == nil)
        #expect(field("金額", "Int(amount)", "numberPad", more: ".onSubmit { save() }") == nil)
        #expect(field("金額", "Int(amount)", "emailAddress") == nil)
    }

    @Test func linesThatStandTwiceOrCannotBeReadAreLeftAlone() {
        #expect(accepted(".padding(4)", ".padding(8)", in: "Text(a)\n.padding(4)\nText(b)\n.padding(4)") == nil)
        #expect(accepted("Text(a) /* 見出し */", "Text(a) /* 見出し */\n.padding(8)", in: "Text(a) /* 見出し */") == nil)
        #expect(accepted("", ".padding(8)", in: "Text(a)\n") == nil)
        #expect(accepted("Text(a)\n.padding(4) // 狭い", "Text(a)\n.padding(8) // 広い", in: "Text(a)\n.padding(4) // 狭い") == nil)   // its remark too
        #expect(accepted("Text(a)\n.padding(4) // 狭い", "Text(a)\n.padding(8) // 狭い", in: "Text(a)\n.padding(4) // 狭い") != nil)
        let long = (0..<25).map { "Text(\"\($0)\")" }.joined(separator: "\n")
        #expect(accepted(long, long + "\n.padding(8)", in: long) == nil)
        #expect(accepted(##"Text(#"a"#)"##, ##"Text(#"a"#)"## + "\n.padding(8)", in: ##"Text(#"a"#)"##) == nil)
        // It could not be found again to be taken back.
        #expect(accepted(".padding(4)", ".padding(8)", in: "Text(a)\n.padding(4)\nText(b)\n.padding(8)\nText(c)\n.padding(8)") == nil)
        // It stands there already: the same line once more.
        #expect(accepted("Text(b)", ".padding(8)\nText(b)", in: "Text(a)\n    .padding(8)\nText(b)") == nil)
    }

    /// The file has been put into another block meanwhile: the lines would not be its own any more.
    @Test func linesMovedInwardsAreNotTheSame() throws {
        let rewrite = try #require(accepted("Text(a)\n    .padding(4)", "Text(a)\n    .padding(8)", in: "Text(a)\n    .padding(4)"))
        #expect(rewrite.applied(to: "VStack {\n    Text(a)\n        .padding(4)\n}") == nil)
        #expect(rewrite.undone(in: "VStack {\n    Text(a)\n        .padding(8)\n}") == nil)
    }

    /// The words name what a person reads at that place, and nothing when the part has no words of its own.
    @Test func theChangeIsNamedAtThePartItBelongsTo() {
        let file = "Text(\"題\")\nImage(systemName: \"leaf\")\n    .font(.caption)\nText(name)\n    .font(.caption2)\nHStack { Text(\"中\") }\n    .padding(2)"
        #expect(accepted("Text(name)\n    .font(.caption2)", "Text(name)\n    .font(.callout)", in: file)?.changes == ["小さい文字を大きくする"])
        let below = "Text(\"題\")\nText(name)\n    .font(.caption2)", inside = "Section(\"設定\") {\n    row\n        .font(.caption)"
        #expect(accepted(below, below.replacingOccurrences(of: "caption2", with: "callout"), in: below)?.changes == ["小さい文字を大きくする"])
        #expect(accepted(inside, inside.replacingOccurrences(of: "caption", with: "callout"), in: inside + "\n}")?.changes == ["小さい文字を大きくする"])
        #expect(accepted("HStack { Text(\"中\") }\n    .padding(2)", "HStack { Text(\"中\") }\n    .padding(8)", in: file)?.changes == ["詰まった余白を広げる"])
    }
}
