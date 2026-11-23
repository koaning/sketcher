export {
  Sketcher, createSketcher, type SketcherOptions, type Appearance, type Tool, type AskRequest, type AskResult, type MountEmbed,
} from "./canvas/sketcher";
export { RecognizerError, explain, findResult, parseStructured, type ClaudeReply } from "./math/recognizer";
export * from "./core";
export { renderImage, renderPNG } from "./render/export";
