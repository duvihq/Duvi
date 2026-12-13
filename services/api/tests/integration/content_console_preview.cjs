"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

const context = vm.createContext({
  File: class File {},
  document: {querySelector: () => ({addEventListener() {}})},
  window: {addEventListener() {}},
  fetch: () => new Promise(() => {})
});
const source = fs.readFileSync(process.argv[2], "utf8");
const previewSetup = `
  messages = {worked: "Worked", nodes: "Nodes", validation: "Validation",
    figures: "Figures: ", none: "None", rubric: "Rubric", pointUnit: " points",
    questionNumber: "练习题 {number}", namedQuestion: "{title} · 练习题 {number}",
    nodeSeparator: "、", unnamedNode: "未提供名称"};
  api = async (_path, _method, sources) => sources.map(text => [["text", text]]);
`;
const figures = previewSetup + `
  artifactPreview([{kind: "question", id: "sample", prompt_latex: "Stem",
    worked_solution_latex: "Solution", nodes: [], validation_record: "sample", rubric: []}]);
`;
const displayNames = previewSetup + `
  artifactPreview([
    {kind: "question", id: "sample", prompt_latex: "Stem", worked_solution_latex: "Solution",
      nodes: ["sequence", "other"], validation_record: "sample", rubric: []},
    {kind: "node_lesson", node: "sequence", title: "等差数列 <通项>", text: "Lesson"}
  ]);
`;
const punctuation = `
  messages = {mathFallback: "公式无法渲染"};
  previewMarkup([["fallback", "<b>raw</b>"], ["text", "。继续"]]);
`;
const validation = `
  messages = {invalid: "输入未通过校验。", validationErrors: {
    docx_required_sections: "DOCX 必须包含试题、参考答案和评分标准三个部分。"
  }};
  async function validationMessage(detail, code) {
    fetch = async () => ({ok: false, status: 422, json: async () => ({detail, code})});
    try { await api("/documents/sample/1/preview", "POST"); }
    catch (error) { return error.message; }
  }
  Promise.all([
    validationMessage("English required sections", "docx_required_sections"),
    validationMessage("Unmapped server detail", "unmapped_code")
  ]).then(messages => messages.join("|"));
`;
const cases = {
  figures: [figures, /Figures: None/],
  displayNames: [displayNames, /<h3>等差数列 &lt;通项&gt; · 练习题 1<\/h3><small class="internal-id">sample<\/small>.*等差数列 &lt;通项&gt; <small class="internal-id">sequence<\/small>.*未提供名称 <small class="internal-id">other<\/small>/],
  punctuation: [punctuation, /&lt;b&gt;raw&lt;\/b&gt;<\/code> <span class="math-warning"><small>公式无法渲染<\/small>。<\/span><\/span>继续$/],
  validation: [validation, /^输入未通过校验。 DOCX 必须包含试题、参考答案和评分标准三个部分。\|输入未通过校验。 Unmapped server detail$/]
};
const [regression, expected] = cases[process.argv[3]];
Promise.resolve().then(() => vm.runInContext(source + regression, context)).then(output => {
  assert.match(output, expected);
}).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
