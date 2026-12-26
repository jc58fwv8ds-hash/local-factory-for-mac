import Foundation

/// Prototype only (2026-12-26, 監督 instruction): not wired into the autopilot's own pipeline. Produces the source
/// text of one generic XCTest/Testing file from a small, structured description of a SwiftData model and its
/// store — the mechanical half of 候補2 ("Factory自身が仕上げの行動テストを書く",
/// `~/local-factory-evidence-20261224/candidate2-demo-20261226/RESULTS.md`), whose own test
/// (`TwoRecordIdentityDemoTests.swift`) was hand-typed for one app's exact names. This type produces the same test
/// from a `Plan` instead, to show the generation step itself can be mechanical — the `Plan`'s fields are exactly
/// the facts `NewRecordIdentityCheck`'s own analysis already reads off real source (the model type, its sibling
/// store, a creation method and the mutation methods that take the model type as a parameter — the same parameter-
/// finding this session's own `PerCallContextMutateCheck`/`PerCallContextDeleteCheck` already do for a different
/// purpose); filling in a `Plan` by hand from Plant.swift here stands in for that extraction, which this round does
/// not implement.
public enum SwiftDataRoundTripTestSynthesizer {
    public struct Mutation {
        /// The store method's own name (`updateNote`), the record parameter's label (`plant`), the mutated
        /// property's name (`note`), and the one deterministic new value given to whichever of the two records
        /// this mutation targets — when the method actually takes the new value as a parameter at all.
        /// `newValue == nil` is the real `water(plant:)` shape (2026-12-26, 監督 instruction「water()のDate型変更
        /// を含める」): its body always writes `Date()` itself, with no parameter to drive the result to a chosen
        /// literal, so the generated test calls it with no extra argument and checks "changed from its own
        /// creation-time baseline" instead of "equals this literal" — still exact, still clock-independent at
        /// *comparison* time (the baseline was captured once, before any mutation ran; no live `Date()` appears
        /// in the comparison itself), just not asserting a specific resulting value nobody can predict.
        let method: String, recordLabel: String, property: String, newValue: String?
    }

    /// The property types this round's extraction recognizes as safe to mutate in a generated test. `String` and
    /// `Date` (2026-12-26, 監督 instruction「少なくともDate型の変更メソッドを検証できるようにすること」) are
    /// backed by the real `Plant`/`Store` evidence (`updateNote`/`water`, `RESULTS.md`第19節). `Int`/`Bool`
    /// (2026-12-26, 監督 instruction「Int/Bool等へ広げる場合は…赤→緑を確認できる型だけに限る」) are backed by a
    /// *synthetic* fixture instead: a systematic search of all 68 evidence projects' `@Model` declarations found
    /// no genuinely mutable `Int`/`Bool` property anywhere (the one real `Int`, `interval`, is only ever set at
    /// creation; every real `Bool` hit is the same computed `isOverdue: Bool { daysUntilNext < 0 }`, never a
    /// stored property) — `RESULTS.md`第20節 records this search and the synthetic fixture explicitly. Any type
    /// still not in this list (`[String]`, custom enums, …) is excluded on purpose: a mutation whose only changed
    /// property is of such a type is simply skipped (fail-closed per mutation, not per model and not per project).
    private enum PropertyKind: CaseIterable {
        case string, date, int, bool

        /// `\bvar\s+NAME\s*:\s*TYPE\b` for this kind's Swift type name.
        var typePattern: String {
            switch self {
            case .string: "String"
            case .date: "Date"
            case .int: "Int"
            case .bool: "Bool"
            }
        }

        /// A fixed, clock-independent literal: no `Date()`/`.now` anywhere, so the generated test's own result
        /// never depends on when it happens to run (監督 instruction「時刻比較は実行時刻依存で不安定にならない
        /// 形に」) — whole seconds only, exactly representable, so round-tripping through SwiftData's own storage
        /// cannot lose precision and turn an otherwise-passing comparison flaky.
        var newValueLiteral: String {
            switch self {
            case .string: "\"updated\""
            case .date: "Date(timeIntervalSince1970: 1_700_000_001)"
            case .int: "42"
            case .bool: "true"
            }
        }
    }

