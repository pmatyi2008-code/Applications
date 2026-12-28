import SwiftUI

struct ReadingParagraph: Identifiable {
    let rows: [[String]]
    var id: String { rows[0][0] }

    static func make(_ verses: [[String]], target: String?, interlinear: Bool, starts: Set<String> = []) -> [Self] {
        guard !verses.isEmpty else { return [] }
        if interlinear { return verses.map { Self(rows: [$0]) } }
        var groups: [Self] = []
        var rows: [[String]] = []
        for row in verses {
            if !rows.isEmpty && (starts.contains(row[0]) || row[0] == target || rows.last?[0] == target) {
                groups.append(Self(rows:rows))
                rows.removeAll(keepingCapacity:true)
            }
            rows.append(row)
        }
        if !rows.isEmpty { groups.append(Self(rows:rows)) }
        return groups
    }
}

struct ParagraphText: View {
    let paragraph: ReadingParagraph
    let large: Bool
    let highlighted: String?
    let inspect: (String, String?, String?) -> Void

    var igeMarks: [String: [IgeCard.Mark]] = [:]
    var marks: [String:[Ink]] = [:]
    var terms: [String] = []
    var accents = false
    var annotate: ((String) -> Void)?
    var body: some View {
        var text = AttributedString()
        var targets: [(String, String?, String?)] = []
        for row in paragraph.rows {
            let verse = row[0]
            if !targets.isEmpty { text += AttributedString(" ") }
            var number = AttributedString(verse)
            number.font = .caption2.bold()
            number.baselineOffset = 5
            number.foregroundColor = .secondary
            number.link = URL(string: "biblia-read://item/\(targets.count)")
            targets.append((verse, nil, nil))
            text += number + AttributedString("\u{202F}")
            let body = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
            var wordIndex = 0
            var previousWhitespace = false
            for part in body.matches(of: /[\p{L}\p{M}]+|\s+|[^\s\p{L}\p{M}]+/) {
                let word = String(part.output)
                if previousWhitespace && word.first?.isWhitespace == false { wordIndex += 1 }
                previousWhitespace = word.first?.isWhitespace == true
                var run = AttributedString(word)
                if word.first?.isLetter == true {
                    run.link = URL(string: "biblia-read://item/\(targets.count)")
                    let offset = part.range.lowerBound.utf16Offset(in: body)
                    let mark = igeMarks[verse]?.first { NSLocationInRange(offset, $0.range) }
                    targets.append((verse, word, mark?.cardID))
                }
                if verse == highlighted { run.backgroundColor = .yellow.opacity(0.28) }
                if !word.allSatisfy({ $0.isWhitespace }) {
                    for mark in marks[verse] ?? [] where (mark.start...mark.end).contains(wordIndex) {
                        if let tint = mark.tint { run.backgroundColor = tint.opacity(0.35) }
                        if mark.underline { run.underlineStyle = .single }
                    }
                    if !terms.isEmpty, let term = Concordance.terms(word, accents: accents).first, terms.contains(term) { run.backgroundColor = .orange.opacity(0.55) }
                }
                text += run
            }
        }
        let actions = targets
        return Text(text).font(.system(large ? .title2 : .title3, design: .serif))
            .lineSpacing(4).tint(.primary)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "biblia-read", let i = Int(url.lastPathComponent), actions.indices.contains(i) else { return .discarded }
                inspect(actions[i].0, actions[i].1, actions[i].2)
                return .handled
            })
            .contextMenu {
                if let annotate {
                    Menu("Annotate verse") {
                        ForEach(paragraph.rows, id: \.self) { row in Button("\(row[0]). vers") { annotate(row[0]) } }
                    }
                }
                Menu("Copy verse") {
                    ForEach(paragraph.rows, id: \.self) { row in
                        Button("\(row[0]). vers") { UIPasteboard.general.string = row[1] }
                    }
                }
            }
    }
}
