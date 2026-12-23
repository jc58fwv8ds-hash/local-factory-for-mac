import Foundation

/// Which outside package cannot be fetched, and from where, in words its reader can act on. 2026-12-24: the address of a package
/// was gone, nothing could be built, and all that was said was 「原因の種類をまだ安全に特定できません」.
public enum PackageTrouble {
    /// Nil when the project names no outside package.
    public static func reason(output: String, rootURL: URL) -> String? {
        let all = packages(under: rootURL)
        let named = all.filter { output.localizedCaseInsensitiveContains("repositories/\($0.name)-") || output.localizedCaseInsensitiveContains($0.address) }
        let suspects = named.isEmpty ? all : named
        guard !suspects.isEmpty else { return nil }
        return "外部パッケージ" + suspects.map { "「\($0.name)」(\($0.address))" }.joined(separator: "、")
            + (suspects.count > 1 && named.isEmpty ? "のどれか" : "") + "を取ってこられないので、ビルドを始められません。"
            + "この Mac の通信がつながっているか、配布元のアドレスが今もあるかを確かめてください。"
    }

    /// A request about the packages themselves is what may put them right.
    public static func isSubject(of request: String, rootURL: URL) -> Bool {
        request.range(of: #"(?i)パッケージ|ライブラリ|依存|package"#, options: .regularExpression) != nil
            || packages(under: rootURL).contains { request.localizedCaseInsensitiveContains($0.name) }
    }

    /// The packages a project fetches: its name is the last part of its address, as Xcode names its folder.
    static func packages(under root: URL) -> [(name: String, address: String)] {
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let files = entries.filter { $0.pathExtension == "xcodeproj" }.map { $0.appendingPathComponent("project.pbxproj") } + [root.appendingPathComponent("Package.swift")]
        let addresses = files.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap {
            TypeCheckTimeoutHints.matches(#"(?:repositoryURL\s*=\s*|\.package\s*\([^()]*url\s*:\s*)"([^"]+)""#, in: $0)
        }
        return Set(addresses).sorted().map { address in
            let last = address.split(whereSeparator: { "/:".contains($0) }).last.map(String.init) ?? address
            return (last.hasSuffix(".git") ? String(last.dropLast(4)) : last, address)
        }
    }
}
