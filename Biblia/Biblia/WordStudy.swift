import SwiftUI

/// Keyword links for selected verses in the English reader.
let kjvLinks = [
    "Gen.1.1": ["beginning":"H7225G","created":"H1254A","god":"H0430G","heaven":"H8064G","earth":"H0776G"],
    "John.1.1": ["beginning":"G0746","word":"G3056","god":"G2316"],
    "John.3.16": ["loved":"G0025","god":"G2316","world":"G2889","son":"G5207","life":"G2222"]
]

func linkedWordCode(edition: String, verseKey: String, word: String) -> String? {
    guard edition == "KJV" else { return nil }
    return kjvLinks[verseKey]?[word.lowercased()]
}

struct SourceToken {
    let surface: String
    let code: String
    let roman: String
    let gloss: String
    let morph: String
    var grammar: String { Self.grammarLabels[morph] ?? morph }
    private static let grammarLabels: [String: String] = {
        guard let url = Bundle.main.url(forResource: "morphologyHU", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }()
    var localizedGloss: String? { Self.meanings[gloss] }
    private static let meanings: [String: String] = {
        guard let url = Bundle.main.url(forResource: "sourceGlosses", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let result = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return result
    }()
}

struct TokenDetails: View {
    let token: SourceToken
    let passage: Passage
    let verse: String
    var body: some View {
        List {
            Section(passage.title + "," + verse) {
                Text(token.surface).font(.largeTitle)
                Text(token.roman)
                if let meaning = token.localizedGloss { LabeledContent("Basic meaning", value: meaning) }
                LabeledContent("English meaning", value: token.gloss)
                LabeledContent("Morphology code", value: token.morph)
            }
        }.navigationTitle("Word form")
    }
}

private struct InterlinearLayout: Layout {
    private func arrange(width: CGFloat, subviews: Subviews) -> ([CGRect], CGSize) {
        var cells: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, usedWidth: CGFloat = 0
        for view in subviews {
            let natural = view.sizeThatFits(.unspecified)
            let size = view.sizeThatFits(ProposedViewSize(width: min(width, natural.width), height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + 8
                rowHeight = 0
            }
            cells.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            usedWidth = max(usedWidth, x + size.width)
            rowHeight = max(rowHeight, size.height)
            x += size.width + 10
        }
        return (cells, CGSize(width: width.isFinite ? width : usedWidth, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).1
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, rect) in zip(subviews, arrange(width: bounds.width, subviews: subviews).0) {
            view.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(rect.size))
        }
    }
}

struct SourceLine: View {
    let tokens: [SourceToken]
    let select: (SourceToken) -> Void
    var body: some View {
        InterlinearLayout {
            ForEach(tokens.indices, id: \.self) { index in
                let token = tokens[index]
                Button { select(token) } label: {
                    Text(token.surface).font(.body).foregroundStyle(.tint)
                        .padding(.vertical, 3).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.environment(\.layoutDirection, tokens.contains(where: { $0.code.hasPrefix("H") }) ? .rightToLeft : .leftToRight)
    }
}

