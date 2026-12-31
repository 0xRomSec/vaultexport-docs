#!/usr/bin/env bash
# Tell Bing and the other IndexNow search engines about every page in the sitemap.
# Run it once https://vaultexport.com answers, and again after each publish.
#
#   scripts/ping-indexnow.sh             check the live site, then submit
#   scripts/ping-indexnow.sh --dry-run   check the live site and submit nothing
#
# SITE=http://127.0.0.1:8000 checks another copy of the site and never submits.
set -euo pipefail
cd "$(dirname "$0")/.."

live=https://vaultexport.com
site=${SITE:-$live}
dry_run=false
[[ ${1:-} == --dry-run || $site != "$live" ]] && dry_run=true

die() { echo "error: $*" >&2; exit 1; }
get() { curl --silent --fail --max-time 20 "$@"; }

# The key is public by design: IndexNow reads it from the site to confirm who owns the domain.
shopt -s nullglob
keys=()
for f in *.txt; do [[ $f =~ ^[0-9a-f]{32}\.txt$ ]] && keys+=("${f%.txt}"); done
[[ ${#keys[@]} -eq 1 ]] || die "expected one IndexNow key file in $PWD, found ${#keys[@]}"
key=${keys[0]}

[[ $(get "$site/$key.txt") == "$key" ]] || die "$site/$key.txt does not serve the key. Is the domain live and the site published?"

mapfile -t urls < <(get "$site/sitemap.xml" | grep -oP '(?<=<loc>)[^<]+')
[[ ${#urls[@]} -gt 0 ]] || die "no pages in $site/sitemap.xml"

for url in "${urls[@]}"; do
  code=$(curl --silent --output /dev/null --max-time 20 --write-out '%{http_code}' "${url/#$live/$site}") || true
  [[ $code == 200 ]] || die "$url answers $code instead of 200"
  echo "ok  $url"
done

if $dry_run; then
  echo "Checked ${#urls[@]} pages. Nothing was submitted."
  exit 0
fi

body=$(printf '%s\n' "${urls[@]}" | jq --raw-input . | jq --slurp --arg key "$key" --arg live "$live" \
  '{host: ($live | ltrimstr("https://")), key: $key, keyLocation: "\($live)/\($key).txt", urlList: .}')
code=$(curl --silent --output /dev/null --max-time 30 --write-out '%{http_code}' \
  --header 'Content-Type: application/json; charset=utf-8' --data "$body" https://api.indexnow.org/indexnow) || true

case $code in
  200 | 202) echo "Submitted ${#urls[@]} pages (HTTP $code)." ;;
  403) die "IndexNow could not verify the key file (HTTP 403)" ;;
  422) die "IndexNow says the pages do not match the domain or the key (HTTP 422)" ;;
  429) die "too many submissions, try again later (HTTP 429)" ;;
  *) die "IndexNow answered HTTP $code" ;;
esac
