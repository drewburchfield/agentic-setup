#!/bin/bash
# Build the folder lists applied to Spotlight, Time Machine and Backblaze.
# Writes ~/.local/state/churnpaths/generated.txt as `path <folder>` lines, read by
# the `include` line in ~/.config/churnpaths/churn-paths.txt.
#
# Safety: writes atomically, and refuses to replace the previous list when the new
# one is much shorter (a failed or permission-blocked walk). churnpaths removes the
# entries it owns that drop off the list, so a short list would un-exclude folders.
# Override with CHURNPATHS_FORCE=1.
set -euo pipefail

H="$HOME"
STATE="${CHURNPATHS_STATE:-$H/.local/state/churnpaths}"
OUT="$STATE/generated.txt"
mkdir -p "$STATE"
RAW="$(mktemp "$STATE/raw.XXXXXX")"
NEW="$(mktemp "$STATE/new.XXXXXX")"
trap 'rm -f "$RAW" "$NEW" "${EXTRA_NEW:-}" "${SO_NEW:-}"' EXIT

[ -r "$H/dev" ] || { echo "cannot read $H/dev; aborting" >&2; exit 2; }

# 1. Fixed cache, package and tool folders.
for p in .cache go/pkg .npm Library/pnpm .pnpm-store .bun/install/cache .cargo/registry \
         .rustup/toolchains .m2/repository \
         .vscode/extensions .lmstudio/extensions .lmstudio/models .claude/plugins/marketplaces \
         .claude/plugins/cache .local/share/uv .rbenv pinokio/bin; do
  [ -d "$H/$p" ] && echo "$H/$p" >> "$RAW"
done
for d in "$H"/.codex-*/.tmp \
         "$H"/.claude-profiles/*/{plugins/cache,plugins/marketplaces,security/agent-sdk-venv,cache}; do
  [ -d "$d" ] && echo "$d" >> "$RAW"
done

# 2. Chromium/Electron app caches.
find "$H/Library/Application Support" -type d \
  \( -name Cache -o -name 'Code Cache' -o -name GPUCache -o -name 'Service Worker' \) \
  -prune -print 2>/dev/null >> "$RAW" || true

# 3. Dependency, build and cache folders elsewhere in home. Skips the folders macOS
#    privacy-protects for background jobs, so scheduled and manual runs agree.
find "$H" \( -path "$H/Library" -o -path "$H/Documents" -o -path "$H/Desktop" \
             -o -path "$H/Downloads" -o -path "$H/Pictures" -o -path "$H/Movies" \
             -o -path "$H/Music" -o -path "$H/.Trash" -o -name .git \) -prune -o \
  -type d \( -name node_modules -o -name site-packages -o -name .venv -o -name venv \
             -o -name __pycache__ -o -name .pytest_cache -o -name .mypy_cache -o -name .next \
             -o -name .nuxt -o -name .turbo -o -name .svelte-kit -o -name .gradle \
             -o -name .parcel-cache -o -name .angular -o -name .vite-cache -o -name .build \
             -o -name go-mod -o -name go-cache -o -name go-build -o -name pnpm-store \
             -o -name pnpm-home -o -name bower_components \
             -o -name .ruff_cache -o -name .tox -o -name .nox -o -name .eggs -o -name .nx \
             -o -name .expo -o -name .dart_tool -o -name DerivedData \
             -o -name .terraform -o -name .terragrunt-cache -o -name .ipynb_checkpoints \
             -o -name .output -o -name .vercel -o -name .astro \
             -o -name .docusaurus -o -name storybook-static \
             -o -name dist -o -name build -o -name out \
             -o -name coverage -o -name target -o -name .cache \
             -o \( -name Pods -path '*/ios/Pods' \) -o \( -name Build -path '*-derived/Build' \) \) \
  -prune -print 2>/dev/null >> "$RAW" || true

#    Left out on purpose because they hold state: .wrangler (local D1 and Durable
#    Object databases) and .swiftpm (Xcode workspace settings, registry config).

