"use strict";
// Dipakai di semua halaman.
(() => {
const $ = (selector, root = document) => root.querySelector(selector);

// Halaman yang sama dipakai di dua domain. Footer mengarah ke domain yang sedang dibuka.
if (location.hostname.endsWith(".dibuatryan.com")) {
  const home = $("[data-home]");
  home.href = "https://dibuatryan.com";
  $("span", home).textContent = "dibuatryan.com";
}

/* Tautan DMG terbaru. Kalau gagal, tombol tetap membuka halaman rilis. */
fetch("https://api.github.com/repos/ryan-prayoga/OpenClipboard/releases/latest")
  .then((response) => (response.ok ? response.json() : Promise.reject(response.status)))
  .then((release) => {
    const dmg = release.assets.find((asset) => asset.name.endsWith("-arm64.dmg"));
    if (!dmg?.browser_download_url.startsWith("https://github.com/ryan-prayoga/OpenClipboard/releases/")) return;
    const size = (dmg.size / 1e6).toLocaleString("id-ID", { maximumFractionDigits: 1 });
    for (const link of document.querySelectorAll("[data-download]")) {
      link.href = dmg.browser_download_url;
      link.addEventListener("click", () => setTimeout(() => $("#pasang")?.scrollIntoView(), 400));
    }
    const label = $("[data-release]");
    if (!label) return;
    label.textContent = `di versi ${release.tag_name.replace(/^v/, "")} (${size} MB)`;
    label.classList.add("ready");
  })
  .catch(() => {});
})();
