import QtQuick
import Quickshell.Io
import "Model.js" as Model

// The notes file, shared by every bar on every monitor.
//
// Every change is a read-modify-write of the file on disk, never of this
// bar's copy: read the file as it is now, apply the one change, and write it
// back. Reads and writes block, and every bar runs on the shell's one
// thread, so no other bar can write in between.
//
// The file is replaced only when it was read and understood:
// - Text read back means the read succeeded. It must be a JSON list; anything
//   else (a typo from a hand edit, a truncated file) refuses every change and
//   leaves the file exactly as it is. The new list is written atomically.
// - No text means the file is missing, empty, or can't be read, and FileView
//   doesn't say which while a read blocks. Then the list is written with a
//   plain, non-atomic write instead: it creates a missing file and fills an
//   empty one, but can't open a file that isn't readable (or isn't a file),
//   so such a file is never replaced. (A file made write-only on purpose,
//   mode 200, would be overwritten.)
// - Every write is read back and compared, rather than trusting a signal.
// When a change is refused, `error` says why and the last notes read stay on
// screen.
QtObject {
  id: root

  property string path: ""

  // [{ id, text, time }], newest first, as last read.
  property var notes: []

  // "" when all is well, else why the last read or change failed:
  // "access" (the file can't be read or created), "invalid" (not a notes
  // list), "tooLarge", "write" (the change couldn't be saved), "full".
  property string error: ""

  readonly property int maxNotes: Model.MAX_NOTES
  readonly property int maxLength: Model.MAX_LENGTH

  // Reads, and replaces the file atomically once it has been read.
  readonly property FileView store: FileView {
    path: root.path
    preload: false
    atomicWrites: true
    blockAllReads: true
    blockWrites: true
    printErrors: false
  }

  // Writes in place, for a file that read back no text (see above).
  readonly property FileView creator: FileView {
    path: root.path
    preload: false
    atomicWrites: false
    blockWrites: true
    printErrors: false
  }

  // Watches the file, including changes from other bars and hand edits.
  // Kept apart from `store`, as Commons' WatchedFile does, so a reload never
  // replaces the watcher mid-change.
  readonly property FileView watcher: FileView {
    path: root.path
    watchChanges: true
    preload: false
    printErrors: false
    onFileChanged: { reload(); root.refresh() }
  }

  function _isReadError(e) { return e === "access" || e === "invalid" || e === "tooLarge" }

  // A watcher set up while the file was missing never fires, and every bar
  // sets its watcher up as it starts, before any bar may have created the
  // file. So once a read finds the file, the watcher is set up again (after
  // the current event, so it doesn't join a read still under way), and a
  // note added from another bar then shows up here too.
  property bool _watchingFile: false

  function _sawFile(exists) {
    if (!exists) { root._watchingFile = false; return }
    if (root._watchingFile) return
    root._watchingFile = true
    Qt.callLater(function() { root.watcher.reload() })
  }

  // { ok: true, entries, blank } or { ok: false, error }.
  function _read() {
    if (root.path === "") return { ok: false, error: "access" }
    store.reload()
    var text = store.text()
    _sawFile(text !== "")
    if (text === "") return { ok: true, entries: [], blank: true }
    var parsed = Model.parseFile(text)
    if (parsed.ok) parsed.blank = false
    return parsed
  }

  // Writes and reads back. `blank` is whether the read before found no text.
  function _write(entries, blank) {
    var text = Model.serialise(entries)
    if (blank) creator.setText(text)
    else store.setText(text)
    store.reload()
    var saved = store.text() === text
    _sawFile(store.text() !== "")
    return saved
  }

  // Reads the file again. A missing (or empty) file becomes an empty list on
  // disk, so every bar has a file to watch. Returns whether it could be read.
  function refresh() {
    var r = _read()
    if (!r.ok) { root.error = r.error; return false }
    if (r.blank && !_write([], true)) { root.error = "access"; return false }
    root.notes = Model.view(r.entries)
    if (_isReadError(root.error)) root.error = ""
    return true
  }

  // Forgets a failed save or a full list, e.g. when the panel opens again.
  // Read errors stay until the file can be read.
  function clearTransientError() {
    if (!_isReadError(root.error)) root.error = ""
  }

  // change(entries) returns { ok: true, entries } or { ok: false, error }.
  function _mutate(change) {
    var r = _read()
    if (!r.ok) { root.error = r.error; return false }
    root.notes = Model.view(r.entries)
    var c = change(r.entries)
    if (!c.ok) {
      root.error = c.error === "empty" ? "" : c.error
      return false
    }
    if (c.entries !== r.entries && !_write(c.entries, r.blank)) {
      root.error = r.blank ? "access" : "write"
      return false
    }
    root.notes = Model.view(c.entries)
    root.error = ""
    return true
  }

  // Each returns whether the change was made and saved.
  function add(text) {
    var now = Date.now()
    return _mutate(function(entries) { return Model.add(entries, text, now) })
  }

  function remove(id) {
    return _mutate(function(entries) { return { ok: true, entries: Model.remove(entries, id) } })
  }

  onPathChanged: Qt.callLater(root.refresh)
  Component.onCompleted: root.refresh()
}
