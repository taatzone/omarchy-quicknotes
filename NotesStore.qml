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
// The file is replaced only when it was read and understood:
// - Text read back means the read succeeded. It must be a JSON list; anything
//   else (a typo from a hand edit, a truncated file) refuses every change and
//   leaves the file exactly as it is.
// - No text means the file is missing, empty, or can't be read, and a
//   blocking FileView read reports all three the same way. So nothing is
//   written until `stateCheck` has confirmed the file is missing, or is a
//   readable, empty regular file. A change made meanwhile waits for that
//   answer; on any other answer (unreadable, write-only, not a file, the
//   check failing) every change is refused and the file is left alone.
// - Every write is read back and compared, rather than trusting a signal.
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

  // A change that waited for `stateCheck` and has now been saved or refused.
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

  // Says what is at `path` when it read back no text: "missing" (nothing,
  // not even a dangling link), "empty" (a readable, empty regular file), or
  // "other". The path is passed as an argument, never into the script.
  readonly property string _stateScript:
    'if [ ! -e "$1" ] && [ ! -L "$1" ]; then echo missing; ' +
    'elif [ -f "$1" ] && [ -r "$1" ] && [ ! -s "$1" ]; then echo empty; ' +
    'else echo other; fi'

  readonly property Process stateCheck: Process {
    command: ["sh", "-c", root._stateScript, "sh", root.path]
    stdout: StdioCollector {
      onStreamFinished: root._settle(String(text).trim())
    }
  }

  // A check that never answers counts as "other": nothing is written.
  readonly property Timer stateCheckTimeout: Timer {
    interval: 5000
    onTriggered: root._settle("other")
  }

  // Changes waiting for `stateCheck`: [{ change, token }].
  property var _waiting: []
  property bool _checking: false
  property bool _refreshWaiting: false

  function _check() {
    if (root._checking) return
    root._checking = true
    stateCheckTimeout.restart()
    stateCheck.running = true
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

  // { ok: true, entries, blank } or { ok: false, error }. `blank`: no text
  // read back, so the entries ([]) are known only once `stateCheck` agrees.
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

  // Writes atomically and reads back.
  function _write(entries) {
    var text = Model.serialise(entries)
    store.setText(text)
    store.reload()
    var saved = store.text() === text
    _sawFile(store.text() !== "")
    return saved
  }

  // Applies one change to the file as it is now. `confirmed` is the state
  // check's answer, for a file that reads back no text. Returns "saved",
  // "refused" or "wait".
  function _apply(change, confirmed) {
    var r = _read()
    if (!r.ok) { root.error = r.error; return "refused" }
    if (r.blank) {
      if (!confirmed) return "wait"
      if (confirmed !== "missing" && confirmed !== "empty") { root.error = "access"; return "refused" }
    }
    root.notes = Model.view(r.entries)
    var c = change(r.entries)
    if (!c.ok) {
      root.error = c.error === "empty" ? "" : c.error
      return "refused"
    }
    if ((c.entries !== r.entries || r.blank) && !_write(c.entries)) {
      root.error = r.blank ? "access" : "write"
      return "refused"
    }
    root.notes = Model.view(c.entries)
    root.error = ""
    return "saved"
  }

  function _keep(entries) { return { ok: true, entries: entries } }

  // The state check answered: run what waited for it, in order. Each is its
  // own read-modify-write, so a file another bar created meanwhile is read,
  // not replaced.
  function _settle(answer) {
    if (!root._checking) return
    root._checking = false
    stateCheckTimeout.stop()
    var confirmed = answer === "missing" || answer === "empty" ? answer : "other"
    var waiting = root._waiting
    root._waiting = []
    if (root._refreshWaiting) {
      root._refreshWaiting = false
      // Creates an empty list on disk, so every bar has a file to watch.
      if (_apply(_keep, confirmed) === "saved" && _isReadError(root.error)) root.error = ""
    }
    for (var i = 0; i < waiting.length; i++) {
      var result = _apply(waiting[i].change, confirmed)
      root.changeSettled(waiting[i].token, result === "saved")
    }
  }

  // Reads the file again. A missing or empty file becomes an empty list on
  // disk once confirmed, so every bar has a file to watch.
  function refresh() {
    var r = _read()
    if (!r.ok) { root.error = r.error; return }
    if (r.blank) { root._refreshWaiting = true; _check(); return }
    root.notes = Model.view(r.entries)
    if (_isReadError(root.error)) root.error = ""
  }

  // Forgets a failed save or a full list, e.g. when the panel opens again.
  // Read errors stay until the file can be read.
  function clearTransientError() {
    if (!_isReadError(root.error)) root.error = ""
  }

  property int _nextToken: 0

  // Returns "saved", "refused", or a token: the change is waiting for the
  // state check, and changeSettled(token, saved) reports how it went.
  function _mutate(change) {
    var result = _apply(change, "")
    if (result !== "wait") return result
    var token = "c" + (++root._nextToken)
    root._waiting = root._waiting.concat([{ change: change, token: token }])
    _check()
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
