#!/usr/bin/env python3
"""Perbarui halaman site/ dari rilis yang ada.

Catatan rilis diambil dari docs/releases/v*.md dan tanggalnya dari tag git. Tautan
unduh, versi, dan ukuran DMG diambil dari rilis GitHub versi terbaru.
"""
import html
import re
import subprocess
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOME = ROOT / "site/index.html"
PAGE = ROOT / "site/rilis/index.html"
REPO = "https://github.com/ryan-prayoga/OpenClipboard"
MONTHS = "Januari Februari Maret April Mei Juni Juli Agustus September Oktober November Desember".split()
START, END = "<!-- rilis:mulai -->", "<!-- rilis:selesai -->"
# Kalimat pemasangan yang berulang di tiap rilis. Halaman ini sudah punya tombol unduh.
REPEATED = re.compile(r"^(Rilis ini untuk|DMG tersedia untuk) Mac Apple Silicon dengan macOS 13 Ventura atau lebih baru\.")


def inline(text):
    text = html.escape(text, quote=True)
    text = re.sub(r"`([^`]+)`", r"<kbd>\1</kbd>", text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
    return re.sub(r"\[([^\]]+)\]\((https://[^)\s]+)\)", r'<a href="\2">\1</a>', text)


def body(markdown):
    out, items, skip = [], [], False

    def flush():
        if items:
            out.append("<ul>" + "".join(f"<li>{inline(item)}</li>" for item in items) + "</ul>")
            items.clear()

    for line in markdown.splitlines():
        line = line.strip()
        if line.startswith("## "):
            flush()
            skip = line == "## Unduh dan pasang"
            if not skip:
                out.append(f"<h3>{inline(line[3:])}</h3>")
        elif skip or not line or REPEATED.match(line) or line.startswith("[Lihat perubahan sejak"):
            continue
        elif line.startswith("- "):
            items.append(line[2:])
        else:
            flush()
            out.append(f"<p>{inline(line)}</p>")
    flush()
    return "\n        ".join(out)


tags = subprocess.run(
    ["git", "for-each-ref", "refs/tags", "--format=%(refname:short) %(creatordate:short)"],
    cwd=ROOT, check=True, capture_output=True, text=True,
).stdout.split("\n")
dates = dict(line.split() for line in tags if line)
notes = {path.stem: path for path in (ROOT / "docs/releases").glob("v*.md")}
versions = sorted(notes.keys() & dates.keys(), key=lambda v: [int(n) for n in v[1:].split(".")], reverse=True)
if not versions:
    raise SystemExit("Tidak ada catatan rilis yang punya tag git. Jalankan `git fetch --tags` dulu.")

latest = versions[0]
dmg = f"{REPO}/releases/download/{latest}/OpenClipboard-{latest[1:]}-arm64.dmg"
try:
    with urllib.request.urlopen(urllib.request.Request(dmg, method="HEAD"), timeout=20) as response:
        size = f"{int(response.headers['Content-Length']) / 1e6:.1f}".replace(".", ",")
except (urllib.error.URLError, TimeoutError) as error:
    raise SystemExit(f"DMG {latest} belum bisa diunduh ({error}). Tunggu build rilisnya selesai, lalu ulangi.")

entries = []
for version in versions:
    year, month, day = dates[version].split("-")
    links = f'<a href="{REPO}/releases/tag/{version}">Lihat di GitHub</a>'
    entries.append(f"""    <article id="{version}">
      <header>
        <h2><a href="#{version}">{version[1:]}</a></h2>
        <time datetime="{dates[version]}">{int(day)} {MONTHS[int(month) - 1]} {year}</time>
        {links}
      </header>
      <div>
        {body(notes[version].read_text(encoding="utf-8"))}
      </div>
    </article>""")

page = PAGE.read_text(encoding="utf-8")
before, rest = page.split(START)
_, after = rest.split(END)
pages = {
    PAGE: before + START + "\n" + "\n".join(entries) + "\n    " + END + after,
    HOME: HOME.read_text(encoding="utf-8"),
}
for path, text in pages.items():
    text, links = re.subn(r'(<a [^>]*data-download href=")[^"]*', rf"\g<1>{dmg}", text)
    if not links:
        raise SystemExit(f"Tombol unduh tidak ditemukan di {path}")
    pages[path] = text
pages[HOME], labels = re.subn(
    r"(<span data-release>)[^<]*", rf"\g<1>di versi {latest[1:]} ({size} MB)", pages[HOME]
)
if labels != 1:
    raise SystemExit(f"Label versi tidak ditemukan di {HOME}")
for path, text in pages.items():
    path.write_text(text, encoding="utf-8")
print(f"{len(versions)} rilis, terbaru {latest}, DMG {size} MB")
for version in sorted(notes.keys() - dates.keys()):
    print(f"Dilewati, belum ada tag: {version}")
