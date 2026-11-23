import * as Vitest from "vite-plus/test";
import * as Ask from "../../src/plugins/sketcher/ask.ts";

const request = (overrides: Partial<Ask.Request> = {}): Ask.Request => ({
  prompt: "a plot of this curve",
  png: "iVBOR",
  context: "iVBOR",
  size: { w: 480, h: 300 },
  cells: [
    { name: "setup", code: "import numpy as np", defs: ["np"], refs: [] },
    {
      name: "amp",
      code: "amp = mo.ui.slider(0, 10)\namp",
      defs: ["amp"],
      refs: ["mo"],
    },
  ],
  variables: [{ name: "amp", type: "UISlider", preview: "3" }],
  target: null,
  selected: [],
  arrows: [],
  ...overrides,
});

/** `claude -p` stream-json output carrying `answer` as structured output. */
const reply = (answer: object) => ({
  stdout: `{"type":"system"}\n${JSON.stringify({ type: "result", is_error: false, result: "", structured_output: answer })}\n`,
  stderr: "",
  status: 0,
});

const answer = (code: string, defines: string[] = []) => ({
  action: "create",
  name: "Curve Plot!",
  title: "Curve",
  code,
  defines,
});

Vitest.test("the request tells Claude the globals, the target and the size", () => {
  const text = Ask.describe(
    request({ target: { name: "amp", code: "amp = 1", defs: ["amp"], refs: [] } }),
  );
  Vitest.expect(text).toContain("Request: a plot of this curve");
  Vitest.expect(text).toContain("Mode: edit the cell `amp`");
  Vitest.expect(text).toContain("about 480×300 px");
  // The target's own names aren't off limits when editing it.
  Vitest.expect(text).toMatch(/Globals \(.*\): np\n/);
  Vitest.expect(text).toContain("- amp: UISlider = 3");
});

Vitest.test("with nothing typed, Claude is told to read the sketch", () => {
  Vitest.expect(Ask.describe(request({ prompt: "  " }))).toContain(
    "Request: (none: work out from the picture alone what this sketch should become)",
  );
  Vitest.expect(
    Ask.describe(
      request({
        prompt: "",
        target: { name: "amp", code: "amp = 1", defs: ["amp"], refs: [] },
      }),
    ),
  ).toContain(
    "Request: (none: notes on the card, and arrows into it from other cells, say what to change)",
  );
});

Vitest.test(
  "answers are checked against the cells as they are when they arrive",
  async () => {
    const answers = [
      answer("text_input = mo.ui.text()\ntext_input", ["text_input"]),
      answer("name_input = mo.ui.text()\nname_input", ["name_input"]),
    ];
    const texts: string[] = [];
    // Another ask added a cell defining `text_input` while Claude worked on this one.
    const later = [
      ...request().cells,
      {
        name: "text_input",
        code: "text_input = mo.ui.text()",
        defs: ["text_input"],
        refs: [],
      },
    ];
    const result = await Ask.run(
      request(),
      async ({ text }) => {
        texts.push(text);
        return reply(answers.shift()!);
      },
      new AbortController().signal,
      () => later,
    );
    Vitest.expect(result.defines).toEqual(["name_input"]);
    Vitest.expect(texts[1]).toContain("`text_input`, which other cells already define");
    Vitest.expect(texts[1]).toContain("### text_input");
  },
);

Vitest.test(
  "an answer may rewrite the cells an arrow from the selection points at",
  async () => {
    const result = await Ask.run(
      request(),
      async () =>
        reply({
          ...answer('color = mo.ui.text("#f00")\ncolor', ["color"]),
          updates: [{ name: "amp", code: "amp = mo.ui.slider(0, 10)\namp" }],
        }),
      new AbortController().signal,
    );
    Vitest.expect(result.updates).toEqual([
      { name: "amp", code: "amp = mo.ui.slider(0, 10)\namp" },
    ]);
  },
);

Vitest.test(
  "an arrow from the selection into a cell means that cell must be rewired",
  async () => {
    const texts: string[] = [];
    const answers = [
      answer('color = mo.ui.text("#f00")\ncolor', ["color"]),
      {
        ...answer('color = mo.ui.text("#f00")\ncolor', ["color"]),
        updates: [{ name: "amp", code: "amp = mo.ui.slider(0, 10)\namp" }],
      },
    ];
    const result = await Ask.run(
      request({ arrows: [{ from: null, to: "amp" }] }),
      async ({ text }) => {
        texts.push(text);
        return reply(answers.shift()!);
      },
      new AbortController().signal,
    );
    Vitest.expect(texts[0]).toContain(
      "Arrows drawn on the board: from the selection into cell `amp`.",
    );
    Vitest.expect(texts[1]).toContain("An arrow points from the selection into `amp`");
    Vitest.expect(result.updates?.map((u) => u.name)).toEqual(["amp"]);
  },
);

Vitest.test("suggested names become cell names", () => {
  Vitest.expect(Ask.cellName("Curve Plot!")).toBe("curve_plot");
  Vitest.expect(Ask.cellName("3d view")).toBe("cell_3d_view");
  Vitest.expect(Ask.cellName("class")).toBe("cell");
  Vitest.expect(Ask.cellName("sketcher_board")).toBe("cell");
});

Vitest.test("an answer that redefines a global gets one more try", async () => {
  const texts: string[] = [];
  const answers = [answer("np = 1\nnp", ["np"]), answer("_y = np.sin(1)\n_y")];
  const result = await Ask.run(
    request(),
    async (body) => {
      texts.push(body.text);
      return reply(answers[texts.length - 1]);
    },
    new AbortController().signal,
  );
  Vitest.expect(result.code).toBe("_y = np.sin(1)\n_y");
  Vitest.expect(texts).toHaveLength(2);
  Vitest.expect(texts[1]).toContain("`np`, which other cells already define");
});

Vitest.test("host errors and malformed answers explain themselves", async () => {
  const signal = new AbortController().signal;
  await Vitest.expect(
    Ask.run(request(), async () => ({ error: "not_found" }), signal),
  ).rejects.toThrow("Couldn't find Claude Code");
  await Vitest.expect(
    Ask.run(request(), async () => reply({ code: 1 }), signal),
  ).rejects.toThrow("wasn't a cell");
});
