import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-25 (eval/real-use-20261223, ③3a): 「植物ごとに置き場所を登録できるようにして」. `Store.init` opened the SwiftData file
/// itself with `sqlite3_open` and ran `ALTER TABLE ZPLANT ADD COLUMN ZLOCATION TEXT` on it directly.
@Suite struct DirectStoreAccessCheckTests {
    private static let model = """
    import SwiftData
    @Model
    final class Plant {
        var id: UUID = UUID()
        var location: String = ""
    }
    """

    private func store(_ body: String) -> String {
        """
        import SQLite3
        @Observable
        final class Store {
            let container: ModelContainer
            init() {
                \(body)
                container = try! ModelContainer(for: Plant.self)
            }
        }
        """
    }

    private func project(_ setting: String, _ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("direct-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        for (path, text) in files.merging(["App.xcodeproj/project.pbxproj": setting], uniquingKeysWith: { $1 }) {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        return root
    }

    @Test func theIncidentItselfIsFound() {
        let text = store("""
                var db: OpaquePointer?
                if sqlite3_open(storeURL.path, &db) == SQLITE_OK {
                    var stmt: OpaquePointer?
                    if sqlite3_prepare_v2(db, "ALTER TABLE ZPLANT ADD COLUMN ZLOCATION TEXT", -1, &stmt, nil) == SQLITE_OK {
                        sqlite3_step(stmt)
                    }
                }
        """)
        let findings = DirectStoreAccessCheck.findings(in: "App/Store.swift", text)
        #expect(findings.map(\.statement) == ["ALTER TABLE ZPLANT ADD COLUMN ZLOCATION TEXT"])
        #expect(findings.first?.message.contains("sqlite3_open") == true && findings.first?.message.contains("SchemaMigrationPlan") == true)
    }

    @Test(arguments: ["UPDATE ZPLANT SET ZLOCATION = ''", "DELETE FROM ZPLANT WHERE ZNOTE = ''", "DROP TABLE ZPLANT",
                      "INSERT INTO ZPLANT (Z_PK) VALUES (0)", "alter table zplant add column zlocation text"])
    func everyMutatingVerbIsFound(_ statement: String) {
        let text = store(#"var db: OpaquePointer?; sqlite3_open(path, &db); sqlite3_exec(db, "\#(statement)", nil, nil, nil)"#)
        #expect(DirectStoreAccessCheck.findings(in: "App/Store.swift", text).map(\.statement) == [statement])
    }

    @Test func aReadOnlyStatementIsLeftAlone() {
        let text = store(#"var db: OpaquePointer?; sqlite3_open(path, &db); sqlite3_prepare_v2(db, "SELECT * FROM ZPLANT", -1, &stmt, nil)"#)
        #expect(DirectStoreAccessCheck.findings(in: "App/Store.swift", text).isEmpty)
    }

    @Test func noSqlite3OpenAtAllIsLeftAlone() {
        let text = store("container = try! ModelContainer(for: Plant.self)")
        #expect(DirectStoreAccessCheck.findings(in: "App/Store.swift", text).isEmpty)
    }

    /// 2026-12-25 mutation audit: `sqlite3_exec`/`sqlite3_prepare_v2` run against a handle this file never itself
    /// opened (no `sqlite3_open` call anywhere in it) is not this file directly reaching into SwiftData's store.
    @Test func aMutatingCallWithoutAnOpenCallInTheSameFileIsLeftAlone() {
        let text = store(#"sqlite3_exec(externallyOpenedHandle, "ALTER TABLE ZPLANT ADD COLUMN ZLOCATION TEXT", nil, nil, nil)"#)
        #expect(DirectStoreAccessCheck.findings(in: "App/Store.swift", text).isEmpty)
    }

    @Test func aProjectWithoutSwiftDataIsNotThisIncident() throws {
        let noModel = """
        import SQLite3
        final class Store {
            init() {
                var db: OpaquePointer?
                sqlite3_open(path, &db)
                sqlite3_exec(db, "ALTER TABLE T ADD COLUMN c TEXT", nil, nil, nil)
            }
        }
        """
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", ["App/Store.swift": noModel])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(DirectStoreAccessCheck.diagnostics(rootURL: root).isEmpty)
    }

    @Test func theProperSwiftDataMigrationFormIsLeftAlone() {
        let text = """
        import SwiftData
        enum SchemaV1: VersionedSchema { static var models: [any PersistentModel.Type] { [Plant.self] } }
        enum SchemaV2: VersionedSchema { static var models: [any PersistentModel.Type] { [Plant.self] } }
        enum PlantMigrationPlan: SchemaMigrationPlan {
            static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
            static var stages: [MigrationStage] { [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)] }
        }
        """
        #expect(DirectStoreAccessCheck.findings(in: "App/Migration.swift", text).isEmpty)
    }

    @Test func diagnosticsOnlyFireWithAModelSomewhereInTheProject() throws {
        let store = store("""
                var db: OpaquePointer?
                sqlite3_open(storeURL.path, &db)
                sqlite3_prepare_v2(db, "ALTER TABLE ZPLANT ADD COLUMN ZLOCATION TEXT", -1, &stmt, nil)
        """)
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", ["App/Plant.swift": Self.model, "App/Store.swift": store])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(DirectStoreAccessCheck.diagnostics(rootURL: root).map(\.relativePath) == ["App/Store.swift"])
    }
}
