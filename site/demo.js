"use strict";
// Demo popup OpenClipboard. Semua klip hanya ada di memori halaman ini.
(() => {
const $ = (selector, root = document) => root.querySelector(selector);
const isMac = /Mac|iPhone|iPad/.test(navigator.platform);
const coarse = matchMedia("(pointer: coarse)").matches;
const note = $("#note");

const svg = (size, body, width = 2.2) =>
  `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;
const ICON = {
  search: svg(17, '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.500 15.500 5 5"/>'),
  filter: svg(18, '<path d="M4 7h16M7 12h10M10 17h4"/>'),
  dots: svg(18, '<path d="M5 12h.01M12 12h.01M19 12h.01"/>', 3.4),
  clock: svg(15, '<circle cx="12" cy="12" r="8.500"/><path d="M12 7.500V12l-3 1.500"/>'),
  text: svg(18, '<path d="M4 6h11M4 10.500h16M4 15h9M4 19h13"/>'),
  link: svg(18, '<path d="M10 14a4.500 4.500 0 0 0 6.400 0l3-3A4.500 4.500 0 0 0 13 4.600l-1.200 1.200"/><path d="M14 10a4.500 4.500 0 0 0-6.400 0l-3 3A4.500 4.500 0 0 0 11 19.400l1.200-1.200"/>'),
  pin: svg(14, '<path d="M8.500 3.500h7l-1 6 3 3.500h-11l3-3.500Z"/><path d="M12 13v7.500"/>', 2),
};
const TABS = [
  { id: "", name: "Riwayat" },
  { id: "referensi", name: "Referensi", color: "#409cff" },
  { id: "catatan", name: "Catatan", color: "#ffd60a" },
];
const KINDS = { "": "Semua jenis", text: "Teks", link: "Tautan", color: "Warna", image: "Gambar" };

let serial = 0;
const makeClip = (content, extra = {}) => ({ id: ++serial, kind: kindOf(content), content, used: Date.now(), ...extra });
function kindOf(text) {
  if (/^https?:\/\/\S+$/i.test(text)) return "link";
  if (/^#(?:[\da-f]{3}|[\da-f]{6})$/i.test(text)) return "color";
  return "text";
}
const ago = (minutes) => Date.now() - minutes * 60000;
let clips = [
  makeClip("Jl. Melati No. 12, Bandung", { used: ago(1), pinned: true, tab: "catatan" }),
  makeClip("assets/icon-256.png", { kind: "image", size: "1024 × 1024", used: ago(3) }),
  makeClip("https://example.com/panduan", { used: ago(6), tab: "referensi" }),
  makeClip("#748AF2", { used: ago(9) }),
  makeClip("Rapat desain, Kamis pukul 10.00", { used: ago(14), tab: "catatan" }),
  makeClip("Bawa contoh ikon untuk dibahas", { used: ago(15) }),
  makeClip("Invoice 2048 jatuh tempo Jumat", { used: ago(22) }),
];
let deleted = null;
const state = { tab: "", kind: "", selected: 0, target: false, flip: false };

const popup = document.createElement("div");
popup.className = "popup";
popup.hidden = true;
popup.setAttribute("role", "dialog");
popup.setAttribute("aria-label", "Demo riwayat OpenClipboard");
popup.innerHTML = `
  <div class="search">
    <label class="field">${ICON.search}<input type="text" placeholder="Cari klip" aria-label="Cari klip" role="combobox" aria-expanded="true" aria-controls="clips" aria-autocomplete="list" autocomplete="off" autocapitalize="off" spellcheck="false"></label>
    <button type="button" class="round" data-menu="filter" aria-label="Filter jenis" aria-haspopup="menu">${ICON.filter}</button>
    <button type="button" class="round" data-menu="actions" aria-label="Tindakan klip" aria-haspopup="menu">${ICON.dots}</button>
  </div>
  <div class="well">
    <div class="tabs" role="group" aria-label="Koleksi"></div>
    <ul class="list" id="clips" role="listbox" aria-label="Klip"></ul>
  </div>`;
document.body.append(popup);
const input = $("input", popup);
const list = $(".list", popup);
const tabs = $(".tabs", popup);
const caret = document.createElement("div");
caret.className = "caret";
caret.hidden = true;
document.body.append(caret);

for (const tab of TABS) {
  const button = document.createElement("button");
  button.type = "button";
  button.dataset.tabId = tab.id;
  button.innerHTML = tab.color ? `<span class="dot" style="background:${tab.color}"></span>` : ICON.clock;
  button.append(tab.name);
  tabs.append(button);
}

/* Riwayat */
const title = (clip) => (clip.kind === "image" ? "Gambar" : clip.content.replace(/\s+/g, " ").trim());
const time = (clip) => new Date(clip.used).toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" }).replace(":", ".");
function detail(clip) {
  if (clip.kind === "image") return clip.size;
  const count = `${[...clip.content].length} karakter`;
  if (clip.kind === "link") {
    try { return `${count} · ${new URL(clip.content).hostname}`; } catch { return count; }
  }
  return `${count} · ${KINDS[clip.kind]}`;
}
function visible() {
  const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
  return clips
    .filter((clip) => (!state.tab || clip.tab === state.tab) && (!state.kind || clip.kind === state.kind))
    .filter((clip) => {
      const text = (clip.kind === "image" ? "gambar" : clip.content).toLowerCase();
      return words.every((word) => text.includes(word));
    })
    .sort((a, b) => b.used - a.used);
}
const current = () => visible().find((clip) => clip.id === state.selected);

function thumb(clip) {
  const box = document.createElement("span");
  box.className = `thumb ${clip.kind}`;
  if (clip.kind === "color") box.style.background = clip.content;
  else if (clip.kind === "image") box.append(picture(clip));
  else box.innerHTML = ICON[clip.kind];
  return box;
}
function picture(clip) {
  const image = new Image();
  image.src = clip.content;
  image.alt = "";
  if (clip.content.endsWith(".svg")) image.className = "cover";
  return image;
}
// Baris dipakai ulang supaya miniatur tidak dimuat lagi dan berkedip tiap kali daftar berubah.
const rowCache = new WeakMap();
function rowFor(clip) {
  let row = rowCache.get(clip);
  if (!row) {
    row = document.createElement("li");
    row.className = "row";
    row.id = `clip-${clip.id}`;
    row.setAttribute("role", "option");
    row.innerHTML = '<span class="about"><b></b><span></span></span><span class="when"><time></time><span class="marks"></span></span>';
    row.prepend(thumb(clip));
    $("b", row).textContent = title(clip);
    $(".about span", row).textContent = detail(clip);
    rowCache.set(clip, row);
  }
  $("time", row).textContent = time(clip);
  const color = TABS.find((tab) => tab.id && tab.id === clip.tab)?.color;
  const marks = $(".marks", row);
  marks.hidden = !color && !clip.pinned;
  marks.innerHTML = (color ? `<span class="dot" style="background:${color}"></span>` : "") + (clip.pinned ? ICON.pin : "");
  return row;
}
function render() {
  const rows = visible();
  if (!rows.some((clip) => clip.id === state.selected)) state.selected = rows[0]?.id ?? 0;
  for (const button of tabs.children) button.setAttribute("aria-pressed", String(button.dataset.tabId === state.tab));
  $('[data-menu="filter"]', popup).dataset.on = String(Boolean(state.kind));
  list.replaceChildren(...rows.map(rowFor));
  if (!rows.length) {
    const empty = document.createElement("li");
    empty.className = "empty";
    empty.setAttribute("role", "presentation");
    empty.innerHTML = "<b>Tidak ada hasil</b><span>Coba kata kunci lain atau ubah filter jenis.</span>";
    list.append(empty);
  }
  select(state.selected);
}
function select(id) {
  state.selected = id;
  for (const row of list.querySelectorAll(".row")) {
    const on = row.id === `clip-${id}`;
    row.setAttribute("aria-selected", String(on));
    // Hanya menggulir daftar. scrollIntoView ikut menggulir halaman.
    if (on) {
      if (row.offsetTop < list.scrollTop + list.offsetTop) list.scrollTop = row.offsetTop - list.offsetTop;
      const bottom = row.offsetTop - list.offsetTop + row.offsetHeight;
      if (bottom > list.scrollTop + list.clientHeight) list.scrollTop = bottom - list.clientHeight;
    }
  }
  if (id) input.setAttribute("aria-activedescendant", `clip-${id}`);
  else input.removeAttribute("aria-activedescendant");
}
function remember(content, extra) {
  const same = clips.find((clip) => clip.content === content);
  if (same) same.used = Date.now();
  else clips.push(makeClip(content, extra));
  if (!popup.hidden) render();
}

/* Posisi dan kursor teks */
let range = document.createRange();
range.selectNodeContents(note);
range.collapse(false);
if (note.lastChild?.nodeType === Node.TEXT_NODE) range.setStart(note.lastChild, note.lastChild.length);
range.collapse(true);

document.addEventListener("selectionchange", () => {
  const selection = getSelection();
  if (selection.rangeCount && note.contains(selection.anchorNode)) range = selection.getRangeAt(0).cloneRange();
});
function caretBox() {
  const end = range.cloneRange();
  end.collapse(false);
  const rects = end.getClientRects();
  const box = rects[rects.length - 1];
  if (box) return { left: box.right, top: box.top, bottom: box.bottom };
  const paper = note.getBoundingClientRect();
  return { left: paper.left + 26, top: paper.top + 24, bottom: paper.top + 52 };
}
const noteVisible = () => {
  const { top, bottom } = note.getBoundingClientRect();
  return Math.min(bottom, innerHeight) - Math.max(top, 0) > 120;
};
function place() {
  const width = popup.offsetWidth;
  const height = popup.offsetHeight;
  const page = document.documentElement.clientWidth;
  let left = (page - width) / 2;
  let top = Math.max(16, (innerHeight - height) / 2);
  popup.classList.remove("up");
  if (state.target) {
    const box = caretBox();
    left = Math.max(16, Math.min(box.left - 28, page - width - 16));
    top = box.bottom + 10;
    if (state.flip && top + height > innerHeight - 8 && box.top - height - 10 > 8) {
      top = box.top - height - 10;
      popup.classList.add("up");
    }
    popup.style.setProperty("--ox", `${box.left - left}px`);
    caret.style.cssText = `left:${box.left + scrollX}px;top:${box.top + scrollY}px;height:${box.bottom - box.top}px`;
  }
  caret.hidden = !state.target;
  popup.style.left = `${left + scrollX}px`;
  popup.style.top = `${top + scrollY}px`;
}
function open({ tab = "", focus = true } = {}) {
  closeLayers();
  state.target = !focus || noteVisible();
  state.flip = focus;
  state.tab = tab;
  state.kind = "";
  state.selected = 0;
  input.value = "";
  popup.hidden = false;
  render();
  list.scrollTop = 0;
  place();
  if (focus && !coarse) input.focus({ preventScroll: true });
}
function close(refocus) {
  if (popup.hidden) return;
  closeLayers();
  popup.hidden = true;
  caret.hidden = true;
  if (!refocus) return;
  if (state.target && !coarse) {
    note.focus({ preventScroll: true });
    const selection = getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
  } else input.blur();
}

/* Tindakan */
async function toClipboard(clip) {
  if (clip.kind === "image") return false;
  try { await navigator.clipboard.writeText(clip.content); return true; } catch { return false; }
}
function paste(clip = current()) {
  if (!clip) return;
  clip.used = Date.now();
  if (!state.target) { close(true); return copy(clip); }
  const text = document.createTextNode(clip.kind === "image" ? "\u200b" : clip.content);
  range.deleteContents();
  range.insertNode(text);
  if (clip.kind === "image") {
    const image = picture(clip);
    image.className = "";
    image.alt = "Gambar yang ditempel dari riwayat";
    text.before(image);
  }
  range = document.createRange();
  range.setStart(text, text.length);
  range.collapse(true);
  close(true);
}
async function copy(clip = current()) {
  if (!clip) return;
  clip.used = Date.now();
  const copied = await toClipboard(clip);
  say(copied ? `Disalin. Tekan ${isMac ? "⌘V" : "Ctrl+V"} untuk menempel.` : clip.kind === "image" ? "Di demo, gambar hanya bisa ditempel ke catatan di atas." : "Browser menolak akses clipboard.");
  if (!popup.hidden) render();
}
function pin(clip = current()) {
  if (!clip) return;
  clip.pinned = !clip.pinned;
  render();
}
function remove(clip = current()) {
  if (!clip) return;
  const rows = visible();
  const next = rows[rows.indexOf(clip) + 1] ?? rows[rows.indexOf(clip) - 1];
  clips = clips.filter((item) => item !== clip);
  deleted = clip;
  state.selected = next?.id ?? 0;
  render();
  say(`Klip dihapus. ${isMac ? "⌘Z" : "Ctrl+Z"} untuk mengurungkan.`);
}
function restore() {
  clips.push(deleted);
  state.selected = deleted.id;
  deleted = null;
  render();
  say("Klip dipulihkan.");
}
function step(by) {
  const rows = visible();
  const index = rows.findIndex((clip) => clip.id === state.selected) + by;
  if (rows[index]) select(rows[index].id);
  if ($(".peek", popup)) { closeLayers(); peek(); }
}

/* Menu dan pratinjau */
function closeLayers() {
  for (const layer of popup.querySelectorAll(".menu, .peek")) layer.remove();
}
function peek() {
  const clip = current();
  if (!clip) return;
  const layer = document.createElement("div");
  layer.className = "peek";
  layer.setAttribute("role", "status");
  if (clip.kind === "image") {
    const image = picture(clip);
    image.alt = `Pratinjau gambar ${clip.size}`;
    layer.append(image);
  } else if (clip.kind === "color") {
    layer.innerHTML = '<div class="swatch"><span></span></div>';
    layer.firstChild.style.background = clip.content;
    $("span", layer).textContent = clip.content;
  } else layer.textContent = clip.content;
  popup.append(layer);
}
function menu(kind, viaKeyboard) {
  const wasOpen = $(`.menu[data-kind="${kind}"]`, popup);
  closeLayers();
  if (wasOpen) return;
  const clip = current();
  if (kind === "actions" && !clip) return;
  const items = kind === "filter"
    ? Object.entries(KINDS).map(([id, name]) => [name, () => { state.kind = id; render(); }, state.kind === id ? "✓" : ""])
    : [["Tempel", paste, "Enter"], ["Salin", copy, "⌘C"], ["Pratinjau", peek, "Spasi"], [clip.pinned ? "Lepas sematan" : "Sematkan", pin, "⌘P"], ["Hapus", remove, "⌫"]];
  const layer = document.createElement("div");
  layer.className = "menu";
  layer.dataset.kind = kind;
  layer.setAttribute("role", "menu");
  for (const [name, run, key] of items) {
    const button = document.createElement("button");
    button.type = "button";
    button.setAttribute("role", "menuitem");
    button.append(name);
    if (key) {
      const hint = document.createElement("kbd");
      hint.textContent = key;
      button.append(hint);
    }
    button.addEventListener("click", () => {
      closeLayers();
      if (!coarse) input.focus({ preventScroll: true });
      run();
    });
    layer.append(button);
  }
  popup.append(layer);
  if (viaKeyboard) layer.firstChild.focus();
}

/* Peristiwa */
popup.addEventListener("keydown", (event) => {
  if (event.isComposing) return;
  const command = event.metaKey || event.ctrlKey;
  const key = event.key.toLowerCase();
  const open = $(".menu", popup);
  const handle = (action) => { event.preventDefault(); action(); };

  if (event.key === "Escape") {
    return handle(() => {
      if ($(".menu, .peek", popup)) { closeLayers(); input.focus({ preventScroll: true }); } else close(true);
    });
  }
  if (open && /^Arrow(Up|Down)$/.test(event.key)) {
    const items = [...open.children];
    const index = items.indexOf(document.activeElement) + (event.key === "ArrowDown" ? 1 : -1);
    return handle(() => items[(index + items.length) % items.length].focus());
  }
  if (command && !event.shiftKey && !event.altKey) {
    if (key === "p") return handle(pin);
    if (key === "k") return handle(() => menu("actions", true));
    if (key === "z" && deleted && !input.value) return handle(restore);
    if (key === "c" && input.selectionStart === input.selectionEnd) return handle(copy);
  }
  if (event.target !== input || command) return;
  if (event.key === "ArrowDown") handle(() => step(1));
  else if (event.key === "ArrowUp") handle(() => step(-1));
  else if (event.key === "Enter") handle(() => paste());
  else if (event.key === " " && !input.value) handle(() => ($(".peek", popup) ? closeLayers() : peek()));
  else if (event.key === "Backspace" && !input.value && !event.repeat) handle(() => { closeLayers(); remove(); });
});
input.addEventListener("input", () => { closeLayers(); state.selected = 0; render(); });
tabs.addEventListener("click", (event) => {
  const button = event.target.closest("button");
  if (!button) return;
  closeLayers();
  state.tab = button.dataset.tabId;
  state.selected = 0;
  render();
});
for (const button of popup.querySelectorAll("[data-menu]")) {
  button.addEventListener("click", (event) => menu(button.dataset.menu, event.detail === 0));
}
const clipAt = (event) => clips.find((clip) => `clip-${clip.id}` === event.target.closest(".row")?.id);
list.addEventListener("click", (event) => {
  const clip = clipAt(event);
  if (!clip) return;
  select(clip.id);
  if (coarse) paste(clip);
  else input.focus({ preventScroll: true });
});
list.addEventListener("dblclick", (event) => {
  const clip = clipAt(event);
  if (clip && !coarse) paste(clip);
});
document.addEventListener("pointerdown", (event) => {
  if (!popup.contains(event.target) && !event.target.closest("[data-open]")) close(false);
});
document.addEventListener("keydown", (event) => {
  if (!event.shiftKey || !(event.metaKey || event.ctrlKey) || event.altKey || event.key.toLowerCase() !== "v") return;
  event.preventDefault();
  if (!popup.hidden && popup.contains(document.activeElement)) close(true);
  else open();
});
for (const button of document.querySelectorAll("[data-open]")) {
  button.addEventListener("click", () => open({ tab: button.dataset.tab }));
}

const hint = `Masuk ke riwayat demo. ${coarse ? "Buka demonya di atas." : `Tekan ${isMac ? "⌘⇧V" : "Ctrl+Shift+V"} untuk melihatnya.`}`;
document.addEventListener("copy", () => {
  if (popup.contains(document.activeElement)) return;
  const text = getSelection().toString().replace(/\u200b/g, "").trim();
  if (!text) return;
  remember(text.slice(0, 5000));
  say(hint);
});
for (const button of document.querySelectorAll("[data-clip], [data-image]")) {
  button.addEventListener("click", () => {
    const { clip, image, size } = button.dataset;
    if (image) remember(image, { kind: "image", size });
    else {
      remember(clip);
      navigator.clipboard?.writeText(clip).catch(() => {});
    }
    say(hint);
    button.classList.add("done");
    clearTimeout(button.timer);
    button.timer = setTimeout(() => button.classList.remove("done"), 1600);
  });
}

// Tempelan dari luar masuk sebagai teks polos supaya format asing tidak ikut.
note.addEventListener("paste", (event) => {
  event.preventDefault();
  document.execCommand("insertText", false, event.clipboardData.getData("text/plain"));
});
note.addEventListener("drop", (event) => event.preventDefault());

const toast = $("#toast");
let toastTimer;
function say(message) {
  toast.textContent = message;
  toast.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove("show"), 3200);
}

if (!isMac) $("[data-keys]").textContent = "Ctrl+Shift+V";
open({ focus: false });
// Tinggi teks di atas catatan bisa berubah saat nomor versi dimuat atau layar diputar.
const follow = new ResizeObserver(() => { if (!popup.hidden && state.target) place(); });
follow.observe(document.body);
follow.observe($(".pitch"));
})();
