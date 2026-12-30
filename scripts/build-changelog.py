#!/usr/bin/env python3
"""Isi site/rilis/index.html dari docs/releases/v*.md. Tanggal diambil dari tag git."""
import html
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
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
PAGE.write_text(before + START + "\n" + "\n".join(entries) + "\n    " + END + after, encoding="utf-8")
print(f"{len(versions)} rilis, terbaru {versions[0]}")
for version in sorted(notes.keys() - dates.keys()):
    print(f"Dilewati, belum ada tag: {version}")