# 3b. Caches recognised by what they contain, whatever they are named:
#     - CACHEDIR.TAG: the cache-directory marker Cargo, uv, pip and others write.
#     - pyvenv.cfg: a Python virtual environment.
#     - cache/download/sumdb: a Go module cache (GOMODCACHE) under any name.
find "$H" \( -path "$H/Library" -o -path "$H/Documents" -o -path "$H/Desktop" \
             -o -path "$H/Downloads" -o -path "$H/Pictures" -o -path "$H/Movies" \
             -o -path "$H/Music" -o -path "$H/.Trash" -o -name .git -o -name node_modules \
             -o -name site-packages -o -name __pycache__ \) -prune -o \
  \( -type f \( -name CACHEDIR.TAG -o -name pyvenv.cfg \) -print \) -o \
  \( -type d -name sumdb -path '*/cache/download/sumdb' -print \) 2>/dev/null |
while IFS= read -r m; do
  case "$m" in
    */cache/download/sumdb) echo "${m%/cache/download/sumdb}" ;;
    *) dirname "$m" ;;
  esac
done >> "$RAW" || true

# 4. Filter and de-duplicate.
#    Build-style folders (dist, build, out, ...) must also pass a contents test, since
#    they can hold finished work.
#    Anything inside a "+" folder from spotlight-only.txt is dropped, so those
#    folders stay whole in backups.
/usr/bin/python3 -I - "$RAW" "$NEW" "${CHURNPATHS_CONF:-$H/.config/churnpaths}/spotlight-only.txt" <<'PY'
import glob, os, subprocess, sys
raw, new, so_src = sys.argv[1], sys.argv[2], sys.argv[3]
keep_whole = []
if os.path.exists(so_src):
    for line in open(so_src):
        line = line.strip()
        if line.startswith("+"):  # "+" marks a folder to back up whole
            keep_whole += [g + "/" for g in glob.glob(os.path.expanduser(line[1:].strip()))]
# Build-style names say "output", yet people also ship finished work from them. These
# count as recreatable only when git tracks nothing inside and they hold no documents,
# data, media or archives. A CACHEDIR.TAG settles it: the tool that made it says cache.
BUILD = {"build", "out", "target", "coverage", "dist", ".build", ".output"}
NEEDS_REPO = {"build", "out", "target", "coverage"}
WORK = {"pdf", "doc", "docx", "xls", "xlsx", "xlsm", "ppt", "pptx", "key", "pages",
        "numbers", "csv", "tsv", "parquet", "zip", "7z", "rar", "tgz", "dmg", "sqlite",
        "sqlite3", "duckdb", "ipynb", "mp4", "mov"}
def holds_work(p):
    for _, _, files in os.walk(p):
        if any("." in f and f.rsplit(".", 1)[1].lower() in WORK for f in files):
            return True
    return False
paths = sorted({l.rstrip("\n") for l in open(raw, encoding="utf-8", errors="replace") if l.strip()})
def ok(p):
    if p.count("/") < 3:
        return False  # never the home folder itself or anything above it
    name = os.path.basename(p)
    if name not in BUILD or os.path.exists(p + "/CACHEDIR.TAG"):
        return True
    r = subprocess.run(["git", "-C", p, "ls-files", "."], capture_output=True, text=True)
    if r.stdout.strip() or (r.returncode != 0 and name in NEEDS_REPO):
        return False
    return not holds_work(p)
kept = set()
out = []
for p in paths:
    parts = p.split("/")
    if any("/".join(parts[:i]) in kept for i in range(2, len(parts))):
        continue
    if (p + "/").startswith(tuple(keep_whole)):
        continue
    if not ok(p):
        continue
    kept.add(p)
    out.append(p)
with open(new, "w") as f:
    f.writelines(f"path {p}\n" for p in out)
print(len(out))
PY

n_new=$(wc -l < "$NEW" | tr -d ' ')
n_old=0; [ -f "$OUT" ] && n_old=$(wc -l < "$OUT" | tr -d ' ')
if [ "${CHURNPATHS_FORCE:-0}" != 1 ] && [ "$n_old" -gt 0 ] && [ "$n_new" -lt $(( n_old * 8 / 10 )) ]; then
  echo "new list has $n_new folders, previous had $n_old (>20% drop); keeping previous list" >&2
  exit 3
fi
mv "$NEW" "$OUT"
echo "generated $n_new folders (previous $n_old)"

# 5. Folders Backblaze's own pattern rules don't already cover. The root job hands
#    these to churnpaths' marked block in Backblaze's editable XML. Rules inside that
#    block are ignored here, so the list doesn't shrink after it is applied.
EXTRA="$STATE/backblaze-extra.txt"
EXTRA_NEW="$(mktemp "$STATE/extra.XXXXXX")"
/usr/bin/python3 -I - "$OUT" "$EXTRA_NEW" <<'PY'
import re, sys
B = "/Library/Backblaze.bzpkg/bzdata/"
src, dst = sys.argv[1], sys.argv[2]
def read(p):
    return open(p, encoding="utf-8", errors="replace").read()
