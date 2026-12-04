#!/usr/bin/env node
// The website's copy of the avatar frames (resources/shaders/frame.frag), so
// a frame looks the same in the app and on scancore.onl: the same GLSL with
// Qt's Vulkan-style header swapped for WebGL 1's.
//   node tools/frame-shader-web.cjs [out.ts]
// Default out: the website's lib folder in ../scancore.
const fs = require("fs");
const path = require("path");

const root = path.join(__dirname, "..");
const out = process.argv[2] || path.join(root, "..", "scancore", "artifacts", "comic-web", "src", "lib", "frame-shader.generated.ts");
let src = fs.readFileSync(path.join(root, "resources", "shaders", "frame.frag"), "utf8").replace(/\r\n/g, "\n");

const header = /#version 440[\s\S]*?layout\(std140, binding = 0\) uniform buf \{([\s\S]*?)\};\n/;
const m = header.exec(src);
if (!m) throw new Error("frame.frag's header is not the expected one");
const uniforms = m[1]
  .split(";")
  .map((line) => line.trim())
  .filter((line) => line && !line.startsWith("mat4 qt_Matrix"))
  .map((line) => `uniform ${line};`)
  .join("\n");
src = src.replace(header, `precision highp float;\nvarying vec2 qt_TexCoord0;\n${uniforms}\n`);
src = src.replace(/\bfragColor\s*=/g, "gl_FragColor =");
// Comments stay out of the bundle.
src = src
  .split("\n")
  .filter((line) => !line.trim().startsWith("//"))
  .join("\n")
  .replace(/\n{3,}/g, "\n\n");

const ts = `// Made by tools/frame-shader-web.cjs in the app's repository from its
// resources/shaders/frame.frag: change that and run the tool, not this.
export const FRAME_SHADER = ${JSON.stringify(src)};
`;
fs.writeFileSync(out, ts);
console.log("wrote", out);
