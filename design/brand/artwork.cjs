function svg(w, h, s) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${s}</svg>`;
}
const ink = "#101D45",
  black = "#090A0D",
  mint = "#64EBCB",
  sun = "#FFD345",
  paper = "#F6F8FF";
const grad = (id, ...colors) =>
  `<linearGradient id="${id}" x1="25%" y1="0%" x2="65%" y2="100%">${colors.map((c, i) => `<stop offset="${i / (colors.length - 1)}" stop-color="${c}"/>`).join("")}</linearGradient>`;
const shadow = (id, y, blur, color, opacity) =>
  `<filter id="${id}" x="-50%" y="-50%" width="200%" height="200%" color-interpolation-filters="sRGB">
    <feGaussianBlur in="SourceAlpha" stdDeviation="${blur}"/>
    <feOffset dy="${y}" result="offset"/>
    <feFlood flood-color="${color}" flood-opacity="${opacity}"/>
    <feComposite in2="offset" operator="in"/>
    <feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>`;
const defs =
  "<defs>" +
  grad("sheet", "#FFFFFF", "#FFFFFF", "#E0EBFF") +
  grad("light", "#FFF7A5", sun, "#FFA41E") +
  grad("iris", "#0A1539", ink, "#284181") +
  grad("ribbon", "#FFB324", "#FFE367", "#FFBE21") +
  shadow("fold", 5, 5, "#824F08", 0.18) +
  '<radialGradient id="blush"><stop stop-color="#FF9274" stop-opacity=".44"/><stop offset="1" stop-color="#FFAD88" stop-opacity="0"/></radialGradient></defs>';
const raised = (id, s) => `<g filter="url(#${id})">${s}</g>`;
const path = (d, c) => `<path d="${d}" fill="${c}"/>`;
const star =
  "M0 -100 C14 -100 15 -62 39 -38 S100 -15 100 0 62 16 39 39 15 100 0 100 -16 62 -39 39 -100 15 -100 0 -62 -16 -39 -39 -14 -100 0 -100Z";
const d =
  "M206 318 Q206 216 308 216 H468 C688 216 807 334 807 508 C807 686 676 798 472 798 H310 Q206 798 206 694Z";
const group = (t, s) => `<g transform="${t}">${s}</g>`;
const at = (x, y, k, s) => group(`translate(${x} ${y}) scale(${k})`, s);
const rect = (x, y, w, h, r, c) =>
  `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${c}"/>`;
const circ = (x, y, r, c) =>
  `<circle cx="${x}" cy="${y}" r="${r}" fill="${c}"/>`;
const stroke = (d, c, w) =>
  `<path d="${d}" fill="none" stroke="${c}" stroke-linecap="round" stroke-linejoin="round" stroke-width="${w}"/>`;
const ribbon =
  "M297 216 H386 V328 Q386 342 373 336 L342 316 311 336 Q297 344 297 328Z";
function face(mode, edition = "primary") {
  const simple = mode === "small" || mode === "mono";
  const color = mode === "mono" ? "black" : simple ? ink : "url(#iris)";
  const eye = (x) => {
    if (mode === "happy" || (mode === "hint" && x === 419))
      return stroke(`M${x - 43} 484 q40 -68 86 0`, ink, 34);
    const h = mode === "listen" ? 171 : 158;
    if (edition === "dark") {
      const iris = rect(x - 50, 381, 100, h, 50, "url(#nightIris)").replace(
        "/>",
        ' stroke="url(#eyeEdge)" stroke-width="4"/>',
      );
      return (
        iris + circ(x + 13, 421, 19, "white") + circ(x - 19, 487, 7, "#B5F7FF")
      );
    }
    return (
      rect(x - 50, 381, 100, h, 50, color) +
      (simple
        ? ""
        : circ(x + 16, 419, 17, "white") + circ(x - 18, 495, 7, "#7697EE"))
    );
  };
  const cheeks = simple
    ? ""
    : [343, 710]
        .map(
          (x) =>
            `<ellipse cx="${x}" cy="555" rx="66" ry="37" fill="url(#blush)"/>`,
        )
        .join("");
  let mouth = stroke(
    "M486 568 Q528 632 573 568",
    simple ? color : edition === "dark" ? "#F4FAFF" : ink,
    simple ? 36 : 29,
  );
  if (mode === "happy")
    mouth =
      path(
        "M467 552 Q463 538 480 538 H578 Q595 538 590 552 C572 630 489 630 467 552",
        ink,
      ) + path("M492 589 Q528 557 566 589 Q528 632 492 589", "#FF937D");
  if (mode === "listen") mouth = rect(508, 561, 44, 55, 22, ink);
  return cheeks + eye(419) + eye(637) + mouth;
}
const mono =
  '<defs><mask id="cut">' +
  rect(0, 0, 1024, 1024, 0, "white") +
  face("mono") +
  "</mask></defs>" +
  group("rotate(-9 512 512)", '<g mask="url(#cut)">' + path(d, ink) + "</g>") +
  at(799, 200, 1.13, path(star, ink));
