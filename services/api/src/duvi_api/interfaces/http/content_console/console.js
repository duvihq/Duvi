"use strict";

const view = document.querySelector("#view");
const notice = document.querySelector("#notice");
const signOut = document.querySelector("#sign-out");
let messages = {};
let token = "";
let actor = null;
let routeVersion = 0;
let identityVersion = 0;
const t = (key, fields = {}) => messages[key].replace(/\{(\w+)\}/g, (_, name) => fields[name] ?? "");
const statusLabel = s => messages[s] || s.replaceAll("_", " ");
const escape = value => String(value).replace(/[&<>"']/g, c => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[c]);
const badge = s => '<span class="status" data-status="' + escape(s) + '">' + escape(statusLabel(s)) + '</span>';
const heading = (label, title, summary) => '<p class="eyebrow">' + label +
  '</p><h1>' + title + '</h1><p class="intro">' + summary + '</p>';
const report = (value, error = false) => { notice.textContent = value; notice.dataset.error = error; };
const card = (title, body, css = "") => '<section class="card ' + css + '"><h2>' + title + '</h2>' + body + '</section>';
const pretty = obj => JSON.stringify(obj, null, 2);

async function mathPreview(sources) {
  const unique = [...new Set(sources.filter(source => typeof source === "string" && source.trim()))];
  const rendered = new Map();
  for (let offset = 0; offset < unique.length; offset += 128) {
    const batch = unique.slice(offset, offset + 128);
    const results = await api("/console/math", "POST", batch);
    batch.forEach((source, index) => rendered.set(source, previewMarkup(results[index])));
  }
  return source => rendered.get(source) ?? "";
}

function previewMarkup(parts) {
  let punctuationLength = 0;
  return parts.map(([kind, value], index) => {
    if (kind === "math") return value;
    if (kind === "text") {
      const text = value.slice(punctuationLength);
      punctuationLength = 0;
      return escape(text);
    }
    const next = parts[index + 1];
    const punctuation = next?.[0] === "text"
      ? next[1].match(/^[\p{Pe}\p{Pf}。，、！？；：.!?,;:]+/u)?.[0] ?? ""
      : "";
    punctuationLength = punctuation.length;
    return '<span class="math-fallback"><code>' + escape(value) +
      '</code> <span class="math-warning"><small>' + t("mathFallback") +
      '</small>' + escape(punctuation) + '</span></span>';
  }).join("");
}

async function artifactPreview(artifacts) {
  const nodeTitles = new Map(artifacts.filter(entry => entry.kind === "node_lesson")
    .map(entry => [entry.node, entry.title]));
  const displayId = id => '<small class="internal-id">' + escape(id) + '</small>';
  const nodeName = node => {
    const title = nodeTitles.get(node) || t(node === "unmapped" ? "unmappedNode" : "unnamedNode");
    return '<span class="node-reference">' + escape(title) + ' ' + displayId(node) + '</span>';
  };
  const questionTitle = (nodes, number) => {
    const title = nodes.map(node => nodeTitles.get(node)).find(Boolean);
    return title ? t("namedQuestion", {title, number}) : t("questionNumber", {number});
  };
  const format = await mathPreview(artifacts.flatMap(entry => {
    if (entry.kind === "question") {
      return [entry.prompt_latex, entry.worked_solution_latex, ...entry.rubric.flatMap(item => [item.description, item.evidence])];
    }
    if (entry.kind === "solution_model") {
      return [entry.common_features, ...entry.general_procedure, entry.applicability_conditions, entry.boundary_cases];
    }
    return [entry.text, ...(entry.error_causes ?? []).map(item => item.cause)];
  }));
  let questionNumber = 0;
  return artifacts.map(entry => {
    if (entry.kind === "question") {
      return '<h3>' + escape(questionTitle(entry.nodes, ++questionNumber)) + '</h3>' + displayId(entry.id) +
        '<div class="formula-panel">' + format(entry.prompt_latex) + '</div>' +
        '<p class="muted">' + t("worked") + '</p><div class="formula-panel">' + format(entry.worked_solution_latex) + '</div>' +
        '<p class="muted">' + t("nodes") + entry.nodes.map(nodeName).join(t("nodeSeparator")) +
        t("validation") + escape(entry.validation_record) + '</p>' +
        '<p class="muted">' + t("figures") + escape((entry.figures ?? []).map(asset => asset.key + " v" + asset.version).join(", ") || t("none")) + '</p>' +
        '<details><summary>' + t("rubric") + '</summary>' + entry.rubric.map(item =>
          '<div class="row"><div><b>' + format(item.description) + '</b><p class="math-copy">' + format(item.evidence) +
          '</p></div><b>' + escape(item.points) + t("pointUnit") + '</b></div>').join("") + '</details>';
    }
    if (entry.kind === "solution_model") {
      return '<h3>' + escape(entry.title) + '</h3>' + displayId(entry.id) +
        '<p class="muted">' + t("nodes") + nodeName(entry.node) + '</p>' +
        '<p><b>' + t("modelFeatures") + '</b> ' + format(entry.common_features) + '</p>' +
        '<p><b>' + t("modelProcedure") + '</b></p><ol>' + entry.general_procedure.map(step => '<li>' + format(step) + '</li>').join("") + '</ol>' +
        '<p><b>' + t("modelConditions") + '</b> ' + format(entry.applicability_conditions) + '</p>' +
        '<p><b>' + t("modelBoundaries") + '</b> ' + format(entry.boundary_cases) + '</p>' +
        '<p class="muted">' + t("linkedQuestions") + escape(entry.linked_question_ids.join(", ")) + '</p>';
    }
    return '<h3>' + escape(entry.title) + '</h3><p class="math-copy">' + format(entry.text) + '</p>' +
      ((entry.prerequisites ?? []).length ? '<p class="muted">' + t("prerequisites") + entry.prerequisites.map(nodeName).join(t("nodeSeparator")) + '</p>' : '') +
      ((entry.error_causes ?? []).length ? '<details><summary>' + t("errorCauses") + '</summary>' + entry.error_causes.map(item =>
        '<div class="row"><div><b>' + escape(item.label) + '</b><p class="math-copy">' + format(item.cause) + '</p></div>' + displayId(item.tag) + '</div>').join("") + '</details>' : '');
  }).join("");
}

async function api(path, method = "GET", body) {
  const activeIdentity = identityVersion;
  const activeRoute = routeVersion;
  const headers = {Authorization: "Bearer " + token};
  if (body instanceof File) headers["Content-Type"] = "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
  else if (body !== undefined) headers["Content-Type"] = "application/json";
  const response = await fetch("/content" + path, {method, headers, cache: "no-store", body: body instanceof File ? body : JSON.stringify(body)});
  const value = await response.json();
  if (activeIdentity !== identityVersion || activeRoute !== routeVersion) {
    throw new DOMException("Stale response", "AbortError");
  }
  if (response.status === 401) {
    clearIdentity();
    signInPage();
  }
  if (!response.ok) {
    const key = ({401: "authRequired", 403: "forbidden", 404: "notFound", 409: "conflict", 422: "invalid"})[response.status] || "requestFailed";
    if (response.status === 422 && typeof value.detail === "string" && value.detail) {
      const localized = Object.hasOwn(messages.validationErrors ?? {}, value.code)
        ? messages.validationErrors[value.code] : value.detail;
      throw new Error(t(key) + " " + localized);
    }
    const fields = response.status === 422 && Array.isArray(value.detail)
      ? value.detail.map(item => item.loc.slice(1).join(".")).filter(Boolean)
      : [];
    throw new Error(t(key) + (fields.length ? t("invalidFields", {fields: fields.join("、")}) : ""));
  }
  return value;
}

function bind(form, action) {
  form.addEventListener("submit", async event => {
    event.preventDefault();
    const button = event.submitter;
    if (button) button.disabled = true;
    report("");
    try { await action(new FormData(form), button?.value); }
    catch (error) {
      if (error.name !== "AbortError") report(error instanceof SyntaxError ? t("invalidJson") : error.message, true);
    }
    finally { if (button) button.disabled = false; }
  });
}

function importPage() {
  view.innerHTML = heading(t("intake"), t("importTitle"), t("importSummary")) +
    '<div class="grid">' + card(t("manifest"),
      '<p class="muted">' + t("manifestHelp") + '</p>' +
      '<div class="actions"><button id="sample">' + t("loadSample") + '</button></div>' +
      '<div class="file-picker"><button id="choose-file" type="button" aria-describedby="file-name">' + t("chooseFile") + '</button>' +
      '<span id="file-name" role="status">' + t("noFileChosen") + '</span>' +
      '<input id="file" type="file" hidden accept=".json,.docx,application/json,application/vnd.openxmlformats-officedocument.wordprocessingml.document"></div>' +
      '<form id="import"><label class="field">' + t("manifestJson") + '<textarea id="manifest" required spellcheck="false" placeholder="' + t("manifestPlaceholder") + '"></textarea></label>' +
      '<div class="actions"><button class="primary">' + t("importDraft") + '</button><button id="preview-manifest" type="button">' + t("previewManifest") + '</button></div></form>') +
    '<div>' + card(t("checklist"),
      '<p><b>01</b> ' + t("provenance") + '</p><p><b>02</b> ' + t("nodeRefs") + '</p><p><b>03</b> ' + t("rubricChecks") + '</p>' +
      '<p class="callout">' + t("docxHelp") + '</p>', "soft") +
    card(t("textPreview"),
      '<p class="muted">' + t("textFallback") + '</p>' +
      '<form id="preview"><label class="field">' + t("sourceText") + '<textarea name="source" required maxlength="4000" placeholder="' + t("sourceExample") + '"></textarea></label><button>' + t("preview") + '</button></form>' +
      '<div id="transcript"></div>', "single") + '</div></div><div id="manifest-preview" aria-live="polite"></div>';
  const manifest = document.querySelector("#manifest");
  const preview = document.querySelector("#manifest-preview");
  const showManifest = async () => {
    const source = manifest.value;
    const paper = JSON.parse(source);
    if (!Array.isArray(paper.artifacts) || paper.artifacts.length > 40) throw new Error(t("invalid"));
    const contents = await artifactPreview(paper.artifacts);
    if (manifest.value === source) preview.innerHTML = card(t("inspect"), contents, "single");
  };
  manifest.addEventListener("input", () => { preview.replaceChildren(); });
  const setManifest = value => { preview.replaceChildren(); manifest.value = value; };
  document.querySelector("#preview-manifest").onclick = async () => {
    try { await showManifest(); }
    catch (error) {
      if (error.name !== "AbortError") report(error instanceof SyntaxError ? t("invalidJson") : t("invalid"), true);
    }
  };
  document.querySelector("#sample").onclick = async () => {
    try { setManifest(pretty(await api("/sample"))); await showManifest(); report(t("sampleLoaded")); }
    catch (error) { report(error.message, true); }
  };
  const fileInput = document.querySelector("#file");
  document.querySelector("#choose-file").onclick = () => fileInput.click();
  fileInput.onchange = async () => {
    const file = fileInput.files[0];
    document.querySelector("#file-name").textContent = file ? file.name : t("noFileChosen");
    if (!file) return;
    if (/\.docx$/i.test(file.name)) {
      if (file.size > 2_000_000) { report(t("maxDocx"), true); return; }
      try {
        const suffix = [...new Uint8Array(await crypto.subtle.digest("SHA-256", await file.arrayBuffer()))]
          .slice(0, 8).map(byte => byte.toString(16).padStart(2, "0")).join("");
        const paper = await api("/documents/docx-" + suffix + "/1/preview", "POST", file);
        setManifest(pretty(paper));
        await showManifest();
        report(t("transcribed", {count: paper.artifacts.length}));
      } catch (error) { report(error.message, true); }
      return;
    }
    if (file.size > 500_000) { report(t("maxJson"), true); return; }
    setManifest(await file.text());
  };
  bind(document.querySelector("#import"), async () => {
    const review = await api("/packages", "POST", JSON.parse(manifest.value));
    location.hash = "queue/" + review.edition.package + "/" + review.edition.version;
  });
  bind(document.querySelector("#preview"), async data => {
    const result = await api("/preview", "POST", {source: data.get("source")});
    const format = await mathPreview([result.transcript]);
    document.querySelector("#transcript").innerHTML = '<div class="formula-panel">' + format(result.transcript) + '</div><p class="muted">' + t("tags") +
      escape(result.suggested_tags.map(statusLabel).join("、") || t("none")) + '</p>';
  });
}

async function queuePage() {
  const rows = await api("/packages");
  const stats = [[t("drafts"), "draft"], [t("in_review"), "in_review"], [t("published"), "published"]];
  view.innerHTML = heading(t("governance"), t("queue"), t("queueSummary")) +
    '<div class="grid tiles">' + stats.map(([label, state]) =>
      card(label, '<span class="metric">' + rows.filter(row => row.status === state).length + '</span>', "soft")).join("") + '</div>' +
    card(t("versions"), rows.length ? rows.map(row => '<div class="row"><div><b>' + escape(row.title) +
      '</b><small class="internal-id">' + escape(row.edition.package) +
      '</small><p class="muted">' + t("version") + row.edition.version + '</p></div>' + badge(row.status) +
      '<a class="button" href="#queue/' + escape(row.edition.package) + '/' + row.edition.version + '">' + t("openReview") + '</a></div>').join("")
      : '<p class="muted">' + t("emptyQueue") + '</p><a class="button" href="#import">' + t("goImport") + '</a>');
}

async function detailPage(path) {
  const data = await api("/packages/" + path);
  const {review, manifest, history} = data;
  const actionMap = {draft: ["submit"], in_review: ["approve", "reject"], approved: ["publish"], published: ["deprecate"], deprecated: []};
  const staff = ["operator", "curriculum"].includes(actor.role);
  const needsValidation = manifest.artifacts.some(entry => entry.kind === "question" &&
    (entry.nodes.includes("unmapped") || entry.validation_record === "docx-pending-verification"));
  const actions = actionMap[review.status].filter(action => staff && (!needsValidation || action !== "approve") && (
    actor.role === "curriculum" || !["approve", "reject"].includes(action)));
  const contents = await artifactPreview(manifest.artifacts);
  view.innerHTML = '<a class="button" href="#queue">' + t("backQueue") + '</a><p></p>' +
    heading(t("versionReview"), escape(manifest.title), escape(manifest.provenance)) +
    '<div class="grid"><div>' + card(t("inspect"), contents) +
    card(t("history"), history.length ? history.map(item => '<div class="row"><div><b>' + escape(statusLabel(item.decision)) +
      '</b><p class="muted">' + escape(item.actor) + (item.reason ? " · " + escape(item.reason) : "") +
      '</p></div><time>' + t("utcTime", {time: escape(item.occurred_at.slice(0, 16).replace("T", " "))}) + '</time></div>').join("")
      : '<p class="muted">' + t("noDecisions") + '</p>', "single") + '</div><div>' +
    card(t("decision"), badge(review.status) + '<p></p><p class="muted">' + t("version") + review.edition.version +
      t("reviewer") + escape(review.reviewer_id || t("unassigned")) + '</p>' +
      (review.published_at ? '<p class="muted">' + t("publishedAt") + '' + escape(review.published_at) + '</p>' : '') +
      (needsValidation ? '<p class="callout">' + t("verifyDocx") + '</p>' : '') +
      (actions.length ? '<form id="decision"><label class="field">' + t("reason") + '<textarea name="reason" maxlength="500" placeholder="' + t("reasonHint") + '"></textarea></label><div class="actions">' +
        actions.map((a, index) => '<button class="' + (index === 0 ? "primary" : "") + '" value="' + a + '">' +
        t(a) + '</button>').join("") + '</div></form>'
        : '<p class="callout">' + t("noAction") + '</p>'), "soft") +
    card(t("reuseKeys"), data.reuse_keys.map(item => '<p class="muted">' + t("tier") + '' + item.tier + '</p><pre>' + escape(item.key) + '</pre>').join(""), "single") +
    '</div></div>';
  const form = document.querySelector("#decision");
  if (form) bind(form, async (fields, decision) => {
    await api("/packages/" + path + "/decisions", "POST", {decision, reason: fields.get("reason")});
    await detailPage(path);
    view.focus({preventScroll: true});
    report(t("decisionSaved"));
  });
}

async function policiesPage() {
  const rows = await api("/policies");
  view.innerHTML = heading(t("permissions"), t("policies"), t("policiesSummary")) +
    rows.map(({setting, editors, editable}, index) => card(escape(statusLabel(setting.key)),
      '<p class="muted">' + t("editors") + '' + escape(editors.map(statusLabel).join("、")) + ' · ' + (editable ? t("editable") : t("readOnly")) + '</p>' +
      (editable ? '<form data-policy="' + index + '"><label class="field">' + t("settingJson") + '<textarea name="value" required>' +
        escape(pretty(setting)) + '</textarea></label><button class="primary">' + t("saveSetting") + '</button></form>'
        : '<pre>' + escape(pretty(setting)) + '</pre>'), "single")).join("");
  for (const form of view.querySelectorAll("form")) bind(form, async data => {
    const value = JSON.parse(data.get("value"));
    if (value.key !== rows[Number(form.dataset.policy)].setting.key) throw new Error(t("fixedKey"));
    await api("/policies", "PUT", value);
    report(t("saved"));
  });
}

async function reusePage() {
  const isStaff = ["operator", "curriculum", "support"].includes(actor.role);
  const rows = isStaff ? await api("/packages") : [];
  const published = rows.find(row => row.status === "published");
  const detail = published ? await api("/packages/" + published.edition.package + "/" + published.edition.version) : null;
  const node = detail?.manifest.artifacts.find(a => a.kind === "node_lesson")?.node || "";
  const question = detail?.reuse_keys.find(entry => entry.tier === 2)?.key || "";
  view.innerHTML = heading(t("reuseSection"), t("reuseTitle"), t("reuseSummary")) +
    '<div class="grid tiles">' +
    card(t("nodeTier"), '<p class="muted">' + t("nodeKey") + '</p>' + t("nodeExamples") + '', "soft") +
    card(t("validatedTier"), '<p class="muted">' + t("validatedKey") + '</p>' + t("validatedExamples") + '', "soft") +
    card(t("textTier"), '<p class="muted">' + t("textKey") + '</p>' + t("textTtl") + '', "soft") +
    '</div><div class="grid">' + card(t("compare"),
      '<p class="muted">' + t("compareHelp") + '</p>' +
      '<form id="probe"><label class="field">' + t("nodeId") + '<input name="node" required value="' + escape(node) + '"></label>' +
      '<label class="field">' + t("plainVersion") + '<input name="version" type="number" min="1" required value="' + (published?.edition.version || 1) + '"></label>' +
      '<label class="field">' + t("tierTwo") + '<input name="question_key" required value="' + escape(question) + '"></label>' +
      '<label class="field">' + t("wrongAnswer") + '<input name="wrong_answer" maxlength="240" required value="' + escape(t("wrongAnswerExample")) + '"></label>' +
      '<button class="primary">' + t("compareAction") + '</button></form>') +
    card(t("compareResult"), '<div id="probe-result" aria-live="polite"><p class="muted">' + t("compareEmpty") + '</p></div>') + '</div>';
  if (actor.role !== "student") {
    document.querySelector("#probe button").disabled = true;
    document.querySelector("#probe-result").textContent = t("learnerOnlyProbe");
    return;
  }
  bind(document.querySelector("#probe"), async data => {
    const body = Object.fromEntries(data);
    body.version = Number(body.version);
    const results = [];
    results.push(await api("/reuse/check", "POST", body));
    results.push(await api("/reuse/check", "POST", body));
    const [lesson, question] = await Promise.all([
      api("/lessons/" + encodeURIComponent(body.node) + "/" + body.version),
      api("/questions/" + encodeURIComponent(body.question_key))
    ]);
    const format = await mathPreview([lesson.text, question.prompt_latex, ...results.map(result => result.explanation.evidence)]);
    document.querySelector("#probe-result").innerHTML = results.map((result, index) =>
      '<div class="row"><div><b>' + t("requestNumber", {number: index + 1}) + '</b><p class="muted">' + t("personalText") + '' +
      (result.personal_text_cache_hit ? t("cacheHit") : t("cacheNew")) + '</p><p>' + t("fallbackExplanation") + '</p><p class="math-copy">' +
      format(result.explanation.evidence) + '</p></div></div>').join("") +
      '<p class="muted">' + t("sharedLesson") + '</p><pre>' + escape(results[0].shared_lesson_key) +
      '</pre><p class="math-copy">' + format(lesson.text) +
      '</p><p class="muted">' + t("sharedQuestion") + '</p><pre>' + escape(results[0].shared_question_key) +
      '</pre><div class="formula-panel">' + format(question.prompt_latex) + '</div>';
  });
}

async function oversightPage() {
  if (actor.role === "student") {
    view.innerHTML = heading(t("learnerReport"), t("reportTitle"), t("reportHelp")) +
      card(t("submitReport"), '<form id="report"><label class="field">' + t("reportKind") + '<select name="kind"><option value="disagreement">' + t("disagreement") + '</option><option value="override">' + t("override") + '</option></select></label>' +
        '<label class="field">' + t("traceId") + '<input name="trace" maxlength="96" required></label><label class="field">' + t("detail") + '<input name="detail" maxlength="240" required></label>' +
        '<button class="primary">' + t("sendReport") + '</button></form>');
    bind(document.querySelector("#report"), async data => {
      const result = await api("/oversight", "POST", Object.fromEntries(data));
      report(t("acknowledged", {id: result.id, due: result.triage_due}));
    });
    return;
  }
  const data = await api("/oversight");
  view.innerHTML = heading(t("oversightSection"), t("oversight"), t("weekSummary", {date: escape(data.week_start)})) +
    '<div class="grid">' + card(t("reportList"), data.reports.map(item => '<div class="row"><div><b>' +
      escape(statusLabel(item.kind)) + '</b><p>' + escape(item.detail) + '</p><p class="muted">' + t("trace") + '' + escape(item.trace) +
      t("triageDeadline") + escape(statusLabel(item.sla)) + '</p></div>' + (actor.role === "support" && !item.triaged_at ?
        '<form data-report="' + item.id + '"><button>' + t("triage") + '</button></form>' : '') + '</div>').join("") ||
      '<p class="muted">' + t("noReports") + '</p>') +
    card(t("rejectionSample"), data.rejections.map(item => '<div class="row"><div><b>' + escape(item.package) +
      ' · v' + item.version + '</b><p>' + escape(item.reason) + '</p></div></div>').join("") ||
      '<p class="muted">' + t("noRejections") + '</p>') + '</div>';
  for (const form of view.querySelectorAll("form")) bind(form, async () => {
    await api("/oversight/" + form.dataset.report + "/triage", "POST");
    await oversightPage();
    report(t("triaged"));
  });
}

async function route() {
  if (!actor) { signInPage(); return; }
  const versionAtStart = ++routeVersion;
  const [page, pkg, version] = (location.hash.slice(1) || "import").split("/");
  for (const link of document.querySelectorAll("nav a")) {
    if (link.hash === "#" + page) link.setAttribute("aria-current", "page");
    else link.removeAttribute("aria-current");
  }
  view.innerHTML = '<p class="muted">' + t("loading") + '</p>';
  report("");
  try {
    if (page === "queue" && /^[a-z0-9][a-z0-9-]{0,63}$/.test(pkg || "") && /^[1-9]\d*$/.test(version || "")) await detailPage(pkg + "/" + version);
    else if (page === "queue") await queuePage();
    else if (page === "policies") await policiesPage();
    else if (page === "reuse") await reusePage();
    else if (page === "oversight") await oversightPage();
    else importPage();
  } catch (error) {
    if (!actor || versionAtStart !== routeVersion) return;
    view.innerHTML = heading(t("workspace"), t("unavailable"), t("unavailableHelp"));
    report(error.message, true);
  }
  view.focus({preventScroll: true});
}
window.addEventListener("hashchange", route);

function clearIdentity() {
  identityVersion += 1;
  token = "";
  actor = null;
  routeVersion += 1;
  signOut.hidden = true;
  document.querySelector("nav").hidden = true;
  document.querySelector("#identity").textContent = t("signedOut");
  report("");
}

function signInPage() {
  view.innerHTML = '<section class="sign-in">' + heading(t("secureWorkspace"), t("signInTitle"), t("signInSummary")) +
    card(t("signInCard"), '<form id="sign-in" method="post"><label class="field">' + t("tokenLabel") +
      '<input id="credential" type="password" autocomplete="off" required></label><button class="primary">' +
      t("signIn") + '</button></form>', "soft") + '</section>';
  bind(document.querySelector("#sign-in"), async () => {
    const field = document.querySelector("#credential");
    token = field.value.trim();
    field.value = "";
    actor = await api("/identity");
    signOut.hidden = false;
    document.querySelector("nav").hidden = false;
    document.querySelector("#identity").textContent = statusLabel(actor.role) + " · " + actor.id;
    await route();
  });
}

async function initialize() {
  const response = await fetch("/curriculum/zh-CN.json");
  messages = await response.json();
  document.title = t("footer");
  for (const element of document.querySelectorAll("[data-i18n]")) element.textContent = t(element.dataset.i18n);
  for (const element of document.querySelectorAll("[data-aria]")) element.setAttribute("aria-label", t(element.dataset.aria));
  clearIdentity();
  signInPage();
}

signOut.addEventListener("click", () => { clearIdentity(); signInPage(); view.focus({preventScroll: true}); });
initialize();
