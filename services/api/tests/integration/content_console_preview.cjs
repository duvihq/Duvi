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
const regression = `
  messages = {worked: "Worked", nodes: "Nodes", validation: "Validation",
    figures: "Figures: ", none: "None", rubric: "Rubric", pointUnit: " points"};
  api = async (_path, _method, sources) => sources.map(text => [["text", text]]);
  artifactPreview([{kind: "question", id: "sample", prompt_latex: "Stem",
    worked_solution_latex: "Solution", nodes: [], validation_record: "sample", rubric: []}]);
`;
vm.runInContext(source + regression, context).then(output => {
  assert.match(output, /Figures: None/);
}).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
