const {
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
  word,
  prismDefs,
  prismMark,
  prismIcon,
} = require("./artwork.cjs");
const { title: heading, moods } = require("../locales/zh-CN.json");
const t = (x, y, s, size = 20, c = ink, w = 600) =>
  `<text x="${x}" y="${y}" font-family="Avenir Next" font-weight="${w}" font-size="${size}" fill="${c}">${s}</text>`;
const label = (x, y, s, c) => t(x, y, s, 15, c, 700);
const pair =
  rect(0, 0, 1200, 624, 0, "#22232A") +
  at(64, 56, 0.5, prismIcon(234)) +
  at(624, 56, 0.5, prismIcon(234, "normal", "dark"));
let board =
  prismDefs +
  rect(0, 0, 1600, 1100, 0, "#E6EBF6") +
  rect(24, 24, 936, 610, 36, "url(#black)") +
  label(
    64,
    80,
    "DUVI    /    VISUAL IDENTITY                                         ",
    "white",
  ) +
  label(858, 80, "01 / 05", "white") +
  at(56, 120, 0.424, prismMark()) +
  at(478, 244, 1.07, word("white", sun)) +
  t(66, 582, "Where questions begin.", 34, "white", 600) +
  rect(980, 24, 596, 610, 36, "white") +
  label(1020, 80, "02    /    APP ICON") +
  at(1125, 119, 0.3, prismIcon(234)) +
  at(1104, 484, 0.09375, prismIcon(234)) +
  at(1244, 500, 0.0625, prismIcon(234)) +
  at(1366, 517, 0.03125, prismIcon(234, "small")) +
  t(1420, 541, "32 px", 16) +
  rect(24, 654, 480, 422, 36, "white") +
  label(64, 711, "03    /    COLOR");
[black, ink, mint, sun, paper].forEach((c, i) => {
  let y = 746 + i * 60;
  board +=
    rect(64, y, 118, 48, 24, c) +
    t(206, y + 31, ["Black", "Ink", "Mint", "Spark", "Paper"][i], 20) +
    t(357, y + 31, c, 18);
});
board +=
  rect(524, 654, 436, 422, 36, black) +
  label(564, 711, "04    /    TYPE", "white") +
  t(558, 870, "Aa?", 144, "white", 700) +
  t(564, 947, "Avenir Next", 32, sun) +
  t(564, 1013, "PingFang SC    /    16 · 22 · 32", 20, "white") +
  rect(980, 654, 596, 422, 36, "#C0F8EB") +
  label(1020, 711, "05    /    LEARNING CARD") +
  rect(1020, 746, 516, 290, 28, "white") +
  circ(1085, 810, 41, black) +
  at(1043, 768, 0.082, prismMark()) +
  label(1145, 816, "DUVI    /    SPACE", black) +
  t(1050, 900, "Why does the Moon glow?", 32, ink, 700) +
  rect(1050, 937, 224, 65, 32, black) +
  t(1082, 978, "Explore", 23, "white") +
  stroke("M1200 970h36m-13 -13 13 13 -13 13", "white", 4);
const cn = (x, y, s, size, c, w = 600) =>
  t(x, y, s, size, c, w).replace("Avenir Next", "PingFang SC");
let strip =
  prismDefs +
  rect(0, 0, 1600, 580, 0, paper) +
  at(56, 37, 0.39, word(black, sun)) +
  cn(1250, 83, heading, 30, ink);
moods.forEach(([mode, title, copy], i) => {
  const x = 48 + i * 380;
  strip +=
    rect(x, 138, 364, 393, 32, "white") +
    rect(x, 138, 364, 254, 32, "url(#black)") +
    at(x + 62, 145, 0.235, prismMark(mode)) +
    cn(x + 29, 451, title, 32, ink) +
    cn(x + 29, 496, copy, 23, "#506082", 400) +
    label(x + 307, 447, "0" + (i + 1), black);
});

const social =
  prismDefs +
  rect(0, 0, 1280, 640, 0, "url(#black)") +
  at(90, 83, 0.47, prismMark()) +
  at(592, 207, 1.48, word("white", sun));
module.exports = {
  "previews/overview": svg(1600, 1100, board),
  "previews/expressions": svg(1600, 580, strip),
  "previews/editions": svg(1200, 624, prismDefs + pair),
  "github/social-preview": svg(1280, 640, social),
};
