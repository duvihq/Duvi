"use strict";

const view = document.querySelector("#view");
const actor = document.querySelector("#actor");
const notice = document.querySelector("#notice");
actor.value = sessionStorage.getItem("duvi-demo-role") || "operator";
const statusLabel = s => s.replaceAll("_", " ");
const escape = value => String(value).replace(/[&<>"']/g, c => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[c]);
const badge = s => '<span class="status" data-status="' + escape(s) + '">' + escape(statusLabel(s)) + '</span>';
const heading = (label, title, summary) => '<p class="eyebrow">' + label +
  '</p><h1>' + title + '</h1><p class="intro">' + summary + '</p>';
const report = (value, error = false) => { notice.textContent = value; notice.dataset.error = error; };
const card = (title, body, css = "") => '<section class="card ' + css + '"><h2>' + title + '</h2>' + body + '</section>';
const pretty = obj => JSON.stringify(obj, null, 2);

async function api(path, method = "GET", body, as = actor.value) {
  const headers = {"X-Demo-Actor": as};
  if (body instanceof File) headers["Content-Type"] = "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
  else if (body !== undefined) headers["Content-Type"] = "application/json";
  const response = await fetch("/content" + path, {method, headers, body: body instanceof File ? body : JSON.stringify(body)});
  const value = await response.json();
  if (!response.ok) throw new Error(Array.isArray(value.detail)
    ? value.detail.map(item => item.loc.slice(1).join(".") + ": " + item.msg).join("; ")
    : (value.detail || "The request could not be completed."));
  return value;
}

function bind(form, action) {
  form.addEventListener("submit", async event => {
    event.preventDefault();
    const button = event.submitter;
    if (button) button.disabled = true;
    report("");
    try { await action(new FormData(form), button?.value); }
    catch (error) { report(error.message, true); }
    finally { if (button) button.disabled = false; }
  });
}

function importPage() {
  view.innerHTML = heading("01 / INTAKE", "Import a content package", "Validate a versioned manifest and save it as a draft. Only reviewed and published content can reach learners.") +
    '<div class="grid">' + card("Package manifest",
      '<p class="muted">Use the original sample, paste JSON, or choose a local manifest file.</p>' +
      '<div class="actions"><button id="sample">Load original sample</button></div>' +
      '<label class="field">Choose a JSON or DOCX file<input id="file" type="file" accept=".json,.docx,application/json,application/vnd.openxmlformats-officedocument.wordprocessingml.document"></label>' +
      '<form id="import"><label class="field">Manifest JSON<textarea id="manifest" required spellcheck="false" placeholder="Load the sample to inspect the required fields."></textarea></label>' +
      '<button class="primary">Import draft</button></form>') +
    '<div>' + card("Import checklist",
      '<p><b>01</b> Version and provenance</p><p><b>02</b> Knowledge Nodes and logical figure references</p><p><b>03</b> Step-level rubric and validation record</p>' +
      '<p class="callout">The built-in sample is original Duvi content. Uploaded DOCX answers and scoring points need curriculum verification.</p>', "soft") +
    card("Text intake preview",
      '<p class="muted">Pasted-text fallback, not image OCR. Keyword tags are suggestions and never modify the manifest.</p>' +
      '<form id="preview"><label class="field">Paste source text<textarea name="source" required maxlength="4000" placeholder="Solve 3x + 5 = 17."></textarea></label><button>Preview transcript</button></form>' +
      '<div id="transcript"></div>', "single") + '</div></div>';
  const manifest = document.querySelector("#manifest");
  document.querySelector("#sample").onclick = async () => {
    try { manifest.value = pretty(await api("/sample")); report("Original sample loaded."); }
    catch (error) { report(error.message, true); }
  };
  document.querySelector("#file").onchange = async event => {
    const file = event.target.files[0];
    if (!file) return;
    if (/\.docx$/i.test(file.name)) {
      if (file.size > 2_000_000) { report("Select a DOCX file no larger than 2 MB.", true); return; }
      try {
        const suffix = [...new Uint8Array(await crypto.subtle.digest("SHA-256", await file.arrayBuffer()))]
          .slice(0, 8).map(byte => byte.toString(16).padStart(2, "0")).join("");
        const paper = await api("/documents/docx-" + suffix + "/1/preview", "POST", file);
        manifest.value = pretty(paper);
        report(paper.artifacts.length + " questions transcribed. Check answers, scoring points and node mappings before approval.");
      } catch (error) { report(error.message, true); }
      return;
    }
    if (file.size > 500_000) { report("Select a manifest smaller than 500 KB.", true); return; }
    manifest.value = await file.text();
  };
  bind(document.querySelector("#import"), async () => {
    const review = await api("/packages", "POST", JSON.parse(manifest.value));
    location.hash = "queue/" + review.edition.package + "/" + review.edition.version;
  });
  bind(document.querySelector("#preview"), async data => {
    const result = await api("/preview", "POST", {source: data.get("source")});
    document.querySelector("#transcript").innerHTML = '<pre>' + escape(result.transcript) + '</pre><p class="muted">Suggested tags: ' +
      escape(result.suggested_tags.join(", ") || "none") + '</p>';
  });
}

async function queuePage() {
  const rows = await api("/packages");
  const stats = [["Drafts", "draft"], ["In review", "in_review"], ["Published", "published"]];
  view.innerHTML = heading("02 / GOVERNANCE", "Review queue", "Inspect content versions and follow each decision from draft to publication.") +
    '<div class="grid tiles">' + stats.map(([label, state]) =>
      card(label, '<span class="metric">' + rows.filter(row => row.status === state).length + '</span>', "soft")).join("") + '</div>' +
    card("Package versions", rows.length ? rows.map(row => '<div class="row"><div><b>' + escape(row.edition.package) +
      '</b><p class="muted">Version ' + row.edition.version + '</p></div>' + badge(row.status) +
      '<a class="button" href="#queue/' + escape(row.edition.package) + '/' + row.edition.version + '">Open review</a></div>').join("")
      : '<p class="muted">No versions yet. Import the original sample to start reviewing.</p><a class="button" href="#import">Go to import</a>');
}

async function detailPage(path) {
  const data = await api("/packages/" + path);
  const {review, manifest, history} = data;
  const actionMap = {draft: ["submit"], in_review: ["approve", "reject"], approved: ["publish"], published: ["deprecate"], deprecated: []};
  const staff = ["operator", "curriculum"].includes(actor.value);
  const needsValidation = manifest.artifacts.some(entry => entry.kind === "question" &&
    (entry.nodes.includes("unmapped") || entry.validation_record === "docx-pending-verification"));
  const actions = actionMap[review.status].filter(action => staff && (!needsValidation || action !== "approve") && (
    actor.value === "curriculum" || !["approve", "reject"].includes(action)));
  const question = entry => '<h3>' + escape(entry.id) + '</h3><pre>' + escape(entry.prompt_latex) + '</pre>' +
      '<p class="muted">Worked solution · staff only</p><pre>' + escape(entry.worked_solution_latex) + '</pre>' +
      '<p class="muted">Nodes: ' + escape(entry.nodes.join(", ")) + ' · Validation: ' + escape(entry.validation_record) + '</p>' +
      '<p class="muted">Figures: ' + escape(entry.figures.map(asset => asset.key + " v" + asset.version).join(", ") || "none") + '</p>' +
      '<details><summary>Step-level rubric</summary>' + entry.rubric.map(item =>
        '<div class="row"><div><b>' + escape(item.description) + '</b><p>' + escape(item.evidence) +
        '</p></div><b>' + item.points + ' pt</b></div>').join("") + '</details>';
  view.innerHTML = '<a class="button" href="#queue">← Back to queue</a><p></p>' +
    heading("02 / VERSION REVIEW", escape(manifest.title), escape(manifest.provenance)) +
    '<div class="grid"><div>' + card("Artifact inspection", manifest.artifacts.map(entry => entry.kind === "question" ?
      question(entry) : '<h3>' + escape(entry.title) + '</h3><p>' + escape(entry.text) + '</p>').join("")) +
    card("Decision history", history.length ? history.map(item => '<div class="row"><div><b>' + escape(item.decision) +
      '</b><p class="muted">' + escape(item.actor) + (item.reason ? " · " + escape(item.reason) : "") +
      '</p></div><time>' + escape(item.occurred_at.slice(0, 16).replace("T", " ")) + ' UTC</time></div>').join("")
      : '<p class="muted">No decisions recorded for this version.</p>', "single") + '</div><div>' +
    card("Review decision", badge(review.status) + '<p></p><p class="muted">Version ' + review.edition.version +
      ' · Reviewer: ' + escape(review.reviewer_id || "not yet assigned") + '</p>' +
      (review.published_at ? '<p class="muted">Published ' + escape(review.published_at) + '</p>' : '') +
      (needsValidation ? '<p class="callout">Verify the DOCX scoring reference and resolve node mappings in a new edition before approval.</p>' : '') +
      (actions.length ? '<form id="decision"><label class="field">Decision note<textarea name="reason" maxlength="500" placeholder="Required when rejecting."></textarea></label><div class="actions">' +
        actions.map((a, index) => '<button class="' + (index === 0 ? "primary" : "") + '" value="' + a + '">' +
        a[0].toUpperCase() + a.slice(1) + '</button>').join("") + '</div></form>'
        : '<p class="callout">No decision is available for this identity and status.</p>'), "soft") +
    card("Reuse keys", data.reuse_keys.map(item => '<p class="muted">Tier ' + item.tier + '</p><pre>' + escape(item.key) + '</pre>').join(""), "single") +
    '</div></div>';
  const form = document.querySelector("#decision");
  if (form) bind(form, async (fields, decision) => {
    await api("/packages/" + path + "/decisions", "POST", {decision, reason: fields.get("reason")});
    await detailPage(path);
    view.focus({preventScroll: true});
    report("Decision recorded.");
  });
}

async function policiesPage() {
  const rows = await api("/policies");
  view.innerHTML = heading("03 / PERMISSIONS", "Role policies", "Inspect the typed settings and the roles that may edit each one. Switch demo identity to verify permission boundaries.") +
    rows.map(({setting, editors, editable}, index) => card(escape(statusLabel(setting.key)),
      '<p class="muted">Editors: ' + escape(editors.join(", ")) + ' · ' + (editable ? "Editable" : "Read only") + '</p>' +
      (editable ? '<form data-policy="' + index + '"><label class="field">Setting JSON<textarea name="value" required>' +
        escape(pretty(setting)) + '</textarea></label><button class="primary">Save setting</button></form>'
        : '<pre>' + escape(pretty(setting)) + '</pre>'), "single")).join("");
  for (const form of view.querySelectorAll("form")) bind(form, async data => {
    const value = JSON.parse(data.get("value"));
    if (value.key !== rows[Number(form.dataset.policy)].setting.key) throw new Error("Keep the setting key unchanged.");
    await api("/policies", "PUT", value);
    report("Setting saved.");
  });
}

async function reusePage() {
  const isStaff = ["operator", "curriculum", "support"].includes(actor.value);
  const rows = isStaff ? await api("/packages") : [];
  const published = rows.find(row => row.status === "published");
  const detail = published ? await api("/packages/" + published.edition.package + "/" + published.edition.version) : null;
  const node = detail?.manifest.artifacts.find(a => a.kind === "node_lesson")?.node || "";
  const question = detail?.reuse_keys.find(entry => entry.tier === 2)?.key || "";
  view.innerHTML = heading("04 / REUSE", "Shared content, personal text", "Published heavy content is looked up by shared keys. Only short feedback is scoped to a learner.") +
    '<div class="grid tiles">' +
    card("01 · Node content", '<p class="muted">Node ID + version</p>Lessons, handouts and video references.', "soft") +
    card("02 · Validated content", '<p class="muted">Content hash + validation record</p>Questions and worked solutions.', "soft") +
    card("03 · Learner text", '<p class="muted">Learner + error context</p>Bounded text cache with a 15-minute TTL.', "soft") +
    '</div><div class="grid">' + card("Compare two learners",
      '<p class="muted">Use a published package. This diagnostic accepts two local demo identities and never invokes a generator.</p>' +
      '<form id="probe"><label class="field">Node ID<input name="node" required value="' + escape(node) + '"></label>' +
      '<label class="field">Version<input name="version" type="number" min="1" required value="' + (published?.edition.version || 1) + '"></label>' +
      '<label class="field">Tier-2 key<input name="question_key" required value="' + escape(question) + '"></label>' +
      '<label class="field">Example wrong answer<input name="wrong_answer" maxlength="240" required value="x = 12"></label>' +
      '<button class="primary">Compare reuse</button></form>') +
    card("Comparison results", '<div id="probe-result" aria-live="polite"><p class="muted">Run the comparison to inspect shared keys and personal text cache behavior.</p></div>') + '</div>';
  bind(document.querySelector("#probe"), async data => {
    const body = Object.fromEntries(data);
    body.version = Number(body.version);
    const results = await Promise.all(["student", "student-b"].map(role => api("/reuse/check", "POST", body, role)));
    document.querySelector("#probe-result").innerHTML = results.map((result, index) =>
      '<div class="row"><div><b>Student ' + ["A", "B"][index] + '</b><p class="muted">Personal text: ' +
      (result.personal_text_cache_hit ? "cache hit" : "new") + '</p><p>' + escape(result.explanation.explanation) + '</p></div></div>').join("") +
      '<p class="muted">Shared lesson key</p><pre>' + escape(results[0].shared_lesson_key) +
      '</pre><p class="muted">Shared question key</p><pre>' + escape(results[0].shared_question_key) + '</pre>';
  });
}

async function oversightPage() {
  if (["student", "student-b"].includes(actor.value)) {
    view.innerHTML = heading("05 / LEARNER REPORT", "Report a decision", "Report a disagreement or record an override with its trace ID.") +
      card("Submit report", '<form id="report"><label class="field">Type <select name="kind"><option>disagreement</option><option>override</option></select></label>' +
        '<label class="field">Trace ID<input name="trace" maxlength="96" required></label><label class="field">Detail<input name="detail" maxlength="240" required></label>' +
        '<button class="primary">Send report</button></form>');
    bind(document.querySelector("#report"), async data => {
      const result = await api("/oversight", "POST", Object.fromEntries(data));
      report("Report " + result.id + " acknowledged. Triage due " + result.triage_due + ".");
    });
    return;
  }
  const data = await api("/oversight");
  view.innerHTML = heading("05 / OVERSIGHT", "Weekly oversight", "Week starting " + escape(data.week_start) + " UTC. View sampled disagreements and rejections, plus learner overrides.") +
    '<div class="grid">' + card("Disagreements and overrides", data.reports.map(item => '<div class="row"><div><b>' +
      escape(item.kind) + '</b><p>' + escape(item.detail) + '</p><p class="muted">Trace ' + escape(item.trace) +
      ' · SLA ' + escape(item.sla) + '</p></div>' + (actor.value === "support" && !item.triaged_at ?
        '<form data-report="' + item.id + '"><button>Mark triaged</button></form>' : '') + '</div>').join("") ||
      '<p class="muted">No reports this week.</p>') +
    card("Rejection sample", data.rejections.map(item => '<div class="row"><div><b>' + escape(item.package) +
      ' · v' + item.version + '</b><p>' + escape(item.reason) + '</p></div></div>').join("") ||
      '<p class="muted">No rejections this week.</p>') + '</div>';
  for (const form of view.querySelectorAll("form")) bind(form, async () => {
    await api("/oversight/" + form.dataset.report + "/triage", "POST");
    await oversightPage();
    report("Report marked triaged.");
  });
}

async function route() {
  const [page, pkg, version] = (location.hash.slice(1) || "import").split("/");
  for (const link of document.querySelectorAll("nav a")) {
    if (link.hash === "#" + page) link.setAttribute("aria-current", "page");
    else link.removeAttribute("aria-current");
  }
  view.innerHTML = '<p class="muted">Loading workspace…</p>';
  report("");
  try {
    if (page === "queue" && pkg && version) await detailPage(pkg + "/" + version);
    else if (page === "queue") await queuePage();
    else if (page === "policies") await policiesPage();
    else if (page === "reuse") await reusePage();
    else if (page === "oversight") await oversightPage();
    else importPage();
  } catch (error) {
    view.innerHTML = heading("WORKSPACE", "This view is unavailable", "Choose a permitted demo identity or return to the import workspace.");
    report(error.message, true);
  }
  view.focus({preventScroll: true});
}
window.addEventListener("hashchange", route);
actor.addEventListener("change", () => { sessionStorage.setItem("duvi-demo-role", actor.value); route(); });
route();
