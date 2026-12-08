#!/usr/bin/env python3
"""Write the comic fixtures under Tests/DuoReaderCoreTests/Fixtures.

The pictures are drawn here. Nothing in that folder is a third-party book.
ZIP, tar, PDF, and EPUB are written with the Python standard library.
Regenerating the pictures needs Pillow, and the HEIC page needs heif-enc.
7z uses the 7z binary. RAR uses the rar binary (RAR 6.24 wrote the committed
archives). Those tools are not linked into the app. CI runs the committed
fixtures and does not regenerate them.
"""

import io
import shutil
import struct
import subprocess
import tarfile
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "Tests" / "DuoReaderCoreTests" / "Fixtures"
WHEN = (2026, 1, 1, 0, 0, 0)


def page(path, bands, label):
    image = Image.new("RGB", (400, 600), bands[0])
    draw = ImageDraw.Draw(image)
    height = 600 // len(bands)
    for index, color in enumerate(bands):
        draw.rectangle((0, index * height, 399, (index + 1) * height - 1), fill=color)
    draw.rectangle((24, 24, 375, 575), outline=(0, 0, 0), width=8)
    draw.rectangle((48, 80, 351, 520), fill=(255, 255, 255))
    draw.text((70, 260), label, fill=(0, 0, 0))
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.suffix == ".png":
        image.save(path, format="PNG")
    elif path.suffix == ".webp":
        image.save(path, format="WEBP")
    else:
        image.save(path, format="JPEG", quality=85)


def zip_bytes(entries, compression=zipfile.ZIP_DEFLATED):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for name, payload in entries:
            info = zipfile.ZipInfo(name, date_time=WHEN)
            info.compress_type = compression
            if name.endswith("/"):
                info.external_attr = 0o40755 << 16
            archive.writestr(info, payload)
    return buffer.getvalue()


def write_zip(path, entries):
    path.write_bytes(zip_bytes(entries))


def epub(path, layout, spine):
    opf_items = []
    spine_refs = []
    files = []
    for index, (href, media, payload) in enumerate(spine):
        item_id = f"id{index}"
        opf_items.append(f'<item id="{item_id}" href="{href}" media-type="{media}"/>')
        spine_refs.append(f'<itemref idref="{item_id}"/>')
        files.append((f"OEBPS/{href}", payload))
    layout_meta = ""
    if layout == "pre-paginated":
        layout_meta = '<meta property="rendition:layout">pre-paginated</meta>'
    elif layout == "reflowable":
        layout_meta = '<meta property="rendition:layout">reflowable</meta>'
    opf = f"""<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">sample</dc:identifier>
    <dc:title>Sample</dc:title>
    {layout_meta}
  </metadata>
  <manifest>
    {"".join(opf_items)}
  </manifest>
  <spine>
    {"".join(spine_refs)}
  </spine>
</package>
"""
    container = """<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
"""
    entries = [("mimetype", b"application/epub+zip"), ("META-INF/container.xml", container.encode())]
    entries.append(("OEBPS/content.opf", opf.encode()))
    entries.extend(files)
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for name, payload in entries:
            info = zipfile.ZipInfo(name, date_time=WHEN)
            info.compress_type = zipfile.ZIP_STORED if name == "mimetype" else zipfile.ZIP_DEFLATED
            archive.writestr(info, payload)
    path.write_bytes(buffer.getvalue())


def pdf(path):
    def stream(body):
        data = body.encode("ascii")
        return f"<< /Length {len(data)} >>\nstream\n".encode("ascii") + data + b"\nendstream"

    page1 = stream("1 0 0 rg 0 0 400 600 re f 0 0 1 rg 0 300 400 300 re f 0 0 0 rg 30 30 340 540 re S BT /F1 36 Tf 80 280 Td (Page 1) Tj ET")
    page2 = stream("0 0.6 0 rg 0 0 400 600 re f 0.4 0 0.6 rg 0 0 400 200 re f 0 0 0 rg 30 30 340 540 re S BT /F1 36 Tf 80 280 Td (Page 2) Tj ET")
    objects = []
    objects.append(b"1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n")
    objects.append(b"2 0 obj << /Type /Pages /Count 2 /Kids [3 0 R 4 0 R] >> endobj\n")
    objects.append(
        b"3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] "
        b"/Resources << /Font << /F1 << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> >> "
        b"/Contents 5 0 R >> endobj\n"
    )
    objects.append(
        b"4 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] "
        b"/Resources << /Font << /F1 << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> >> "
        b"/Contents 6 0 R >> endobj\n"
    )
    objects.append(b"5 0 obj " + page1 + b" endobj\n")
    objects.append(b"6 0 obj " + page2 + b" endobj\n")
    out = bytearray(b"%PDF-1.4\n")
    offsets = [0]
    for obj in objects:
        offsets.append(len(out))
        out += obj
    xref = len(out)
    out += f"xref\n0 {len(offsets)}\n".encode("ascii")
    out += b"0000000000 65535 f \n"
    for offset in offsets[1:]:
        out += f"{offset:010d} 00000 n \n".encode("ascii")
    out += (
        f"trailer << /Size {len(offsets)} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode("ascii")
    )
    path.write_bytes(out)


