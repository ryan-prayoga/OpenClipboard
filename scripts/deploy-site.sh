#!/bin/bash
# Kirim landing page (site/) ke VPS. Konfigurasi Caddy ada di deploy/openclipboard.caddy.
set -euo pipefail

HOST="${DEPLOY_HOST:-sshvpsoraclegue}"
TARGET="/var/www/openclipboard.ryanprayoga.dev/"
cd "$(dirname "$0")/.."

python3 scripts/build-changelog.py
rsync -rltz --delete --exclude='.DS_Store' -e ssh site/ "$HOST:$TARGET"

for domain in openclipboard.ryanprayoga.dev openclipboard.dibuatryan.com; do
  for path in / /rilis/ /masukan/ /styles.css /site.js /demo.js /masukan/masukan.js; do
    file="site$path"
    [[ "$path" == */ ]] && file="${file}index.html"
    # Cloudflare membuang komentar email_off saat mengirim halaman.
    if ! curl -fsS --max-time 20 "https://$domain$path" | cmp -s - <(sed -E 's/<!--\/?email_off-->//g' "$file"); then
      echo "Beda dengan berkas lokal atau gagal dibuka: https://$domain$path" >&2
      exit 1
    fi
  done
  echo "OK https://$domain"
done
