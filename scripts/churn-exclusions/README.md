# Churn exclusions

Coding agents create and rewrite thousands of dependency, build, and cache files a day. Spotlight indexes each one, Time Machine snapshots it, and Backblaze tracks it. These scripts build one list of those folders every night and apply it to all three tools.

## How it works

| Time | Job | Runs as | What it does |
| --- | --- | --- | --- |
| 03:00 | `com.drewburchfield.churnpaths` | user | Runs `run.sh`, which calls `generate.sh` to rebuild the lists, then applies the main list to Time Machine with [churnpaths](https://github.com/drewburchfield/churnpaths). |
| 03:30 | `com.drewburchfield.churnpaths-root` | root | Runs the `churnpaths-spotlight-sync` helper, which adds both lists to the Spotlight Privacy list, then runs `root-sync.sh` to pass the Backblaze list to churnpaths. |

The root job exists because the Spotlight Privacy list lives in a root-owned file, `/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist`. The helper only adds entries, writes the file in place, restarts the indexer when it added any, and saves a copy to `/var/db/churnpaths-root` before each run. churnpaths' own Spotlight target crashes `mds` on macOS 27, so nothing here calls it.

### Full Disk Access

macOS blocks launchd jobs from the Spotlight store unless the program has Full Disk Access. The helper is a small signed Swift binary (`spotlight-sync/main.swift`) so that access goes to this one program and not to `/bin/bash`. Grant it once:

1. Open System Settings, Privacy & Security, Full Disk Access.
2. Click `+`, press Cmd-Shift-G, and enter `/usr/local/libexec/churnpaths-spotlight-sync`.

The installer signs the helper with your Apple Development identity, so the grant survives rebuilds. Without the grant the job logs `cannot read ... (no Full Disk Access?)` and skips Spotlight, while Backblaze still syncs.

## The two lists

`generate.sh` writes both lists to `~/.local/state/churnpaths/`.

| List | Applied to | What belongs in it |
| --- | --- | --- |
| `generated.txt` | Spotlight, Time Machine, Backblaze | Folders a build or install recreates. |
| `spotlight-only.generated.txt` | Spotlight | Folders not worth searching that may still hold work a backup should keep. |

`backblaze-extra.txt` is the subset of `generated.txt` that Backblaze's own pattern rules miss.

### Rules for `generated.txt`

1. **Fixed folders.** Package stores and tool caches at known paths, such as `~/.npm`, `~/.cache`, `~/go/pkg`, and each Claude profile's cache folders.
2. **Chromium and Electron caches.** Any `Cache`, `Code Cache`, `GPUCache`, or `Service Worker` folder under `~/Library/Application Support`.
3. **Folder names.** `node_modules`, `site-packages`, `.venv`, `__pycache__`, `go-mod`, `go-cache`, `.turbo`, `.next`, `DerivedData`, and the rest of the list in section 3 of the script.
4. **Contents.** A folder holding `CACHEDIR.TAG` or `pyvenv.cfg`, and any folder with a `cache/download/sumdb` subfolder, which is the layout of a Go module cache. This catches caches whatever they are named.
   `.wrangler` and `.swiftpm` are left off on purpose. They hold local databases and workspace settings.
5. **Build-style names.** `dist`, `build`, `out`, `target`, `coverage`, `.build`, and `.output` count only when git tracks nothing in them and they hold no documents, spreadsheets, data files, video, or archives. `build`, `out`, `target`, and `coverage` must also sit inside a git repo. A folder with a `CACHEDIR.TAG` skips this test.

### Rules for `spotlight-only.generated.txt`

1. **Globs in `spotlight-only.txt`.** One per line. Use this for worktree roots, evidence captures, and vendored clones. Dependency folders inside them still go on the recreatable list. A leading `+` keeps the whole folder in backups, for folders that are costly to rebuild or hold state, such as agent browser profiles and editor extensions.
2. **Untracked `cache` folders under `~/dev`.** A folder named `cache` counts when git tracks nothing in it.
3. **`worktree-evidence` and `embeddings_cache` folders under `~/dev`.**

## Install

```bash
./install.sh          # user files and the 03:00 agent
./install.sh --root   # also the 03:30 root job: builds and signs the helper, uses sudo
```

The installer copies files into `~/.config/churnpaths`, so rerun it after editing anything here. It needs the `churnpaths` formula from `drewburchfield/tap`.

## Check that it works

```bash
tail -5 ~/.local/state/churnpaths/run.log        # user job
sudo tail -5 /var/log/churnpaths-root.log        # root job
sudo /usr/libexec/PlistBuddy -c 'Print :Exclusions' \
  /System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist | grep -c '^    /'
```

To count what Spotlight still holds for a folder:

```bash
mdfind -onlyin ~/dev 'kMDItemContentTypeTree == "public.item"' | wc -l
```

Run a job by hand with `launchctl kickstart gui/$(id -u)/com.drewburchfield.churnpaths` or `sudo launchctl kickstart system/com.drewburchfield.churnpaths-root`.

## What we learned

- **Spotlight has no pattern exclusions.** Every folder needs its own entry, which is why the list is regenerated nightly.
- **Three exclusion methods work on macOS 27.** The Privacy list, a `.noindex` suffix on the folder name, and a dot prefix on the folder name. Per-repo `.worktrees` folders are skipped for that reason. `.metadata_never_index` marker files are ignored.
- **`~/Library` is mostly withheld from results.** Spotlight may still index files there, apart from `Application Support`, which is fully searchable.
- **The indexer loads the Privacy list only when it starts.** `mds` ignores later edits to the file and writes its in-memory copy back on any settings change, including `mdutil -E` and `mdutil -i off`. The helper therefore force-restarts `mds` after it adds entries. System Integrity Protection blocks `launchctl kickstart` for `mds`, so the helper sends SIGKILL and launchd starts it again.
- **Excluding a folder does not purge its old entries.** New files stay out of the index, and entries from before the exclusion stay in it until Spotlight's housekeeping or a rebuild with `sudo mdutil -E /System/Volumes/Data`.
- **macOS upgrades can empty the Privacy list.** Check the entry count after each upgrade. The root job refills it on its next run.
- **Time Machine exclusions are sticky.** Removing a folder from the list never re-includes it. Undo with `tmutil removeexclusion PATH`.
- **Turning indexing off with `mdutil -a -i off` breaks launchers.** Raycast and similar tools read Spotlight metadata for app and file search.

Sources: Howard Oakley's [exclusion reference](https://eclecticlight.co/2026/01/06/exclude-or-include-items-in-backup-search-icloud-drive-and-quicklook-preview/) and [indexing walkthrough for macOS 27](https://eclecticlight.co/2026/10/20/how-spotlight-indexes-in-golden-gate/), Apple's [Search Privacy guide](https://support.apple.com/guide/mac-help/prevent-spotlight-searches-specific-folders-mchl1bb43b84/mac), and tests on this machine.

## Backblaze

Backblaze has its own pattern rules in `/Library/Backblaze.bzpkg/bzdata/bzexcluderules_editable.xml`, which it re-reads on each pass. Those rules cover most of `generated.txt`. churnpaths writes the remainder into a marked block in the same file.

Do not add blanket patterns such as `/dist/` or `/.build/` there. A pattern cannot look inside a folder, and those two kept contractor drawings, spreadsheets, and packaged zips out of backups from November 2026 until they were removed on 2026-12-15.

The Backblaze test is stricter than the Spotlight test. A folder belongs in `generated.txt` only when an install or build recreates it. Anything else goes in `spotlight-only.txt`.

## Files

| File | Installed to |
| --- | --- |
| `generate.sh`, `run.sh` | `~/.config/churnpaths/` |
| `churn-paths.txt`, `backblaze.txt`, `spotlight-only.txt` | `~/.config/churnpaths/` |
| `com.drewburchfield.churnpaths.plist` | `~/Library/LaunchAgents/` |
| `spotlight-sync/main.swift` | compiled to `/usr/local/libexec/churnpaths-spotlight-sync` |
| `root-sync.sh` | `/usr/local/libexec/churnpaths-root-sync` |
| `com.drewburchfield.churnpaths-root.plist` | `/Library/LaunchDaemons/` |