def main():
    if OUT.exists():
        shutil.rmtree(OUT)
    work = OUT / "_build"
    work.mkdir(parents=True)
    colors = {
        "one": ((220, 40, 40), (30, 70, 200), (240, 200, 40)),
        "two": ((20, 150, 70), (120, 40, 160), (240, 120, 20)),
        "three": ((20, 180, 190), (20, 20, 20), (230, 230, 230)),
    }
    page(work / "page1.jpg", colors["one"], "Page 1")
    page(work / "page2.jpg", colors["two"], "Page 2")
    page(work / "page3.jpg", colors["three"], "Page 3")
    page(work / "page10.jpg", colors["one"], "Page 10")
    page(work / "page1.png", colors["one"], "PNG 1")
    page(work / "page2.png", colors["two"], "PNG 2")
    page(work / "page10.png", colors["three"], "PNG 10")
    page(work / "secret.png", colors["two"], "dot")
    page(work / "cover.webp", colors["one"], "webp")
    page(work / "kanji.png", colors["three"], "kana")
    subprocess.check_call(["heif-enc", "-o", str(work / "still.heic"), str(work / "page1.png")], stdout=subprocess.DEVNULL)

    write_zip(OUT / "screen.cbz", [
        ("page1.jpg", (work / "page1.jpg").read_bytes()),
        ("page2.jpg", (work / "page2.jpg").read_bytes()),
        ("page3.jpg", (work / "page3.jpg").read_bytes()),
    ])
    write_zip(OUT / "mixed.cbz", [
        (".secret.png", (work / "secret.png").read_bytes()),
        ("chapters/01/page1.png", (work / "page1.png").read_bytes()),
        ("chapters/01/page2.png", (work / "page2.png").read_bytes()),
        ("chapters/01/page10.png", (work / "page10.png").read_bytes()),
        ("nested/ページ.jpg", (work / "page2.jpg").read_bytes()),
        ("page1.jpg", (work / "page1.jpg").read_bytes()),
        ("page2.jpg", (work / "page2.jpg").read_bytes()),
        ("Page3.jpg", (work / "page3.jpg").read_bytes()),
        ("page10.jpg", (work / "page1.jpg").read_bytes()),
        ("photos/cover.webp", (work / "cover.webp").read_bytes()),
        ("photos/still.heic", (work / "still.heic").read_bytes()),
        ("__MACOSX/page0.jpg", b"junk"),
        ("ComicInfo.xml", b"<ComicInfo/>"),
        ("readme.txt", b"notes"),
        ("notes/", b""),
    ])
    write_zip(OUT / "junk.cbz", [
        ("__MACOSX/page0.jpg", (work / "page1.jpg").read_bytes()),
        ("ComicInfo.xml", b"<ComicInfo/>"),
    ])
    (OUT / "corrupt.cbz").write_bytes((OUT / "screen.cbz").read_bytes()[:80])
    (OUT / "empty.zip").write_bytes(struct.pack("<IHHHHIIH", 0x06054B50, 0, 0, 0, 0, 0, 0, 0))

    folder = OUT / "screen-folder"
    page(folder / "page1.png", colors["one"], "Folder 1")
    page(folder / "page2.png", colors["two"], "Folder 2")
    page(folder / "nested" / "page3.png", colors["three"], "Folder 3")
    (folder / "readme.txt").write_text("not a page\n", encoding="utf-8")

    with tarfile.open(OUT / "screen.cbt", "w", format=tarfile.USTAR_FORMAT) as archive:
        for name in ("page2.jpg", "page10.jpg", "page1.jpg"):
            archive.add(work / name, arcname=name)
        info = tarfile.TarInfo("nested/ページ.jpg")
        payload = (work / "page3.jpg").read_bytes()
        info.size = len(payload)
        archive.addfile(info, io.BytesIO(payload))
        archive.addfile(tarfile.TarInfo("notes.txt"), io.BytesIO(b"skip"))

    pdf(OUT / "screen.pdf")
    epub(OUT / "screen.epub", "pre-paginated", [
        ("images/z-last.jpg", "image/jpeg", (work / "page1.jpg").read_bytes()),
        ("nav.xhtml", "application/xhtml+xml", b"<html xmlns='http://www.w3.org/1999/xhtml'><body>nav</body></html>"),
        ("images/a-first.jpg", "image/jpeg", (work / "page2.jpg").read_bytes()),
    ])
    epub(OUT / "reflow.epub", "reflowable", [
        ("chapter.xhtml", "application/xhtml+xml", b"<html xmlns='http://www.w3.org/1999/xhtml'><body>words</body></html>"),
    ])

    rar = shutil.which("rar")
    seven = shutil.which("7z")
    if rar is None or seven is None:
        raise SystemExit("rar and 7z must be on PATH to regenerate CBR and CB7 fixtures")
    subprocess.check_call(
        [rar, "a", "-ma5", "-m1", "-ep", str(OUT / "screen.cbr"), "page1.jpg", "page2.jpg"],
        cwd=work,
        stdout=subprocess.DEVNULL,
    )
    subprocess.check_call(
        [rar, "a", "-ma4", "-m1", "-s", "-ep", str(OUT / "solid.cbr"), "page1.jpg", "page2.jpg", "page3.jpg"],
        cwd=work,
        stdout=subprocess.DEVNULL,
    )
    subprocess.check_call(
        [seven, "a", "-mx=1", "-bso0", "-y", str(OUT / "screen.cb7"), "page1.jpg", "page2.jpg"],
        cwd=work,
        stdout=subprocess.DEVNULL,
    )
    shutil.rmtree(work)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
