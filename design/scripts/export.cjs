const fs = require("node:fs");
const path = require("node:path");
const { execFileSync } = require("node:child_process");
const { Resvg } = require("@resvg/resvg-js");
const {
  svg,
  at,
  black,
  sun,
  word,
  mono,
  prismDefs,
  prismIcon,
  prismMark,
} = require("../brand/artwork.cjs");
const boards = require("../brand/boards.cjs");
const out = path.resolve(__dirname, "../dist");
const sizes = [64, 128, 256, 512, 1024];
const faviconSizes = [16, 32, 48];
const fontFiles = [];
const avenir = "/System/Library/Fonts/Avenir Next.ttc";
if (fs.existsSync(avenir)) fontFiles.push(avenir);
if (process.platform === "darwin") {
  const font = execFileSync(
    "swift",
    [
      "-e",
      `
import Foundation
import CoreText
let font=CTFontCreateWithName("PingFangSC-Semibold" as CFString,24,nil)
print((CTFontCopyAttribute(font,kCTFontURLAttribute) as! URL).path)
`,
    ],
    { encoding: "utf8" },
  ).trim();
  fontFiles.push(font);
}
function emit(name, source, widths = []) {
  const base = path.join(out, name);
  fs.mkdirSync(path.dirname(base), { recursive: true });
  fs.writeFileSync(base + ".svg", source + "\n");
  for (const width of widths) {
    const font = {
      loadSystemFonts: name.startsWith("previews/") && !fontFiles.length,
      fontFiles,
    };
    const fitTo = width
      ? { mode: "width", value: width }
      : { mode: "original" };
    const data = new Resvg(source, { font, fitTo }).render().asPng();
    fs.writeFileSync(base + (width ? "-" + width : "") + ".png", data);
  }
}
const tile = (art) => svg(1024, 1024, prismDefs + art);
for (const edition of ["primary", "dark"]) {
  emit("icons/" + edition, tile(prismIcon(234, "normal", edition)), sizes);
  emit(
    "icons/" + edition + "-square",
    tile(prismIcon(0, "normal", edition)),
    [1024],
  );
}
emit("icons/favicon", tile(prismIcon(234, "small")), faviconSizes);
execFileSync(
  "magick",
  [...faviconSizes.map((n) => "favicon-" + n + ".png"), "favicon.ico"],
  { cwd: path.join(out, "icons") },
);
for (const mode of ["normal", "listen", "hint", "happy"]) {
  emit(
    "expressions/" + (mode === "normal" ? "curious" : mode),
    tile(prismMark(mode)),
    [1024],
  );
}
emit("logos/mono", svg(1024, 1024, mono), [1024]);
emit("logos/wordmark", svg(396, 165, at(4, 10, 1, word(black, sun))));
emit("logos/reverse", svg(396, 165, at(4, 10, 1, word("white", sun))));
emit(
  "logos/lockup",
  svg(
    680,
    244,
    prismDefs +
      at(0, 0, 0.24, prismMark()) +
      at(251, 48, 1.08, word("white", sun)),
  ),
);
for (const [name, source] of Object.entries(boards)) emit(name, source, [null]);
