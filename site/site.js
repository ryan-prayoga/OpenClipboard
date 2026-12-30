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

// Setelah unduhan dimulai, tunjukkan cara pasangnya.
for (const link of document.querySelectorAll("[data-download]")) {
  link.addEventListener("click", () => setTimeout(() => $("#pasang")?.scrollIntoView(), 400));
}
})();
