import Foundation

/// A change after which the app no longer shows what its user has saved. It builds and its tests pass, since they begin with an
/// empty store; only a phone that has used the app shows it. 2026-12-24: `var note: String` on a stored class, with its first value
/// only in `init`: the old store could not be opened, the app went on in memory, the plants were gone from the screen and the new
/// ones with every start. Then `interval` became `wateringInterval` and the store moved from 「PlantStore」 to the usual place: no
/// plant was shown. Each rule was measured with a store that the old class had written (eval/real-use-20261223).
public enum StoredDataCheck {
    /// Only what this run changed. Nothing is said of a project that brings its own migration.
    public static func diagnostics(request: String?, rootURL: URL, savedFiles: [String], before: (String) -> String?) -> [BuildFailureDiagnostic] {
        let now = SwiftOutline.iPhoneFiles(under: rootURL)
        let old = now.map { (path: $0.path, text: savedFiles.contains($0.path) ? before($0.path) ?? $0.text : $0.text) }
        return findings(before: old, after: now, mayRemove: asksToRemove(RequestCheck.words(request ?? "")))
            .map { BuildFailureDiagnostic(validationKind: .build, relativePath: $0.path, line: $0.line, column: nil, message: $0.message) }
    }

    struct Finding: Equatable {
        let path: String, line: Int, message: String
    }