    public struct Plan {
        let testModule: String
        /// The `@Model` type this plan is for (`Plant`) — not used to run anything, only to keep each model's own
        /// generated function/file name distinct when a project has more than one (2026-12-26, 監督 instruction
        /// "複数@Model型がある場合の扱い"): two plans for two different models must never collide.
        let modelType: String
        /// The store type (`Store`) and its creation method (`add`), with the arguments (label, value) given to
        /// each of the two records, and the identifying property read back afterward (`name`) with each record's
        /// own value for it.
        let storeType: String
        let creationMethod: String
        let firstRecordArguments: [(label: String, value: String)]
        let secondRecordArguments: [(label: String, value: String)]
        let identifyingProperty: String
        let firstRecordIdentity: String
        let secondRecordIdentity: String
        /// The store's own read-everything property (`plants`).
        let readProperty: String
        let mutations: [Mutation]
    }

    /// The test body: create two records with distinct identifying values, then for each mutation apply it to only
    /// one of the two (alternating by index, so with more than one mutation both directions get exercised), and
    /// check — after a real reload from the store — that the mutated one actually changed to the new value *and*
    /// the untouched one still has exactly the value it had right after creation (captured once, before any
    /// mutation runs, never re-derived) — not merged into the mutated one, not silently changed too (2026-12-26,
    /// 監督 instruction「2レコードのうち片方だけを変更し…もう片方が変わっていないことまで判定する」, extending
    /// candidate2-demo's own defects 1/2/3).
    public static func synthesize(_ plan: Plan) -> String {
        func call(_ method: String, _ arguments: [(label: String, value: String)]) -> String {
            "\(method)(\(arguments.map { "\($0.label): \($0.value)" }.joined(separator: ", ")))"
        }
        func identified(_ identity: String) -> String {
            "store.\(plan.readProperty).first { $0.\(plan.identifyingProperty) == \(identity) }!"
        }
        func baselineName(_ record: String, _ property: String) -> String {
            "original\(record.prefix(1).uppercased() + record.dropFirst())\(property.prefix(1).uppercased() + property.dropFirst())"
        }
        var lines = [
            "import Foundation", "import Testing", "@testable import \(plan.testModule)", "",
            "/// Generated by SwiftDataRoundTripTestSynthesizer (prototype, 監督 instruction 2026-12-26):",
            "/// each mutation targets only one of the two records; the untouched one must keep its own,",
            "/// pre-mutation value — captured once, right after creation, never a live clock comparison.",
            "@Test func twoRecordsEachKeepTheirOwnIdentityAndMutationsFor\(plan.modelType)() {",
            "    let store = \(plan.storeType)()",
            // Not `let first = store.create(...)`: the creation method may not return the record at all
            // (candidate2-demo's own real, unrepaired evidence does not); looking it up by its own identifying
            // property right after, the same way the mutations below do, works either way.
            "    store.\(call(plan.creationMethod, plan.firstRecordArguments))",
            "    let first = \(identified(plan.firstRecordIdentity))",
            "    store.\(call(plan.creationMethod, plan.secondRecordArguments))",
            "    let second = \(identified(plan.secondRecordIdentity))",
        ]
        for mutation in plan.mutations {
            lines.append("    let \(baselineName("first", mutation.property)) = first.\(mutation.property)")
            lines.append("    let \(baselineName("second", mutation.property)) = second.\(mutation.property)")
        }
        for (index, mutation) in plan.mutations.enumerated() {
            let target = index.isMultiple(of: 2) ? "first" : "second"
            let arguments = mutation.newValue.map { ", \(mutation.property): \($0)" } ?? ""
            lines.append("    store.\(mutation.method)(\(mutation.recordLabel): \(target)\(arguments))")
        }
        lines += [
            "    let read1 = store.\(plan.readProperty).first { $0.\(plan.identifyingProperty) == \(plan.firstRecordIdentity) }",
            "    let read2 = store.\(plan.readProperty).first { $0.\(plan.identifyingProperty) == \(plan.secondRecordIdentity) }",
            "    #expect(store.\(plan.readProperty).count == 2, \"both records are still there, not merged into one\")",
        ]
        for (index, mutation) in plan.mutations.enumerated() {
            let targetIsFirst = index.isMultiple(of: 2)
            let targetRead = targetIsFirst ? "read1" : "read2"
            let otherRead = targetIsFirst ? "read2" : "read1"
            let targetBaseline = baselineName(targetIsFirst ? "first" : "second", mutation.property)
            let otherBaseline = baselineName(targetIsFirst ? "second" : "first", mutation.property)
            if let newValue = mutation.newValue {
                lines.append("    #expect(\(targetRead)?.\(mutation.property) == \(newValue), \"the mutated record's own \(mutation.property)\")")
            } else {
                lines.append("    #expect(\(targetRead)?.\(mutation.property) != \(targetBaseline), \"the mutated record's own \(mutation.property) actually changed\")")
            }
            lines.append("    #expect(\(otherRead)?.\(mutation.property) == \(otherBaseline), \"the untouched record's \(mutation.property), unchanged since creation\")")
        }
        lines.append("}")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Fills a `Plan` by reading it off real source, the next minimal step after `synthesize(_:)` itself: scoped
    /// to the one shape this round's evidence has (`@Model` + a sibling `Store`-like type with a constructor-style
    /// creation method and one or more mutation methods taking the model as a parameter), not a general-purpose
    /// Swift analyzer. Returns `nil` rather than guess when any required part is missing — a `Plan` that is wrong
    /// in a way nobody checked would generate a test nobody can trust, the opposite of the point.
    public static func plan(testModule: String, modelSource text: String) -> Plan? {
        plans(testModule: testModule, modelSource: text).first
    }

    /// Every `@Model` type this source declares, each with its own independently-resolved `Plan` (2026-12-26, 監督
    /// instruction「複数@Model型がある場合の扱い」: cover every model, not just the first one found). A model whose
    /// shape does not match — no sibling store with a matching creation/read/mutation method — is simply left out;
    /// one unresolvable model never blocks the others, and none of this changes what a single-model source
    /// resolves to (`plan(testModule:modelSource:)` above is unchanged: still the first element of this list).
    public static func plans(testModule: String, modelSource text: String) -> [Plan] {
        let source = SwiftOutline(path: "", text: text)
        let models = source.ranges(#"@Model\s+final class\s+(\w+)"#)
        let modelTypes = Set(models.map { source.code.substring(with: $0.range(at: 1)) })
        return models.compactMap { model -> Plan? in
            let modelType = source.code.substring(with: model.range(at: 1))
            guard let modelBody = source.block(at: source.ranges(#"\{"#, in: model.range.upperBound..<source.count).first?.range.location ?? -1)
            else { return nil }
            // Stored, simple (non-computed) properties of each supported type: `var NAME: TYPE` with no `{` right
            // after on the same declaration — a computed property's body starts there instead. The identifying
            // property stays String-only (used to look a record back up by equality right after creation; nothing
            // asked to broaden that), but a *mutated* property can be String or Date (see `PropertyKind`).
            let stringProperties = source.ranges(#"\bvar\s+(\w+)\s*:\s*String\b(?!\s*\{)"#, in: modelBody).map { source.code.substring(with: $0.range(at: 1)) }
            guard let identifyingProperty = stringProperties.first(where: { $0 == "name" }) ?? stringProperties.first else { return nil }
            let mutableProperties: [(property: String, kind: PropertyKind)] = PropertyKind.allCases.flatMap { kind in
                source.ranges(#"\bvar\s+(\w+)\s*:\s*"# + kind.typePattern + #"\b(?!\s*\{)"#, in: modelBody)
                    .map { (source.code.substring(with: $0.range(at: 1)), kind) }
            }
            return Self.plan(testModule: testModule, modelType: modelType, modelTypes: modelTypes,
                             mutableProperties: mutableProperties, identifyingProperty: identifyingProperty, source: source)
        }
    }

    /// One model's own plan: tries every non-model `final class` in the source as a candidate store, in order, and
    /// takes the first one that actually has a `var X: [modelType]` read property — so two models that share one
    /// store, or two models that each have their own separate store, both resolve correctly; a store that belongs
    /// to a *different* model (no matching read property) is simply skipped, not mistaken for this model's own.
    private static func plan(
        testModule: String, modelType: String, modelTypes: Set<String>,
        mutableProperties: [(property: String, kind: PropertyKind)], identifyingProperty: String, source: SwiftOutline
    ) -> Plan? {
        for store in source.ranges(#"\bfinal class\s+(\w+)\b(?!\s*:\s*\w*Decodable)"#) {
            let storeType = source.code.substring(with: store.range(at: 1))
            guard !modelTypes.contains(storeType),
                  let storeBody = source.block(at: source.ranges(#"\{"#, in: store.range.upperBound..<source.count).first?.range.location ?? -1),
                  let readProperty = source.ranges(#"\bvar\s+(\w+)\s*:\s*\[\s*"# + modelType + #"\s*\]"#, in: storeBody).first
            else { continue }
            let readPropertyName = source.code.substring(with: readProperty.range(at: 1))

            // A creation method: none of its own parameters is the model type, and its body constructs one locally.
            var creationMethod: (name: String, arguments: [(label: String, value: String)])?
            var mutations: [Mutation] = []
            // Properties already claimed by an earlier mutation method, in source order (2026-12-26, 監督
            // instruction「複数の変更メソッドが同じプロパティを変更する場合」): generating one `Mutation` per
            // *method* without this guard produces two `let originalFirst<Property> = …` declarations for the
            // same name — a genuine Swift redeclaration error — confirmed directly by probing the unguarded
            // extraction against a hand-built two-method fixture before this guard existed (`RESULTS.md`第21節).
            // No real evidence project has two different methods assigning the same property (a systematic scan
            // of all 68 found none), so this fails closed the same way an unsupported `PropertyKind` does: the
            // first method found keeps testing that property (consistent with how `identifyingProperty` and
            // `creationMethod` already pick "the first one"); any later method for the *same* property is simply
            // left out of `mutations` — not guessed at, not merged, not silently miscompiled.
            var claimedProperties: Set<String> = []
            for found in source.ranges(#"\bfunc\s+(\w+)\s*\(([^)]*)\)[^{}]*\{"#, in: storeBody) {
                guard let body = source.block(at: found.range.upperBound - 1) else { continue }
                let name = source.code.substring(with: found.range(at: 1))
                let parameterList = source.code.substring(with: found.range(at: 2))
                let parameters = Self.parameterNames(parameterList)
                // A creation method's own parameters never include the model type itself (that is what marks a
                // mutation method below instead); its body constructs one locally.
                if creationMethod == nil, !parameterList.contains(": \(modelType)"),
                   source.matches(#"\b\w+\s*=\s*"# + modelType + #"\s*\("#, in: body) {
                    let arguments = parameterList.split(separator: ",").compactMap { part -> (label: String, value: String)? in
                        let label = part.split(separator: ":").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                        guard !label.isEmpty else { return nil }
                        return (label, part.lowercased().contains("string") ? "\"x\"" : "1")
                    }
                    creationMethod = (name, arguments)
                    continue
                }
                // A mutation method: one parameter is the model type, and the body assigns one of its String or
                // Date properties — the same parameter-finding `PerCallContextMutateCheck`/`PerCallContextDeleteCheck`
                // already do, reused here for a constructive purpose instead of flagging a defect. A property of
                // any other type is simply never a candidate here (fail-closed per `PropertyKind`, see its own
                // doc comment) — a mutation method whose only assignment is to such a property matches nothing
                // below and is skipped entirely, without affecting any other mutation method this model has.
                guard let recordParameter = parameters.first(where: { parameterList.contains("\($0): \(modelType)") }) else { continue }
                guard let assignment = mutableProperties.first(where: {
                    $0.property != identifyingProperty && !claimedProperties.contains($0.property)
                        && source.matches(#"\b"# + recordParameter + #"\."# + $0.property + #"\s*=(?!=)"#, in: body)
                })
                else { continue }
                claimedProperties.insert(assignment.property)
                // Does this method actually take the new value as a parameter (`updateNote(plant:, note:)`), or
                // does it always compute its own (`water(plant:)`'s own `plant.lastWatered = Date()`, no `Date`
                // parameter at all)? Only the first shape can be driven to a chosen literal.
                let hasValueParameter = parameters.contains(assignment.property) && parameterList.contains("\(assignment.property):")
                mutations.append(Mutation(
                    method: name, recordLabel: recordParameter, property: assignment.property,
                    newValue: hasValueParameter ? assignment.kind.newValueLiteral : nil
                ))
            }
            guard let creationMethod, !mutations.isEmpty else { continue }
            return Plan(testModule: testModule, modelType: modelType, storeType: storeType, creationMethod: creationMethod.name,
                        firstRecordArguments: creationMethod.arguments.map { $0.label == identifyingProperty ? ($0.label, "\"A\"") : $0 },
                        secondRecordArguments: creationMethod.arguments.map { $0.label == identifyingProperty ? ($0.label, "\"B\"") : $0 },
                        identifyingProperty: identifyingProperty, firstRecordIdentity: "\"A\"", secondRecordIdentity: "\"B\"",
                        readProperty: readPropertyName, mutations: mutations)
        }
        return nil
    }

    /// The internal name of each parameter (the one used in the body): the last identifier before `:`, so both
    /// `plant: Plant` and `for plant: Plant` resolve to `plant`.
    private static func parameterNames(_ text: String) -> Set<String> {
        let source = SwiftOutline(path: "", text: text)
        return Set(source.ranges(#"(\w+)\s*:"#).map { source.code.substring(with: $0.range(at: 1)) })
    }

    /// The one piece of wiring between this generator and a real project's own build+test execution: writes the
    /// synthesized source into the project's Tests folder. Nothing else is new — a `PBXFileSystemSynchronizedRootGroup`
    /// project (the default Local Factory template, `AppleAppProjectTemplate.swift`) builds whatever lands in that
    /// folder with no `.pbxproj` edit, and the existing, already-production `XcodeProjectValidationService` (wired
    /// into `FileChangeAutopilot` via `LocalProjectValidationService`/`RecordedProjectValidationService`) already
    /// builds the project and runs its test target on a Simulator whenever one exists — this function is what was
    /// missing in between: turning the extracted `Plan` into a file that execution path will actually pick up.
    /// Returns `false` (and writes nothing) rather than guess when `plan(testModule:modelSource:)` itself can't.
    @discardableResult
    public static func install(
        modelSource: String, testModule: String, testsFolder: URL, fileName: String = "GeneratedRoundTripTests.swift"
    ) throws -> Bool {
        guard let plan = plan(testModule: testModule, modelSource: modelSource) else { return false }
        try FileManager.default.createDirectory(at: testsFolder, withIntermediateDirectories: true)
        try synthesize(plan).write(to: testsFolder.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
        return true
    }

    /// The marker this generator's own output always carries (`synthesize(_:)`'s own header comment) — a file at
    /// `fileName` that lacks it is someone else's, not an earlier run of this generator, and must never be touched.
    private static let marker = "Generated by SwiftDataRoundTripTestSynthesizer"

    /// `install(...)`, guarded for real pipeline use (2026-12-26, 監督 instruction "起点配線"): never overwrites a
    /// real, user-authored file that happens to share `fileName`, and never writes a test whose own function name
    /// already exists in another file in the same folder — Swift would refuse to build two `@Test func` with the
    /// same name in the same module, which would turn "add a behavioral test" into "break the existing Tests
    /// target" for whatever the user had there already. Both guards fail closed: on any doubt, nothing is written.
    @discardableResult
    public static func installIfSafe(
        modelSource: String, testModule: String, testsFolder: URL, fileName: String = "GeneratedRoundTripTests.swift"
    ) throws -> Bool {
        guard let plan = plan(testModule: testModule, modelSource: modelSource) else { return false }
        return try installIfSafe(plan, testsFolder: testsFolder, fileName: fileName)
    }

    /// `installIfSafe`, for every `@Model` type the source declares (2026-12-26, 監督 instruction「複数@Model型が
    /// ある場合の扱い」): one file per model (`Generated\(modelType)RoundTripTests.swift`), so two models never
    /// collide on either a file name or (via `synthesize(_:)`'s own per-model function name) a function name. A
    /// model this round's extraction can't resolve is left out, not guessed at — returns the model types it did
    /// install, which may be fewer than the source's own `@Model` count.
    @discardableResult
    public static func installAllIfSafe(modelSource: String, testModule: String, testsFolder: URL) throws -> [String] {
        try plans(testModule: testModule, modelSource: modelSource).compactMap { plan in
            try installIfSafe(plan, testsFolder: testsFolder, fileName: "Generated\(plan.modelType)RoundTripTests.swift")
                ? plan.modelType : nil
        }
    }

    private static func installIfSafe(_ plan: Plan, testsFolder: URL, fileName: String) throws -> Bool {
        let text = synthesize(plan)
        let destination = testsFolder.appendingPathComponent(fileName)
        if let existing = try? String(contentsOf: destination, encoding: .utf8), !existing.contains(marker) {
            return false
        }
        guard let functionName = SwiftOutline(path: "", text: text).ranges(#"@Test\s+func\s+(\w+)"#).first
            .map({ found in let source = SwiftOutline(path: "", text: text); return source.code.substring(with: found.range(at: 1)) })
        else { return false }
        if let files = try? FileManager.default.contentsOfDirectory(at: testsFolder, includingPropertiesForKeys: nil) {
            for file in files where file.lastPathComponent != fileName && file.pathExtension == "swift" {
                guard let other = try? String(contentsOf: file, encoding: .utf8) else { continue }
                if SwiftOutline(path: "", text: other).matches(#"\bfunc\s+"# + functionName + #"\s*\("#) { return false }
            }
        }
        try FileManager.default.createDirectory(at: testsFolder, withIntermediateDirectories: true)
        try text.write(to: destination, atomically: true, encoding: .utf8)
        return true
    }
}
