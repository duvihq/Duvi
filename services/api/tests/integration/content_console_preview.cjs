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
    nodeSeparator: "、", unnamedNode: "未提供名称", prerequisites: "前置知识节点：",
    errorCauses: "常见错误原因", modelFeatures: "识别特征：", modelProcedure: "通用步骤：",
    modelConditions: "适用条件：", modelBoundaries: "边界与反例：", linkedQuestions: "关联题目："};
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
const solutionModel = previewSetup + `
  artifactPreview([
    {kind: "node_lesson", node: "math.geometry.triangles", title: "三角形基础", text: "Base"},
    {kind: "node_lesson", node: "math.geometry.angle_bisector", title: "内角平分线", text: "Theorem",
      prerequisites: ["math.geometry.triangles"],
      error_causes: [{tag: "median-mix", label: "混淆中线", cause: "把中点当分点"}]},
    {kind: "solution_model", id: "bisector-ratio", node: "math.geometry.angle_bisector",
      title: "分对边比例模型", common_features: "已知两边求分点",
      general_procedure: ["写出比例", "复核较短边"], applicability_conditions: "内角平分线",
      boundary_cases: "中线不可套用", linked_question_ids: ["q1", "q2"]}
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
  solutionModel: [solutionModel, /前置知识节点：.*三角形基础 <small class="internal-id">math\.geometry\.triangles<\/small>.*混淆中线.*<h3>分对边比例模型<\/h3><small class="internal-id">bisector-ratio<\/small>.*<li>写出比例<\/li><li>复核较短边<\/li>.*中线不可套用.*关联题目：q1, q2/],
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
