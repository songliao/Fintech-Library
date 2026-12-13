import SwiftUI
import UIKit

/// 标题清理：PDF 文本与 AI 编目结果常把标题后的脚注角标（*、†、上标数字、[1] 等）
/// 一起当成标题正文，统一在这里剥掉。
enum TitleCleanup {
    private static let trailing = CharacterSet(charactersIn: ",;:、，；： ")

    static func clean(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "<\\s*sup\\b[^>]*>[\\s\\S]*?<\\s*/\\s*sup\\s*>", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<\\s*sub\\b[^>]*>[\\s\\S]*?<\\s*/\\s*sub\\s*>", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<\\s*/?\\s*(?:sup|sub)[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "[\\u{00A0}\\u{200B}\\u{FEFF}]", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let markers = [
            "\\s*[\\[(]\\d{1,2}[a-z]?[\\])]\\s*$",
            "\\s*[*†‡§¶※∗＊°•]+\\s*$",
            "\\s*[⁰¹²³⁴⁵⁶⁷⁸⁹ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ]+\\s*$",
        ]
        for _ in 0..<4 {
            var next = s.trimmingCharacters(in: trailing)
            for pattern in markers {
                next = next.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // PDF 文本常把上标角标拍平成紧跟标题的单个数字：Matrices1 → Matrices
            if next.count >= 12, next.contains(" "),
               let last = next.last, last.isNumber, last != "0",
               let prev = next.index(next.endIndex, offsetBy: -2, limitedBy: next.startIndex),
               next[prev].isLetter {
                next.removeLast()
            }
            next = next.trimmingCharacters(in: trailing)
            if next == s { break }
            s = next
        }
        return s.trimmingCharacters(in: trailing)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            sv.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
/// 并列项之间的分隔：中文「、」，英文「, 」
var localizedListSeparator: String { String(localized: "list.separator", defaultValue: ", ") }
