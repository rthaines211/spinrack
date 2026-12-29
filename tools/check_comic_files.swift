// The checks behind tools/check_comic_files.sh, compiled beside ComicFiles.swift.
import Foundation

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let files = FileManager.default
let extensions: Set<String> = ["cbz", "cbr", "pdf", "zip"]
var failures = 0

func check(_ ok: Bool, _ what: String) {
  print(ok ? "ok    \(what)" : "FAIL  \(what)")
  if !ok { failures += 1 }
}

func write(_ path: String, _ text: String = "comic") {
  let url = dir.appendingPathComponent(path)
  try! files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try! Data(text.utf8).write(to: url)
}

/// The failure [body] throws, or nil.
func failure(_ body: () throws -> Void) -> ComicFiles.Failure? {
  do { try body() } catch { return error as? ComicFiles.Failure }
  return nil
}

write("Comics/Saga/Saga 10.cbz")
write("Comics/Saga/Saga 2.CBZ", "two")
write("Comics/Bone.pdf")
write("Comics/notes.txt")
write("Comics/.hidden.cbz")
write("Comics/__MACOSX/._Bone.cbz")
write("Loose.cbr")

let picked = ComicFiles()
try picked.list([dir.appendingPathComponent("Comics")], extensions: extensions)
check(
  picked.items.map { "\($0.folder)/\($0.name)" }
    == ["Comics/Bone.pdf", "Comics/Saga/Saga 2.CBZ", "Comics/Saga/Saga 10.cbz"],
  "a folder: its comics and those inside its folders, in reading order")
check(picked.items[1].size == 3, "sizes are read")
check(picked.unread.isEmpty, "every folder was opened")

let copy = dir.appendingPathComponent("copy.cbz")
write("copy.cbz", "an older copy")
try picked.fetch(1, to: copy)
check((try? String(contentsOf: copy, encoding: .utf8)) == "two", "fetch copies the comic, over an old copy")
check(
  files.fileExists(atPath: dir.appendingPathComponent("Comics/Saga/Saga 2.CBZ").path),
  "the original stays")

try files.removeItem(at: dir.appendingPathComponent("Comics/Bone.pdf"))
check(failure { try picked.fetch(0, to: copy) } == .read, "a file that is gone says so")
check(failure { try picked.fetch(9, to: copy) } == .read, "an index out of range is refused")
picked.stop()
check(failure { try picked.fetch(1, to: copy) } == .stopped, "nothing is fetched after a stop")
picked.close()

let loose = ComicFiles()
try loose.list([dir.appendingPathComponent("Loose.cbr")], extensions: extensions)
check(loose.items.map(\.name) == ["Loose.cbr"] && loose.items[0].folder.isEmpty, "a file by itself")

if CommandLine.arguments.count > 2 {
  let cloud = ComicFiles()
  try cloud.list([URL(fileURLWithPath: CommandLine.arguments[2])], extensions: extensions)
  print("\(cloud.items.count) comics, folders not opened: \(cloud.unread)")
  if let first = cloud.items.first {
    let start = Date()
    try cloud.fetch(0, to: copy)
    let size = (try? files.attributesOfItem(atPath: copy.path))?[.size] as? Int ?? 0
    print("\(first.name): \(size) bytes in \(Int(Date().timeIntervalSince(start))) s")
    check(size > 0, "a comic from that folder arrives")
  }
  cloud.close()
}

exit(failures == 0 ? 0 : 1)
