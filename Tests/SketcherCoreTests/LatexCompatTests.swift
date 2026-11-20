import CoreGraphics
import Testing
@testable import SketcherCore

@Suite struct LatexCompatTests {
    /// Everyday LaTeX that plain SwiftMath rejects, all of which should typeset after normalizing.
    static let unsupportedUpstream = [
        #"\begin{aligned} x_1 \quad x_2 \\ y_1 \quad y_2 \end{aligned}"#,
        #"\begin{aligned} a = b \\ c = d \end{aligned}"#,
        #"\begin{align} a &= b \\ c &= d \end{align}"#,
        #"\begin{align*} a &= b \end{align*}"#,
        #"\begin{alignat}{2} a &= b \end{alignat}"#,
        #"\begin{gathered} a \\ b \end{gathered}"#,
        #"\begin{gather*} a \\ b \end{gather*}"#,
        #"\begin{array}{cc} a & b \\ c & d \end{array}"#,
        #"\dfrac{1}{2} + \tfrac{1}{3}"#,
        #"1, 2, \dots, n"#,
        #"\operatorname{sin} x + \operatorname*{argmax}_x f"#,
        #"\big( x \Big) \bigl[ y \bigr]"#,
        #"\boxed{x = 1}"#,
        #"\underbrace{a + b}_{n}"#,
        #"\cancel{x}"#,
        #"\overrightarrow{AB}"#,
        #"\lVert x \rVert + \lvert y \rvert"#,
        #"\iint f \, dA"#,
        #"\overset{\text{def}}{=}"#,
        #"\underset{x}{\max}"#,
        #"\stackrel{?}{=}"#,
        #"A \xrightarrow{f} B"#,
        #"a \not= b, x \not\in S"#,
        #"\therefore x = 2"#,
        #"\hspace{1em} x \phantom{y}"#,
        #"\mbox{if } x"#,
        #"\boldsymbol{v}"#,
        #"a \equiv b \pmod{n}"#,
        #"a \bmod b"#,
        #"\sum_{\substack{i < n \\ j < m}} a_{ij}"#,
        #"x \coloneqq 2"#,
    ]

    @Test(arguments: unsupportedUpstream)
    func typesetsAfterNormalizing(_ latex: String) {
        #expect(MathRenderer.isValid(latex), "normalized: \(LatexCompat.normalize(latex))")
    }

    @Test func leavesSupportedLatexAlone() {
        for latex in [#"\frac{a}{b} + x^2"#, #"\begin{aligned} a &= b \\ c &= d \end{aligned}"#,
                      #"\int_0^1 x^2 \, dx"#, #"\ldots"#, #"x \\ \dots"#] {
            if latex == #"x \\ \dots"# {
                #expect(LatexCompat.normalize(latex) == #"x \\ \ldots"#)
            } else {
                #expect(LatexCompat.normalize(latex) == latex)
            }
        }
    }

    @Test func onlyWholeCommandNamesAreRewritten() {
        #expect(LatexCompat.normalize(#"\dotsc"#) == #"\ldots"#)
        #expect(LatexCompat.normalize(#"\bigcup_i A_i"#) == #"\bigcup_i A_i"#)
        #expect(LatexCompat.normalize(#"\operatorname{tr}A"#) == #"\mathrm{tr}A"#)
    }

    @Test func fallbackFitStaysInsideTheInk() {
        let ink = CGRect(x: 0, y: 0, width: 300, height: 60)
        let (fontSize, frame) = MathRenderer.fit(latex: #"\frac{"#, to: ink)
        #expect(fontSize <= 28)
        #expect(frame.height <= ink.height + 1)
    }
}
