import { describe, expect, test } from "vitest";
import {
  type ClaudeReply, RecognizerError, cleanLatex, explain, parseOutput, parseStructured, recognizeLatex,
} from "../../src/math/recognizer";

const result = (fields: Record<string, unknown>) => JSON.stringify({ type: "result", is_error: false, ...fields });

describe("claude output parsing", () => {
  test("reads structured output from stream-json", () => {
    const output = [
      '{"type":"system","subtype":"init"}',
      '{"type":"assistant","message":{}}',
      result({ result: '{"latex":"x^2"}', structured_output: { latex: "\\int_0^1 x^2 \\, dx" } }),
      '{"type":"system","subtype":"session_state_changed","state":"idle"}',
    ].join("\n");
    expect(parseOutput(output)).toBe("\\int_0^1 x^2 \\, dx");
  });

  test("falls back to the text result", () => {
    expect(parseOutput(result({ result: '{"latex":"a+b"}' }))).toBe("a+b");
    expect(parseOutput(result({ result: "$$\\sqrt{2}$$" }))).toBe("\\sqrt{2}");
  });

  test("reports errors", () => {
    expect(() => parseOutput(result({ is_error: true, result: "Not logged in · Please run /login" }))).toThrow(RecognizerError);
    expect(explain(new RecognizerError("failed", "Not logged in · Please run /login"), "", 1).kind).toBe("notLoggedIn");
    const boom = explain(new RecognizerError("failed", ""), "boom", 2);
    expect([boom.kind, boom.message]).toEqual(["failed", "boom"]);
    expect(explain(new RecognizerError("failed", ""), "", 2).message).toBe("Claude exited with status 2.");
    expect(() => parseOutput(result({ structured_output: { latex: "  " } }))).toThrow(
      expect.objectContaining({ kind: "empty" }),
    );
    expect(() => parseOutput("garbage")).toThrow(RecognizerError);
  });

  test("cleans delimiters", () => {
    expect(cleanLatex("```latex\nx^2\n```")).toBe("x^2");
    expect(cleanLatex("\\[ a = b \\]")).toBe("a = b");
    expect(cleanLatex("$x$")).toBe("x");
    expect(cleanLatex("\\begin{equation}E=mc^2\\end{equation}")).toBe("E=mc^2");
    expect(cleanLatex("a^{2}")).toBe("a^{2}");
  });
});

describe("recognizeLatex", () => {
  const reply = (latex: string): ClaudeReply => ({ stdout: result({ structured_output: { latex } }), stderr: "", status: 0 });

  test("asks again once when the answer doesn't typeset", async () => {
    const notes: (string | null)[] = [];
    const answers = ["\\badcommand{x}", "x"];
    const latex = await recognizeLatex("png", async (r) => {
      notes.push(r.note);
      return reply(answers.shift()!);
    }, (l) => l === "x");
    expect(latex).toBe("x");
    expect(notes[0]).toBeNull();
    expect(notes[1]).toContain("\\badcommand{x}");
  });

  test("keeps the first answer if the retry fails", async () => {
    let calls = 0;
    const latex = await recognizeLatex("png", async () => (calls++ === 0 ? reply("\\bad") : { error: "timeout" }), () => false);
    expect(latex).toBe("\\bad");
  });

  test("host errors become readable", async () => {
    await expect(recognizeLatex("png", async () => ({ error: "not_found" }), () => true)).rejects.toMatchObject({ kind: "notFound" });
  });
});

describe("structured answers", () => {
  const result = (fields: Record<string, unknown>) =>
    `{"type":"system"}\n${JSON.stringify({ type: "result", is_error: false, ...fields })}\n`;

  test("prefers structured output, then JSON in the text result", () => {
    expect(parseStructured(result({ structured_output: { code: "x = 1" }, result: "{}" }))).toEqual({ code: "x = 1" });
    expect(parseStructured(result({ result: '{"code":"y"}' }))).toEqual({ code: "y" });
    expect(parseStructured(result({ result: '```json\n{"code":"z"}\n```' }))).toEqual({ code: "z" });
    expect(parseStructured(result({ result: "just words" }))).toBeNull();
  });

  test("errors surface as recognizer errors", () => {
    expect(() => parseStructured(result({ is_error: true, result: "boom" }))).toThrow("boom");
    expect(() => parseStructured("not json")).toThrow(RecognizerError);
  });
});
