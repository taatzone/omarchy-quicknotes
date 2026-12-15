import QtQuick
import Quickshell.Io
import "Model.js" as Model

// The notes file, shared by every bar on every monitor.
//
// Every change is a read-modify-write of the file on disk, never of this
// bar's copy: read the file as it is now, apply the one change, and write it
// back atomically. Reads and writes block, and every bar runs on the shell's
// one thread, so no other bar can write in between.
//
// The file is replaced only right after a successful read of it:
// - Text read back means the read succeeded. It must be a JSON list; anything
//   else (a typo from a hand edit, a truncated file) refuses every change and
//   leaves the file exactly as it is. The change is written atomically in the
//   same step as the read, and read back.
// - No text means the file is missing, empty, or can't be read; a blocking
//   FileView read reports all three the same way. Such a file is never
//   written through FileView. Instead `prepare` puts an empty list in place
//   in a way that can't destroy anything (see `_prepareScript`): a missing
//   file is created by a hard link that fails if anything appeared at the
//   path meanwhile, and an empty, readable file has the list appended. Then
//   the file is read again, and changes go ahead only if that read returns
//   text.
// - The remaining window is between a successful read and the atomic write
//   right after it, in the same step: another program replacing the file in
//   those microseconds would be overwritten. Closing it needs a lock that
//   every writer honours, which editors and sync tools don't.
// When a change is refused, `error` says why and the last notes read stay on
// screen.
QtObject {
  id: root

  property string path: ""

  // [{ id, text, time }], newest first, as last read.
  property var notes: []

  // "" when all is well, else why the last read or change failed:
  // "access" (the file can't be read, or created), "invalid" (not a notes
  // list), "tooLarge", "write" (the change couldn't be saved), "full".
  property string error: ""

  readonly property int maxNotes: Model.MAX_NOTES
  readonly property int maxLength: Model.MAX_LENGTH

  // A change that waited for `prepare` and has now been saved or refused.
  signal changeSettled(string token, bool saved)

  readonly property FileView store: FileView {
    path: root.path
    preload: false
    atomicWrites: true
    blockAllReads: true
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

  // Puts an empty list at `path` without ever replacing or truncating a
  // file, and only for a file that is missing (not even a dangling link) or
  // a readable, writable, empty regular file; anything else is left alone.
  // - Missing: the list is written to a new temporary file beside it, which
  //   is then hard-linked into place. A link fails if anything exists at the
  //   path by then, so an existing file is never replaced, and the file never
  //   appears empty to another bar preparing at the same moment.
  // - Empty: the list is appended under an flock, re-checking emptiness
  //   inside the lock, so bars preparing at once append it only once.
  //   Appending never cuts anything off: should the file fill meanwhile, the
  //   result is just invalid JSON, which is refused.
  // The path is passed as an argument, never into the script.
  readonly property string _prepareScript:
    'f=$1; ' +
    'if [ ! -e "$f" ] && [ ! -L "$f" ]; then ' +
    '  mkdir -p -- "$(dirname -- "$f")" && t=$(mktemp -- "$f.XXXXXX") && ' +
    '  { printf "[]\\n" > "$t" && ln -- "$t" "$f"; rm -f -- "$t"; }; ' +
    'elif [ -f "$f" ] && [ -r "$f" ] && [ -w "$f" ] && [ ! -s "$f" ]; then ' +
    '  { flock 9 && [ ! -s "$f" ] && printf "[]\\n" >&9; } 9>>"$f"; ' +
    'fi; echo done'

  readonly property Process prepare: Process {
    command: ["sh", "-c", root._prepareScript, "sh", root.path]
    stdout: StdioCollector {
      onStreamFinished: root._prepared()
    }
  }

  // If `prepare` never reports back, what waited for it is retried anyway:
  // a file that still reads back no text is then refused.
  readonly property Timer prepareTimeout: Timer {
    interval: 5000
    onTriggered: root._prepared()
  }

  // Changes waiting for `prepare`: [{ change, token }].
  property var _waiting: []
  property bool _preparing: false
  property bool _refreshWaiting: false

  function _prepare() {
    if (root._preparing) return
    root._preparing = true
    prepareTimeout.restart()
    prepare.running = true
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

  // { ok: true, entries } for a file read back with text, { ok: true,
  // blank: true } for one read back with none (missing, empty or
  // unreadable: unknown), or { ok: false, error }.
  function _read() {
    if (root.path === "") return { ok: false, error: "access" }
    store.reload()
    var text = store.text()
    _sawFile(text !== "")
    if (text === "") return { ok: true, blank: true }
    var parsed = Model.parseFile(text)
    if (parsed.ok) parsed.blank = false
    return parsed
  }

  // Writes atomically and reads back.
  function _write(entries) {
    var text = Model.serialise(entries)
    store.setText(text)
    store.reload()
    var saved = store.text() === text
    _sawFile(store.text() !== "")
    return saved
  }

  // Applies one change to the file as it is now, writing only right after a
  // successful read. Returns "saved", "refused", or "blank" (the file read
  // back no text; nothing was written).
  function _apply(change) {
    var r = _read()
    if (!r.ok) { root.error = r.error; return "refused" }
    if (r.blank) return "blank"
    root.notes = Model.view(r.entries)
    var c = change(r.entries)
    if (!c.ok) {
      root.error = c.error === "empty" ? "" : c.error
      return "refused"
    }
    if (c.entries !== r.entries && !_write(c.entries)) {
      root.error = "write"
      return "refused"
    }
    root.notes = Model.view(c.entries)
    root.error = ""
    return "saved"
  }

  function _keep(entries) { return { ok: true, entries: entries } }

  // `prepare` finished (or timed out): retry what waited for it, in order,
  // each as its own read-modify-write. A file that still reads back no text
  // can't be read, and every change is refused.
  function _prepared() {
    if (!root._preparing) return
    root._preparing = false
    prepareTimeout.stop()
    var waiting = root._waiting
    root._waiting = []
    if (root._refreshWaiting) {
      root._refreshWaiting = false
      var r = _read()
      if (!r.ok) root.error = r.error
      else if (r.blank) root.error = "access"
      else {
        root.notes = Model.view(r.entries)
        if (_isReadError(root.error)) root.error = ""
      }
    }
    for (var i = 0; i < waiting.length; i++) {
      var result = _apply(waiting[i].change)
      if (result === "blank") root.error = "access"
      root.changeSettled(waiting[i].token, result === "saved")
    }
  }

  // Reads the file again. A missing or empty file is given an empty list by
  // `prepare`, so every bar has a file to watch.
  function refresh() {
    var r = _read()
    if (!r.ok) { root.error = r.error; return }
    if (r.blank) { root._refreshWaiting = true; _prepare(); return }
    root.notes = Model.view(r.entries)
    if (_isReadError(root.error)) root.error = ""
  }

  // Forgets a failed save or a full list, e.g. when the panel opens again.
  // Read errors stay until the file can be read.
  function clearTransientError() {
    if (!_isReadError(root.error)) root.error = ""
  }

  property int _nextToken: 0

  // Returns "saved", "refused", or a token: the change is waiting for
  // `prepare`, and changeSettled(token, saved) reports how it went.
  function _mutate(change) {
    var result = _apply(change)
    if (result !== "blank") return result
    var token = "c" + (++root._nextToken)
    root._waiting = root._waiting.concat([{ change: change, token: token }])
    _prepare()
    return token
  }

  function add(text) {
    var now = Date.now()
    return _mutate(function(entries) { return Model.add(entries, text, now) })
  }

  function remove(id) {
    return _mutate(function(entries) { return _keep(Model.remove(entries, id)) })
  }

  onPathChanged: Qt.callLater(root.refresh)
  Component.onCompleted: root.refresh()
}
