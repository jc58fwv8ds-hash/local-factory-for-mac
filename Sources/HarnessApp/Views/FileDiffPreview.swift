import HarnessCore
import SwiftUI

struct FileDiffPreview: View {
    let proposal: FileChangeProposal

    var body: some View {
        VStack(spacing: 0) {
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(proposal.diffLines.enumerated()), id: \.offset) { _, line in
                        FileDiffRow(line: line)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.topLeading)
        }
        .overlay(Rectangle().stroke(FactoryDesign.glassLineStrong))
    }
}

private struct FileDiffRow: View {
    let line: FileDiffLine

    var body: some View {
        HStack(spacing: 0) {
            lineNumber(line.oldLineNumber)
            lineNumber(line.newLineNumber)
            Text(prefix)
                .frame(width: 22)
            Text(line.text.isEmpty ? " " : line.text)
                .strikethrough(line.kind == .removal)
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 12)
        }
        .font(.system(size: 11, design: .monospaced))
        .frame(minHeight: 20)
        .foregroundStyle(textColor)
        .background(line.kind == .addition ? FactoryDesign.glassLineMedium : .clear)
    }

    private func lineNumber(_ value: Int?) -> some View {
        Text(value.map(String.init) ?? "")
            .foregroundStyle(FactoryDesign.muted)
            .frame(width: 44, alignment: .trailing)
            .padding(.trailing, 8)
    }

    private var prefix: String {
        switch line.kind {
        case .context: " "
        case .removal: "−"
        case .addition: "+"
        }
    }

    /// No colour: what comes in is white on a light ground, what goes out is struck and dim.
    private var textColor: Color {
        switch line.kind {
        case .context: FactoryDesign.caption
        case .removal: FactoryDesign.quiet
        case .addition: .white
        }
    }
}