editable = re.sub(r"<!-- churnpaths managed folders v1 BEGIN -->.*?<!-- churnpaths managed folders v1 END -->",
                  "", read(B + "bzexcluderules_editable.xml"), flags=re.S)
rules = []
for txt in (read(B + "bzexcluderules_mandatory.xml"), editable):
    for m in re.finditer(r"<excludefname_rule\b([^>]*)/?>", txt):
        a = dict(re.findall(r'(\w+)="([^"]*)"', m.group(1)))
        if a.get("plat") in ("mac", "*"):
            rules.append(tuple(a.get(k, "*").lower() for k in
                ("skipFirstCharThenStartsWith", "contains_1", "contains_2", "doesNotContain", "endsWith", "hasFileExtension")))
info = read(B + "bzinfo.xml")
dirf = sorted(((d.lower(), w) for d, w in re.findall(r'<bzdirfilter dir="([^"]*)" whichfiles="([^"]*)"', info)),
              key=lambda x: -len(x[0]))
def covered(folder):
    lp = (folder + "/x").lower()
    for d, w in dirf:
        if lp.startswith(d):
            if w == "none":
                return True
            break
    s = lp[1:]
    for sw, c1, c2, dn, ew, he in rules:
        if he != "*" or ew != "*":
            continue  # extension/suffix rules never cover a whole folder
        if (sw == "*" or s.startswith(sw)) and (c1 == "*" or c1 in lp) and (c2 == "*" or c2 in lp) and (dn == "*" or dn not in lp):
            return True
    return False
lines = [l for l in open(src) if l.startswith("path ")]
extra = [l for l in lines if not covered(l[5:].rstrip("\n"))]
open(dst, "w").writelines(extra)
print(f"backblaze extra: {len(extra)} of {len(lines)} folders not covered by pattern rules")
PY
mv "$EXTRA_NEW" "$EXTRA"

# 6. Spotlight-only folders: noise not worth searching, yet not safe to drop from
#    backups (worktrees with uncommitted work, evidence captures, vendored clones).
#    Globs come from spotlight-only.txt. The root job adds these to Spotlight only;
#    Time Machine and Backblaze never see this list.
SO_SRC="${CHURNPATHS_CONF:-$H/.config/churnpaths}/spotlight-only.txt"
SO="$STATE/spotlight-only.generated.txt"
SO_NEW="$(mktemp "$STATE/so.XXXXXX")"
{
  if [ -f "$SO_SRC" ]; then
    while IFS= read -r line; do
      case "$line" in ''|'#'*) continue ;; esac
      line="${line#+}"; line="${line# }"
      pat="${line/#\~/$H}"
      for d in $pat; do
        [ -d "$d" ] && [ ! -L "$d" ] && echo "path $d"
      done
    done < "$SO_SRC"
  fi
  # Fetch caches, embedding caches and archived worktree evidence under ~/dev.
  find "$H/dev" \( -name .git -o -name node_modules -o -name '.*' \) -prune -o \
    -type d \( -name cache -o -name worktree-evidence -o -name embeddings_cache \) -prune -print 2>/dev/null |
    sed 's/^/path /'
} | /usr/bin/python3 -I -c '
import os, subprocess, sys
gen = {l[5:].rstrip("\n") for l in open(sys.argv[1]) if l.startswith("path ")}
kept = set()
for p in sorted({l[5:].rstrip("\n") for l in sys.stdin if l.startswith("path ")}):
    parts = p.split("/")
    if any("/".join(parts[:i]) in gen or "/".join(parts[:i]) in kept for i in range(2, len(parts) + 1)):
        continue  # already listed, or inside a listed folder
    if os.path.basename(p) == "cache":
        # A folder named cache counts only when git tracks nothing in it.
        r = subprocess.run(["git", "-C", p, "ls-files", "."], capture_output=True, text=True)
        if r.returncode != 0 or r.stdout.strip():
            continue
    kept.add(p)
    print("path " + p)
' "$OUT" > "$SO_NEW"
mv "$SO_NEW" "$SO"
echo "spotlight-only: $(wc -l < "$SO" | tr -d ' ') folders"
