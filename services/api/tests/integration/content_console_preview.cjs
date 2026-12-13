"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

const context = vm.createContext({
  document: {querySelector: () => ({addEventListener() {}})},
  window: {addEventListener() {}},
  fetch: () => new Promise(() => {})
});
const source = fs.readFileSync(process.argv[2], "utf8");
const figures = `
  messages = {worked: "Worked", nodes: "Nodes", validation: "Validation",
    figures: "Figures: ", none: "None", rubric: "Rubric", pointUnit: " points"};
  api = async (_path, _method, sources) => sources.map(text => [["text", text]]);
  artifactPreview([{kind: "question", id: "sample", prompt_latex: "Stem",
    worked_solution_latex: "Solution", nodes: [], validation_record: "sample", rubric: []}]);
`;
const punctuation = `
  messages = {mathFallback: "公式无法渲染"};
  previewMarkup([["fallback", "<b>raw</b>"], ["text", "。继续"]]);
`;
const cases = {
  figures: [figures, /Figures: None/],
  punctuation: [punctuation, /&lt;b&gt;raw&lt;\/b&gt;<\/code> <span class="math-warning"><small>公式无法渲染<\/small>。<\/span><\/span>继续$/]
};
const [regression, expected] = cases[process.argv[3]];
Promise.resolve().then(() => vm.runInContext(source + regression, context)).then(output => {
  assert.match(output, expected);
}).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
