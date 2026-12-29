# Offline text coverage

Duvi Sans uses the regular and bold Simplified Chinese faces of Noto
Sans CJK. The copyright notices and SIL Open Font License ship in
[OFL.txt](OFL.txt). The separate settings fallback remains available to
older screens.

Both weights cover the built-in interface, local lesson text, bundled
knowledge data and common first-level GB 2312 characters. This helps
CanvasKit render the study flow without fetching missing glyphs. User
input, arbitrary model output and other languages can still require
fallback fonts. A deployed web application also needs local engine
resources to work without a CDN.

## Refreshing the subsets

Run the following at the repository root with the existing assets in
place. It preserves previously covered code points, including punctuation. The Simplified
Chinese face supplies its own default forms. Only composition and kerning
layout features are needed for this horizontal interface.
The release inputs are the Noto Sans CJK version 2.004 Debian collections
and FontTools 4.61.1. These are maintainer tools only. Client builds and
tests require no Python packages or system fonts.

| Source collection | SHA-256 |
| --- | --- |
| NotoSansCJK-Regular.ttc | `b76b0433203017ca80401b2ee0dd69350349871c4b19d504c34dbdd80541690a` |
| NotoSansCJK-Bold.ttc | `faa5f3656a78b2e2d450d27fe8382c778bc2b6bb5ea29c986664a6a435056ceb` |

```sh
python3 - <<'PY'
from pathlib import Path
from fontTools import subset
from fontTools.ttLib import TTFont

assets = Path("apps/client/assets/fonts")
sources = Path("/usr/share/fonts/opentype/noto")
text = set(range(32, 127))
for root, pattern in [("apps/client/lib", "*.dart"), ("knowledge", "*.json")]:
    for file in Path(root).rglob(pattern):
        text.update(ord(c) for c in file.read_text(encoding="utf-8") if ord(c) >= 127)
for lead in range(0xb0, 0xd8):
    for trail in range(0xa1, 0xff):
        text.update(map(ord, bytes([lead, trail]).decode("gb2312", "ignore")))
for weight in ("Regular", "Bold"):
    path = assets / f"{weight}.otf"
    with TTFont(path) as existing:
        wanted = text.union(existing.getBestCmap())
    source = sources / f"NotoSansCJK-{weight}.ttc"
    with TTFont(source, fontNumber=2, recalcTimestamp=False) as font:
        if font["name"].getDebugName(1) != "Noto Sans CJK SC":
            raise ValueError("Expected Simplified Chinese collection face")
        wanted.update(set(range(0x3000, 0x3040)).intersection(font.getBestCmap()))
        missing = wanted.difference(font.getBestCmap())
        if missing:
            raise ValueError(sorted(missing))
        options = subset.Options()
        options.layout_features = ["ccmp", "kern"]
        reducer = subset.Subsetter(options=options)
        reducer.populate(unicodes=wanted)
        reducer.subset(font)
        font.save(path)
    with TTFont(path) as result:
        if not wanted.issubset(result.getBestCmap()):
            raise ValueError(f"Incomplete subset in {path}")
        print(path, len(wanted), path.stat().st_size)
PY
```

Run `flutter test --no-pub test/offline_font_test.dart` in `apps/client`.
For a visual check, build with `flutter build web --no-web-resources-cdn`,
serve the output locally and open the planner with external hosts blocked.
Inspect the navigation, checkpoint title, labels and mathematical symbols.
