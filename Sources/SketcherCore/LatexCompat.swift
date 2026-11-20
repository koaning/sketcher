import Foundation

/// Rewrites everyday LaTeX into the subset SwiftMath (iosMath) can typeset.
///
/// Applied only when typesetting: the stored LaTeX stays as written, so "Copy LaTeX"
/// still gives standard LaTeX for real documents.
public enum LatexCompat {
    public static func normalize(_ latex: String) -> String {
        var s = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        s = normalizeEnvironments(s)

        // Straight replacements of whole command names.
        let renames: [(String, String)] = [
            ("dfrac", "\\frac"), ("tfrac", "\\frac"), ("cfrac", "\\frac"),
            ("dbinom", "\\binom"), ("tbinom", "\\binom"),
            ("dots", "\\ldots"), ("dotsc", "\\ldots"), ("dotso", "\\ldots"), ("dotsb", "\\cdots"),
            ("dotsm", "\\cdots"), ("dotsi", "\\cdots"),
            ("lVert", "\\|"), ("rVert", "\\|"), ("lvert", "|"), ("rvert", "|"),
            ("lbrack", "["), ("rbrack", "]"),
            ("overrightarrow", "\\vec"), ("boldsymbol", "\\mathbf"), ("mbox", "\\text"),
            ("iint", "\\int\\int"), ("iiint", "\\int\\int\\int"),
            ("coloneqq", ":="), ("therefore", " ∴ "),
        ]
        for (from, to) in renames {
            s = replaceCommand(from, in: s) { _ in to }
        }
        s = s.replacingOccurrences(of: "\\not=", with: "\\neq").replacingOccurrences(of: "\\not\\in", with: "\\notin")

        // Delimiter sizing: SwiftMath sizes \left/\right itself, so just drop \big and co.
        for size in ["big", "Big", "bigg", "Bigg"] {
            for suffix in ["", "l", "r", "m"] {
                s = replaceCommand(size + suffix, in: s) { _ in "" }
            }
        }

        // Commands with arguments.
        s = replaceCommand("operatorname", in: s, arguments: 1, allowStar: true) { "\\mathrm{\($0[0])}" }
        s = replaceCommand("pmod", in: s, arguments: 1) { "\\;(\\mathrm{mod}\\ \($0[0]))" }
        s = replaceCommand("bmod", in: s) { _ in "\\;\\mathrm{mod}\\;" }
        s = replaceCommand("hspace", in: s, arguments: 1, allowStar: true) { _ in "\\quad" }
        s = replaceCommand("phantom", in: s, arguments: 1) { _ in "" }
        for wrapper in ["boxed", "cancel", "bcancel", "xcancel", "overbrace", "underbrace"] {
            s = replaceCommand(wrapper, in: s, arguments: 1) { "{\($0[0])}" }
        }
        s = replaceCommand("overset", in: s, arguments: 2) { "{\($0[1])}^{\($0[0])}" }
        s = replaceCommand("stackrel", in: s, arguments: 2) { "{\($0[1])}^{\($0[0])}" }
        s = replaceCommand("underset", in: s, arguments: 2) { "{\($0[1])}_{\($0[0])}" }
        s = replaceCommand("xrightarrow", in: s, arguments: 1) { "\\rightarrow^{\($0[0])}" }
        s = replaceCommand("xleftarrow", in: s, arguments: 1) { "\\leftarrow^{\($0[0])}" }
        s = replaceCommand("substack", in: s, arguments: 1) { "\\begin{matrix}\($0[0])\\end{matrix}" }
        return s
    }

    // MARK: Environments