    static func asksToRemove(_ request: String) -> Bool {
        request.range(of: #"消し|消す|削除|なくし|無くし|なくす|外し|外す|取り除|やめ|廃止|いらない|不要"#, options: .regularExpression) != nil
    }

    static func findings(before: [(path: String, text: String)], after: [(path: String, text: String)], mayRemove: Bool = false) -> [Finding] {
        let old = before.map { SwiftOutline(path: $0.path, text: $0.text) }, now = after.map { SwiftOutline(path: $0.path, text: $0.text) }
        guard !now.contains(where: { $0.matches(#"\b(SchemaMigrationPlan|VersionedSchema)\b"#) }) else { return [] }
        let were = old.flatMap(\.storedClasses), are = now.flatMap(\.storedClasses)
        let ownValues = Set(now.flatMap { source in
            source.ranges(#"\b(?:enum|struct)\s+(\w+)"#).map { source.code.substring(with: $0.range(at: 1)) }
        })
        let changed = were.flatMap { was in
            are.first { $0.name == was.name }.map { $0.findings(since: was, ownValues: ownValues, mayRemove: mayRemove) } ?? []
        }
        return changed + renamedClass(were, are, mayRemove: mayRemove) + movedStore(old, now, Set(were.map(\.name)))
    }

    /// Opened, and empty: the old rows belong to a class that is no longer there.
    private static func renamedClass(_ were: [StoredClass], _ are: [StoredClass], mayRemove: Bool) -> [Finding] {
        guard let gone = were.first(where: { was in !are.contains { $0.name == was.name } }), !mayRemove else { return [] }
        guard let new = are.first(where: { new in !were.contains { $0.name == new.name } }) else { return [] }
        return [Finding(path: new.path, line: new.line, message: "保存している型の名前が `\(gone.name)` から `\(new.name)` に変わっています。"
            + "利用者がこれまでに保存したものは `\(gone.name)` のものとして残っているので、アプリには何も表示されません。"
            + "型の名前を `\(gone.name)` に戻してください。")]
    }

    /// Another place than before. The old one may still be named in code that no screen uses any more: 2026-12-24, `Store` went on
    /// naming 「PlantStore」 while the app took `.modelContainer(for: Plant.self)`. A place of its own for a new class is no move.
    private static func movedStore(_ old: [SwiftOutline], _ now: [SwiftOutline], _ classes: Set<String>) -> [Finding] {
        let were = old.flatMap(\.stores), are = now.flatMap(\.stores)
        guard let was = were.first(where: { was in !are.contains { $0.name == was.name } }) ?? were.first,
              let new = are.first(where: { new in !were.contains { $0.name == new.name } && !new.isOnlyFor(classesOutside: classes) }) else { return [] }
        let lines = Set(now.first { $0.path == new.path }?.lines ?? [])
        let gone = (old.first { $0.path == new.path }?.lines ?? []).filter { !lines.contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.range(of: #"(?i)container|configuration|store"#, options: .regularExpression) != nil && !$0.hasPrefix("//") }
        return [Finding(path: new.path, line: new.line, message: "データの保存場所が、\(was.told)から\(new.told)に変わっています。"
            + "利用者がこれまでに保存したものは前の場所に残ったままで、アプリには何も表示されません。"
            + "`\(new.written)` をやめて、前と同じ場所だけを開くように戻してください。前の書き方: "
            + (gone.isEmpty ? [was.written] : Array(gone.prefix(6))).map { "`\($0)`" }.joined(separator: "、"))]
    }
}

/// A class SwiftData keeps, with what it keeps of it.
struct StoredClass {
    struct Property: Equatable {
        let name: String, type: String?, hasDefault: Bool, originalName: String?, line: Int
        /// The declaration as written.
        let written: String

        var isOptional: Bool { type?.hasSuffix("?") == true || type?.hasPrefix("Optional<") == true }
    }

    let name: String, path: String, line: Int
    let properties: [Property]

    func findings(since was: StoredClass, ownValues: Set<String>, mayRemove: Bool) -> [StoredDataCheck.Finding] {
        let added = properties.filter { new in new.originalName == nil && !was.properties.contains { $0.name == new.name } }
        let gone = was.properties.filter { old in !properties.contains { $0.name == old.name || $0.originalName == old.name } }
        return gone.compactMap { told(gone: $0, heir: heir(of: $0, among: added), mayRemove: mayRemove) }
            + added.filter { new in !gone.contains { heir(of: $0, among: added)?.name == new.name } }.compactMap { told(added: $0, ownValues: ownValues) }
            + properties.compactMap { new in was.properties.first { $0.name == new.name }.flatMap { told(new, was: $0) } }
    }

    private func heir(of old: Property, among added: [Property]) -> Property? { added.first { $0.type == old.type } }

    private func told(gone old: Property, heir: Property?, mayRemove: Bool) -> StoredDataCheck.Finding? {
        guard heir != nil || !mayRemove else { return nil }
        let lost = "保存していた項目 `\(name).\(old.name)` がなくなっています。利用者がこれまでに保存した `\(old.name)` の値が、アプリを新しくすると失われます。"
        guard let heir else {
            return .init(path: path, line: line, message: lost + "消すようには頼まれていないので、`\(old.written)` を戻してください。")
        }
        return .init(path: path, line: heir.line, message: lost
            + "`\(heir.name)` の意味と単位が `\(old.name)` と同じなら、宣言を `@Attribute(originalName: \"\(old.name)\") \(heir.written)` にして値を引き継いでください。"
            + "意味か単位が違うなら、`\(old.written)` を元のまま残し、`\(heir.name)` は初期値の無い `\(heir.type ?? "")?` にして、"
            + "nil のときは `\(old.name)` から計算した値を使ってください。")
    }

    private func told(added new: Property, ownValues: Set<String>) -> StoredDataCheck.Finding? {
        guard let type = new.type, !new.isOptional else { return nil }
        let start = "保存する項目 `\(name).\(new.name)` を足しましたが、前から使っている人の保存データには、この項目がありません。"
        if ownValues.contains(type) {
            return .init(path: path, line: new.line, message: start + "型が `\(type)` のままだと、初期値を書いても、保存してあるものを読む所でアプリが落ちるか、保存データを開けません。"
                + "型を `\(type)?` にして、使う所で nil のときの値を決めてください。")
        }
        guard !new.hasDefault else { return nil }
        return .init(path: path, line: new.line, message: start + "宣言に初期値が無いと(`init` の初期値では足りません)、保存データを開けず、これまでの内容が全部見えなくなります。"
            + "`\(new.written)` の行に ` = 初期値` を足すか、ふさわしい初期値が無いなら型を `\(type)?` にしてください。")
    }

    private func told(_ new: Property, was old: Property) -> StoredDataCheck.Finding? {
        guard let from = old.type, let to = new.type, from != to, to != from + "?", !(Self.numbers.contains(from) && Self.numbers.contains(to)) else { return nil }
        if from == to + "?" {
            return new.hasDefault ? nil : .init(path: path, line: new.line, message: "保存している項目 `\(name).\(new.name)` の型から `?` が外れています。"
                + "値の無いまま保存されたものが1つでもあると、保存データを開けず、利用者がこれまでに保存した内容が全部見えなくなります。"
                + "`\(old.written)` に戻すか、`\(new.written)` の行に ` = 初期値` を足してください。")
        }
        return .init(path: path, line: new.line, message: "保存している項目 `\(name).\(new.name)` の型が `\(from)` から `\(to)` に変わっています。"
            + "このままだと保存データを開けず、利用者がこれまでに保存した内容が全部見えなくなります。"
            + "`\(old.written)` を元のまま残し、新しい型の値は別の名前の項目 `\(to.hasSuffix("?") ? to : to + "?")` として足して、nil のときは `\(new.name)` から作った値を使ってください。")
    }

    private static let numbers: Set = ["Int", "Int16", "Int32", "Int64", "Double", "Float"]
}

private struct StorePlace {
    /// 「PlantStore」, the address given, or nothing for the place SwiftData takes by itself.
    let name: String, written: String, path: String, line: Int
    var told: String { name.isEmpty ? "既定の場所" : "「\(name)」" }

    func isOnlyFor(classesOutside known: Set<String>) -> Bool {
        let named = Set(TypeCheckTimeoutHints.matches(#"\b(\w+)\.self\b"#, in: written))
        return !named.isEmpty && named.isDisjoint(with: known)
    }
}

extension SwiftOutline {
    var storedClasses: [StoredClass] {
        ranges(#"@Model\b[^{}]*?\bclass\s+(\w+)[^{}]*\{"#).compactMap { found in
            guard let body = block(at: found.range.upperBound - 1) else { return nil }
            return StoredClass(name: code.substring(with: found.range(at: 1)), path: path, line: line(of: found.range(at: 1).location),
                               properties: kept(in: body))
        }
    }

    /// The `var` of the class itself, without what it works out or keeps to itself.
    private func kept(in body: Range<Int>) -> [StoredClass.Property] {
        var inner: [Range<Int>] = [], index = body.lowerBound + 1
        while index < body.upperBound {
            if character(index) == "{", let block = block(at: index) { inner.append(block); index = block.upperBound } else { index += 1 }
        }
        let declaration = #"((?:@\w+(?:[ \t]*\([^()\n]*\))?\s+)*)((?:(?:public|internal|private|fileprivate|static|final)(?:\(set\))?\s+)*)var\s+(\w+)[ \t]*(?::[ \t]*([^={}\n]+?))?[ \t]*(=|\{\s*(?:didSet|willSet)?|(?=\n|;|\}))"#
        return ranges(declaration, in: body).compactMap { found in
            func word(_ group: Int) -> String { code.substring(with: found.range(at: group)) }
            guard !inner.contains(where: { $0.contains(found.range.location) }), !word(1).contains("@Transient"), !word(2).contains("static"),
                  !word(5).hasPrefix("{") || word(5).hasSuffix("Set") else { return nil }
            let lineEnd = code.range(of: "\n", options: [], range: NSRange(location: found.range(at: 3).location, length: body.upperBound - found.range(at: 3).location))
            let start = found.range(at: 2).location
            return StoredClass.Property(
                name: word(3), type: found.range(at: 4).location == NSNotFound ? nil : word(4).trimmingCharacters(in: .whitespaces),
                hasDefault: word(5) == "=",
                originalName: TypeCheckTimeoutHints.matches(#"originalName\s*:\s*"([^"]+)""#, in: written(in: found.range.location..<start)).first,
                line: line(of: found.range(at: 3).location),
                written: written(in: start..<(lineEnd.location == NSNotFound ? found.range.upperBound : lineEnd.location)).trimmingCharacters(in: .whitespaces))
        }
    }

    /// Where the app keeps what is stored; a store that is only in memory is none.
    fileprivate var stores: [StorePlace] {
        ranges(#"\b(ModelConfiguration|ModelContainer|modelContainer)\s*\("#).compactMap { found in
            guard let call = block(at: found.range.upperBound - 1), !matches(#"\b(isStoredInMemoryOnly|inMemory)\s*:\s*true\b"#, in: call) else { return nil }
            let text = written(in: call), isPlace = code.substring(with: found.range(at: 1)) == "ModelConfiguration"
            guard isPlace || text.range(of: #"^\(\s*for\s*:"#, options: .regularExpression) != nil && !contains("configurations", in: call) else { return nil }
            let name = !isPlace ? nil : TypeCheckTimeoutHints.matches(#"^\(\s*"([^"]+)""#, in: text).first ?? TypeCheckTimeoutHints.matches(#"\burl\s*:\s*([^,()\n]+)"#, in: text).first
            return StorePlace(name: name ?? "", written: written(in: found.range.location..<call.upperBound), path: path, line: line(of: found.range.location))
        }
    }
}
