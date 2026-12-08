"""Render selected or all PDF pages into overview PNGs and tiled crops.

python pdf_check.py drawing.pdf out_dir [cols rows dpi] [--pages 1,3-5]
PyMuPDF is required for rendering. No automatic drafting or compliance judgement.
"""
import argparse
import json
from pathlib import Path


def positive(value):
    number = int(value)
    if number <= 0:
        raise argparse.ArgumentTypeError("value must be positive")
    return number


def page_numbers(spec, count):
    """Return sorted zero-based indices. Reject mistakes instead of omitting pages."""
    if spec == "all":
        return list(range(count))
    result = set()
    for item in spec.split(","):
        parts = item.strip().split("-")
        if len(parts) not in (1, 2) or not all(p.isdigit() for p in parts):
            raise ValueError("pages: use all, 1,3-5")
        first = int(parts[0])
        last = int(parts[-1])
        if first < 1 or first > last or last > count:
            raise ValueError(f"pages must be within 1..{count}, ascending ranges")
        result.update(range(first - 1, last))
    if not result:
        raise ValueError("no pages selected")
    return sorted(result)


def render(pdf, out, cols, rows, dpi, pages="all"):
    if min(cols, rows, dpi) <= 0:
        raise ValueError("cols, rows and dpi must be positive")
    import pymupdf

    pdf, out = Path(pdf).resolve(), Path(out).resolve()
    if out == pdf:
        raise ValueError("output must be a separate directory")
    with pymupdf.open(pdf) as document:
        selected = page_numbers(pages, len(document))
        if not selected:
            raise ValueError("PDF has no pages")
        out.mkdir(parents=True, exist_ok=True)
        manifest = {"source": str(pdf), "page_count": len(document),
                    "cols": cols, "rows": rows, "dpi": dpi, "pages": []}
        for index in selected:
            page = document[index]
            folder = out / f"page_{index + 1:03d}"
            folder.mkdir(exist_ok=True)
            page.get_pixmap(dpi=60).save(folder / "full.png")
            rect = page.rect
            width, height = rect.width / cols, rect.height / rows
            files = [str((folder / "full.png").relative_to(out))]
            for row in range(rows):
                for col in range(cols):
                    clip = pymupdf.Rect(rect.x0 + col * width, rect.y0 + row * height,
                                       rect.x0 + (col + 1) * width, rect.y0 + (row + 1) * height)
                    name = folder / f"z{row:02d}_{col:02d}.png"
                    page.get_pixmap(dpi=dpi, clip=clip).save(name)
                    files.append(str(name.relative_to(out)))
            manifest["pages"].append({
                "page": index + 1,
                "width_mm": rect.width * 25.4 / 72,
                "height_mm": rect.height * 25.4 / 72,
                "files": files,
            })
        (out / "manifest.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pdf", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("cols_pos", nargs="?", type=positive, default=3)
    parser.add_argument("rows_pos", nargs="?", type=positive, default=2)
    parser.add_argument("dpi_pos", nargs="?", type=positive, default=200)
    parser.add_argument("--cols", type=positive)
    parser.add_argument("--rows", type=positive)
    parser.add_argument("--dpi", type=positive)
    parser.add_argument("--pages", default="all")
    args = parser.parse_args()
    try:
        result = render(args.pdf, args.out, args.cols or args.cols_pos,
                        args.rows or args.rows_pos, args.dpi or args.dpi_pos, args.pages)
    except (ValueError, ImportError, OSError) as exc:
        parser.exit(1, f"PDF check failed: {exc}\n")
    print(f"Rendered {len(result['pages'])}/{result['page_count']} pages; manifest: {args.out / 'manifest.json'}")


if __name__ == "__main__":
    main()