    private static func normalizeEnvironments(_ input: String) -> String {
        var s = input
        let renames = [
            "align": "aligned", "align*": "aligned", "flalign": "aligned", "flalign*": "aligned",
            "alignat": "aligned", "alignat*": "aligned", "eqnarray": "aligned", "eqnarray*": "aligned",
            "gather*": "gather", "gathered": "gather", "multline": "gather", "multline*": "gather",
            "smallmatrix": "matrix",
        ]
        for (from, to) in renames {
            s = s.replacingOccurrences(of: "\\begin{\(from)}", with: "\\begin{\(to)}")
                .replacingOccurrences(of: "\\end{\(from)}", with: "\\end{\(to)}")
        }
        // `alignat` takes a column count; `array` takes a column spec.
        s = s.replacingOccurrences(of: #"\\begin\{aligned\}\s*\{\d+\}"#, with: "\\\\begin{aligned}", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\begin\{array\}\s*\{[^{}]*\}"#, with: "\\\\begin{matrix}", options: .regularExpression)
            .replacingOccurrences(of: "\\end{array}", with: "\\end{matrix}")

        // SwiftMath's aligned needs at least one `&`; without one it is just stacked lines.
        var result = ""
        var rest = Substring(s)
        while let open = rest.range(of: "\\begin{aligned}"),
              let close = rest.range(of: "\\end{aligned}", range: open.upperBound..<rest.endIndex) {
            result += rest[..<open.lowerBound]
            let body = rest[open.upperBound..<close.lowerBound]
            if containsAlignmentTab(body) {
                result += "\\begin{aligned}" + body + "\\end{aligned}"
            } else {
                result += "\\begin{gather}" + body + "\\end{gather}"
            }
            rest = rest[close.upperBound...]
        }
        result += rest
        return result
    }

    private static func containsAlignmentTab(_ s: Substring) -> Bool {
        var previous: Character = " "
        for c in s {
            if c == "&" && previous != "\\" { return true }
            previous = c
        }
        return false
    }

    // MARK: Command rewriting

    /// Replaces `\name` (not followed by a letter) and its brace arguments with `transform(arguments)`.
    /// A missing brace argument takes the next single token, like TeX does.
    static func replaceCommand(
        _ name: String, in s: String, arguments: Int = 0, allowStar: Bool = false,
        _ transform: ([String]) -> String
    ) -> String {
        let chars = Array(s)
        let needle = Array("\\" + name)
        var out = ""
        var i = 0
        while i < chars.count {
            guard chars[i] == "\\", i + needle.count <= chars.count, Array(chars[i..<(i + needle.count)]) == needle,
                  // `\dots` must not match `\dotsc`; names ending in a non-letter (`begin{x}`) can't overrun.
                  !(needle.last!.isLetter && i + needle.count < chars.count && chars[i + needle.count].isLetter),
                  i == 0 || chars[i - 1] != "\\" || (i >= 2 && chars[i - 2] == "\\")
            else {
                out.append(chars[i])
                i += 1
                continue
            }
            var j = i + needle.count
            if allowStar, j < chars.count, chars[j] == "*" { j += 1 }
            var args: [String] = []
            var ok = true
            for _ in 0..<arguments {
                while j < chars.count, chars[j] == " " { j += 1 }
                guard j < chars.count else { ok = false; break }
                if chars[j] == "{" {
                    var depth = 0
                    var k = j
                    while k < chars.count {
                        if chars[k] == "\\" { k += 2; continue }
                        if chars[k] == "{" { depth += 1 }
                        if chars[k] == "}" { depth -= 1; if depth == 0 { break } }
                        k += 1
                    }
                    guard k < chars.count else { ok = false; break }
                    args.append(String(chars[(j + 1)..<k]))
                    j = k + 1
                } else if chars[j] == "\\" {
                    var k = j + 1
                    while k < chars.count, chars[k].isLetter { k += 1 }
                    if k == j + 1 { k += 1 }
                    args.append(String(chars[j..<min(k, chars.count)]))
                    j = k
                } else {
                    args.append(String(chars[j]))
                    j += 1
                }
            }
            guard ok else {
                out.append(chars[i])
                i += 1
                continue
            }
            out += transform(args)
            i = j
        }
        return out
    }
}
