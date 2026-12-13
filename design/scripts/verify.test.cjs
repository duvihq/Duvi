const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const output = path.resolve(__dirname, "../dist");
const read = (file) => fs.readFileSync(path.join(output, file));

test("all SVG effects resolve inside their own file", () => {
  for (const file of fs
    .readdirSync(output, { recursive: true })
    .filter((name) => name.endsWith(".svg"))) {
    const svg = read(file).toString();
    for (const [, id] of svg.matchAll(/url\(#([^)]+)\)/g))
      assert.ok(svg.includes('id="' + id + '"'), file + " missing " + id);
  }
});
function dimensions(name, w, h = w) {
  const png = read(name + ".png");
  assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20)], [w, h], name);
}
test("avatar, app, expression and social sizes", () => {
  for (const variant of ["primary", "dark"]) {
    for (const size of [64, 128, 256, 512, 1024])
      dimensions("icons/" + variant + "-" + size, size);
    dimensions("icons/" + variant + "-square-1024", 1024);
  }
  for (const name of ["curious", "listen", "hint", "happy"])
    dimensions("expressions/" + name + "-1024", 1024);
  dimensions("github/social-preview", 1280, 640);
  dimensions("previews/overview", 1600, 1100);
  dimensions("previews/editions", 1200, 624);
  dimensions("previews/expressions", 1600, 580);
});
test("favicon contains three optical sizes", () => {
  const ico = read("icons/favicon.ico");
  assert.equal(ico.readUInt16LE(4), 3);
  assert.deepEqual([ico[6], ico[22], ico[38]], [16, 32, 48]);
});
