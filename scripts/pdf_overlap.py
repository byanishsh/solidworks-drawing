"""Find texts in a drawing PDF that are crossed by lines or overlap other texts.

python pdf_overlap.py drawing.pdf [out_dir] [--pages 1,2] [--inset 0.15] [--dpi 150] [--all-text]

Works only when the PDF keeps texts as text (SolidWorks with GOST type B does; checked 03.12.2026).
Each text span gets an oriented box (direction of its line). A conflict is:
  line  - a vector segment passes through the box shrunk by `inset` of the text height
          (so the dimension line under the text and a leader shelf do not count;
          along the line it is shrunk by 0.4 of the height: a Ø drawn as vector next to the text does not count);
  text  - two boxes of different spans intersect.
Hatch lines through a text are reported as `line` too. The script marks candidates; whether each one
is a real defect is decided by looking at the crop (out_dir/conflict_NN.png).
"""
import argparse
import json
from pathlib import Path

import pymupdf


TITLE = {"Изм.", "Лист", "№ докум.", "Подп.", "Дата", "Разраб.", "Пров.", "Т.контр.", "Т. контр.",
         "Н.контр.", "Н. контр.", "Утв.", "Лит.", "Масса", "Масштаб", "Листов"}


def boxes(page, inset, skip=frozenset()):
    """Oriented boxes of text spans: (text, corners, shrunk corners). Texts in `skip` are ignored."""
    out = []
    for block in page.get_text("rawdict")["blocks"]:
        for line in block.get("lines", []):
            dx, dy = line["dir"]
            ux, uy = dy, -dx  # "up" of the text in page coordinates (y down)
            for span in line["spans"]:
                chars = [c for c in span["chars"] if c["c"].strip()]
                if not chars:
                    continue
                text = "".join(c["c"] for c in span["chars"]).strip()
                ox, oy = chars[0]["origin"]
                if text in skip:
                    continue

                def at(c):
                    return (c["origin"][0] - ox) * dx + (c["origin"][1] - oy) * dy

                allc = span["chars"]
                i = allc.index(chars[-1])
                if i + 1 < len(allc):  # origin of the next char (trailing space) = end of the last glyph
                    length = at(allc[i + 1])
                elif abs(dx) > 0.99 or abs(dy) > 0.99:  # axis-aligned: bbox is exact along the line
                    x0, y0, x1, y1 = chars[-1]["bbox"]
                    length = at(chars[-1]) + abs((x1 - x0) * dx) + abs((y1 - y0) * dy)
                else:  # rotated: char bbox is axis-aligned and too big, take an average glyph width
                    length = at(chars[-1]) + span["size"] * 0.5
                h = span["size"] * 0.75  # cap height of GOST type B is about 0.7-0.75 of size
                out.append((text, rect(ox, oy, dx, dy, ux, uy, 0, length, 0, h),
                            rect(ox, oy, dx, dy, ux, uy, h * 0.4, length - h * 0.4, h * inset, h * (1 - inset))))
    return out


def rect(ox, oy, dx, dy, ux, uy, a0, a1, b0, b1):
    return [(ox + dx * a + ux * b, oy + dy * a + uy * b) for a, b in ((a0, b0), (a1, b0), (a1, b1), (a0, b1))]


def segments(page):
    segs = []
    for d in page.get_drawings():
        for it in d["items"]:
            if it[0] == "l":
                segs.append((tuple(it[1]), tuple(it[2])))
            elif it[0] == "c":  # Bezier: control polygon is close enough for a candidate search
                pts = [tuple(p) for p in it[1:5]]
                segs += list(zip(pts, pts[1:]))
            elif it[0] == "re":
                r = it[1]
                c = [(r.x0, r.y0), (r.x1, r.y0), (r.x1, r.y1), (r.x0, r.y1)]
                segs += list(zip(c, c[1:] + c[:1]))
            elif it[0] == "qu":
                q = it[1]
                c = [tuple(q.ul), tuple(q.ur), tuple(q.lr), tuple(q.ll)]
                segs += list(zip(c, c[1:] + c[:1]))
    return segs


def project(poly, ax):
    v = [p[0] * ax[0] + p[1] * ax[1] for p in poly]
    return min(v), max(v)


def convex_hit(a, b):
    """Separating axis test for two convex polygons (a segment is a 2-point polygon)."""
    for poly in (a, b):
        n = len(poly)
        for i in range(n if n > 2 else 1):
            p, q = poly[i], poly[(i + 1) % n]
            ax = (q[1] - p[1], p[0] - q[0])
            if ax == (0, 0):
                continue
            a0, a1 = project(a, ax)
            b0, b1 = project(b, ax)
            if a1 <= b0 or b1 <= a0:
                return False
    return True


def bbox(poly, pad=0):
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    return pymupdf.Rect(min(xs) - pad, min(ys) - pad, max(xs) + pad, max(ys) + pad)


def check(page, inset, skip):
    tb = boxes(page, inset, skip)
    segs = segments(page)
    found = []
    for text, full, inner in tb:
        bb = bbox(inner)
        hits = [s for s in segs
                if not (max(s[0][0], s[1][0]) < bb.x0 or min(s[0][0], s[1][0]) > bb.x1
                        or max(s[0][1], s[1][1]) < bb.y0 or min(s[0][1], s[1][1]) > bb.y1)
                and convex_hit(inner, list(s))]
        if hits:
            found.append({"kind": "line", "text": text, "box": full, "hits": len(hits)})
    for i in range(len(tb)):
        for j in range(i + 1, len(tb)):
            if convex_hit(tb[i][2], tb[j][2]):
                found.append({"kind": "text", "text": tb[i][0] + " | " + tb[j][0], "box": tb[i][1] + tb[j][1], "hits": 1})
    return found, len(tb)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pdf")
    ap.add_argument("out_dir", nargs="?")
    ap.add_argument("--pages", default="all")
    ap.add_argument("--inset", type=float, default=0.15)
    ap.add_argument("--dpi", type=int, default=150)
    ap.add_argument("--all-text", action="store_true",
                    help="also check printed labels of the GOST title block (they touch cell borders in the SW format)")
    a = ap.parse_args()
    skip = frozenset() if a.all_text else TITLE
    doc = pymupdf.open(a.pdf)
    pages = range(len(doc)) if a.pages == "all" else [int(p) - 1 for p in a.pages.split(",")]
    out = Path(a.out_dir) if a.out_dir else None
    if out:
        out.mkdir(parents=True, exist_ok=True)
    report, k = [], 0
    for pi in pages:
        page = doc[pi]
        found, ntext = check(page, a.inset, skip)
        print(f"page {pi + 1}: texts {ntext}, conflicts {len(found)}")
        if ntext == 0:
            print("  no text in PDF (text exported as curves?) - check cannot run, look at the page")
        for f in found:
            r = bbox(f["box"])
            print(f"  {f['kind']:4} '{f['text']}' at {r.x0:.0f},{r.y0:.0f} pt, segments {f['hits']}")
            item = {"page": pi + 1, "kind": f["kind"], "text": f["text"], "rect_pt": [round(v, 1) for v in r]}
            if out:
                name = f"conflict_{k:02d}.png"
                page.get_pixmap(dpi=a.dpi, clip=bbox(f["box"], 25)).save(str(out / name))
                item["png"] = name
                k += 1
            report.append(item)
    if out:
        (out / "overlap.json").write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding="utf-8")
    print("total conflicts", len(report))


if __name__ == "__main__":
    main()
