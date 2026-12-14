// churnpaths-spotlight-sync: add folders to the Spotlight Privacy list.
//
// Runs as root from launchd. It is a signed binary of its own so that Full Disk
// Access can be granted to this one program instead of to /bin/bash.
//
// usage: churnpaths-spotlight-sync --home /Users/NAME [--then SCRIPT] LIST...
//   LIST    file of `path <folder>` lines
//   --then  script to run afterwards (the Backblaze sync)
//
// Adds only, and restarts mds when it adds. Accepts real, non-symlinked folders inside --home. Backs the plist up
// to /var/db/churnpaths-root before writing and keeps the newest 14 copies.
import Foundation

let plistPath = "/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist"
let backupDir = "/var/db/churnpaths-root"
let fm = FileManager.default

func log(_ s: String) { print(s); fflush(stdout) }

var home = ""
var then: String?
var lists: [String] = []
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let a = args.removeFirst()
    if a == "--home", !args.isEmpty { home = args.removeFirst() }
    else if a == "--then", !args.isEmpty { then = args.removeFirst() }
    else { lists.append(a) }
}

let stamp = DateFormatter()
stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
log("=== \(stamp.string(from: Date()))")

func syncSpotlight() {
    guard getuid() == 0 else { log("spotlight: must run as root; skipped"); return }
    guard home.hasPrefix("/Users/"), !lists.isEmpty else { log("spotlight: need --home and a list; skipped"); return }
    guard let data = fm.contents(atPath: plistPath) else {
        log("spotlight: cannot read \(plistPath) (no Full Disk Access?); skipped"); return
    }
    var format = PropertyListSerialization.PropertyListFormat.xml
    guard var root = (try? PropertyListSerialization.propertyList(from: data, options: [], format: &format)) as? [String: Any] else {
        log("spotlight: cannot parse the plist; skipped"); return
    }

    // Backup, then prune to the newest 14.
    try? fm.createDirectory(atPath: backupDir, withIntermediateDirectories: true)
    stamp.dateFormat = "yyyyMMdd-HHmmss"
    let backup = "\(backupDir)/VolumeConfiguration.plist.\(stamp.string(from: Date()))"
    guard fm.createFile(atPath: backup, contents: data, attributes: [.posixPermissions: 0o600]) else {
        log("spotlight: cannot write backup \(backup); skipped"); return
    }
    let old = ((try? fm.contentsOfDirectory(atPath: backupDir)) ?? [])
        .filter { $0.hasPrefix("VolumeConfiguration.plist.") }.sorted().reversed().dropFirst(14)
    for f in old { try? fm.removeItem(atPath: "\(backupDir)/\(f)") }

    var exclusions = root["Exclusions"] as? [String] ?? []
    var present = Set(exclusions)
    var added = 0, skipped = 0, rejected = 0
    for list in lists {
        guard let text = try? String(contentsOfFile: list, encoding: .utf8) else { continue }
        for line in text.split(separator: "\n") where line.hasPrefix("path ") {
            let p = String(line.dropFirst(5))
            var st = stat()
            guard p.hasPrefix(home + "/"), !p.contains("/../"),
                  lstat(p, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { rejected += 1; continue }
            if present.contains(p) { skipped += 1; continue }
            exclusions.append(p); present.insert(p); added += 1
        }
    }
    if added > 0 {
        root["Exclusions"] = exclusions
        guard let out = try? PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0),
              let fh = FileHandle(forWritingAtPath: plistPath) else {
            log("spotlight: cannot write \(plistPath); nothing changed"); return
        }
        // Write in place so the file keeps its owner, mode and extended attributes.
        fh.truncateFile(atOffset: 0); fh.write(out); fh.synchronizeFile(); fh.closeFile()
        // mds reads this file only when it starts, and rewrites it from memory on
        // any settings change. SIGKILL stops it before it can write its old copy;
        // launchd starts it again and it loads the new list. SIP blocks
        // `launchctl kickstart` for mds, so a signal is the only route.
        let k = Process()
        k.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        k.arguments = ["-9", "mds"]
        do { try k.run(); k.waitUntilExit(); log("spotlight: restarted mds to load the new list") }
        catch { log("spotlight: could not restart mds; the list loads at next boot") }
    }
    log("spotlight: added \(added), already present \(skipped), rejected \(rejected), total \(exclusions.count)")
}

syncSpotlight()

if let script = then {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = [script]
    do { try p.run(); p.waitUntilExit() } catch { log("then: could not run \(script)") }
}