function word(c, dot) {
  return (
    stroke(
      "M22 28 H51 C117 28 117 130 51 130 H22Z M140 59 V98 C140 144 207 144 207 98 V59 M207 99 V117 Q207 130 213 130 M251 59 L279 129 Q282 135 285 129 L316 59 M362 62 V130",
      c,
      32,
    ) + at(362, 16, 0.224, path(star, dot))
  );
}
const prismDefs =
  defs.replace("</defs>", "") +
  grad("black", "#17181D", "#090A0D", "#020204") +
  grad("glass", "#343541", "#1A1B26", "#080910") +
  grad(
    "prism",
    "#91FFF3",
    "#48DDFF",
    "#6484FF",
    "#CA8FFF",
    "#FF9CE0",
    "#FFCB81",
    "#97FFDE",
    "#53DFFF",
  )
    .replace("25%", "0%")
    .replace("65%", "96%") +
  grad("under", "#48E6FF", "#6D62FF", "#FF98E5", "#65F9FF") +
  grad("nightIris", "#273277", "#3749AE", "#497DED", "#72F5FF") +
  grad("eyeEdge", "#849DFF", "#5375F9", "#BEFFFF") +
  '<filter id="halo" x="-50%" y="-50%" width="200%" height="200%" color-interpolation-filters="sRGB"><feGaussianBlur stdDeviation="24"/></filter></defs>';
function prismMark(mode = "normal", edition = "primary") {
  const small = mode === "small",
    rim = "url(#prism)";
  const line = stroke(d, rim, small ? 76 : 42);
  const halo = '<g opacity=".53" filter="url(#halo)">' + line + "</g>";
  const back = group(
    "translate(-35 45) rotate(6 478 510)",
    path(d, "url(#under)"),
  );
  const tab =
    raised("fold", path(ribbon, "url(#ribbon)")) +
    stroke("M309 227 V302", "#FFF2A2", 5);
  const page =
    path(d, edition === "dark" ? "url(#glass)" : "url(#sheet)") +
    stroke(d, "#FFFFFF", 3);
  const expression = face(mode, edition);
  const sheet = group(
    "rotate(-9 512 512)",
    (small ? "" : halo + back) + line + page + (small ? "" : tab) + expression,
  );
  const spark = at(
    small ? 840 : 818,
    small ? 161 : 185,
    1.1,
    path(star, "url(#light)") +
      (small ? "" : stroke("M-57 -5 Q-15 -22 -4 -63", "#FFFFCE", 7)),
  );
  return sheet + spark;
}
function prismIcon(radius, mode, edition = "primary") {
  return (
    rect(0, 0, 1024, 1024, radius, "url(#black)") + prismMark(mode, edition)
  );
}
module.exports = {
  svg,
  ink,
  black,
  mint,
  sun,
  paper,
  at,
  rect,
  circ,
  stroke,
  mono,
  word,
  prismDefs,
  prismMark,
  prismIcon,
};
