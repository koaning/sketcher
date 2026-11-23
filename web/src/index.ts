export {
  Sketcher, createSketcher, type SketcherOptions, type Appearance, type Tool, type AskRequest, type AskResult, type AskSideUpdate,
  type MountEmbed, type ConnectRequest, type ConnectResult, type EmbedOutput, type Wire,
} from "./canvas/sketcher";
export { RecognizerError, explain, findResult, parseStructured, type ClaudeReply } from "./math/recognizer";
export * from "./core";
export { renderImage, renderPNG } from "./render/export";
