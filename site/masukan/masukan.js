"use strict";
// Menyusun pesan lalu membuka aplikasi email atau GitHub. Tidak ada yang dikirim dari halaman ini.
(() => {
const $ = (selector) => document.querySelector(selector);
const form = $("form");
const message = $("#pesan");
const error = $("#galat");
const status = $("#status");
// Alamatnya mengikuti domain yang sedang dibuka, sama seperti tautan di footer.
const EMAIL = location.hostname.endsWith(".dibuatryan.com")
  ? "developer@dibuatryan.com"
  : "developer@ryanprayoga.dev";
const HINTS = {
  Saran: "Fitur apa yang kamu butuhkan, dan dipakai untuk apa?",
  Masalah: "Apa yang kamu lakukan, apa yang terjadi, dan seharusnya bagaimana?",
  Pertanyaan: "Apa yang ingin kamu tanyakan?",
};
const kind = () => form.elements.jenis.value;

function refresh() {
  $("#bantuan").textContent = HINTS[kind()];
  $("#perangkat").hidden = kind() !== "Masalah";
}
function clearError() {
  error.textContent = "";
  message.removeAttribute("aria-invalid");
}

form.noValidate = true;
$('[data-via="email"]').hidden = false;
$("[data-email]").href = `mailto:${EMAIL}`;
$("[data-email]").textContent = EMAIL;
for (const radio of form.elements.jenis) radio.addEventListener("change", refresh);
message.addEventListener("input", clearError);
refresh();

form.addEventListener("submit", (event) => {
  event.preventDefault();
  const text = message.value.trim();
  if (!text) {
    error.textContent = "Tulis pesannya dulu.";
    message.setAttribute("aria-invalid", "true");
    message.focus();
    return;
  }
  const device = kind() === "Masalah"
    ? [["Versi OpenClipboard", $("#versi")], ["Versi macOS", $("#macos")]]
        .filter(([, field]) => field.value.trim())
        .map(([label, field]) => `${label}: ${field.value.trim()}`)
    : [];
  const body = [text, device.join("\n")].filter(Boolean).join("\n\n");
  if (event.submitter?.dataset.via === "github") {
    const first = text.split("\n")[0];
    const title = `${kind()}: ${first.length > 70 ? `${first.slice(0, 70).trimEnd()}…` : first}`;
    status.textContent = "";
    window.open(`https://github.com/ryan-prayoga/OpenClipboard/issues/new?title=${encodeURIComponent(title)}&body=${encodeURIComponent(body)}`, "_blank", "noopener");
    return;
  }
  // Baris baru di tautan mailto harus CRLF.
  const lines = encodeURIComponent(body.replace(/\r?\n/g, "\r\n"));
  const link = document.createElement("a");
  link.href = `mailto:${EMAIL}?subject=${encodeURIComponent(`${kind()} untuk OpenClipboard`)}&body=${lines}`;
  link.click();
  status.textContent = `Aplikasi email tidak terbuka? Salin pesanmu, lalu kirim ke ${EMAIL}.`;
});
})();
