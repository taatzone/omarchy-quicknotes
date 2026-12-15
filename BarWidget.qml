import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Quick notes: a bar icon that opens a small panel for jotting things down.
// Type a note and press Enter to keep it; notes are listed newest first and
// each has an × to delete it. Esc closes the panel.
//
// Notes live in ~/.local/share/quick-notes/notes.json. Every bar on every
// monitor watches the same file, so they stay in step.
//
// Summon from a key: omarchy-shell shell toggle io.github.taatzone.quicknotes
BarWidget {
  id: root
  moduleName: "io.github.taatzone.quicknotes"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property var notes: []
  property bool panelOpen: false

  readonly property string storePath: Quickshell.env("HOME") + "/.local/share/quick-notes/notes.json"
  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Panel contract: Bar.findPanelWidget routes `shell toggle` here
  //      through open / close / opened on the widget root.
  readonly property bool opened: panelOpen
  property bool popoutSwitchClosing: false

  function open() { panelOpen = true }
  function close() { panelOpen = false }
  function toggle() { panelOpen ? close() : open() }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(function() { root.popoutSwitchClosing = false })
  }

  // ---- Notes
  // Every change is a read-modify-write of the file on disk, never of this
  // bar's copy: read the file as it is now, apply the one change, and write
  // it back. The read and the write both block, and every bar runs on the
  // shell's one thread, so no other bar can write in between: a note added
  // on another monitor a moment ago is kept, not overwritten.
  function readStore() {
    store.reload()
    return Model.parse(store.text())
  }

  function mutate(change) {
    var current = readStore()
    var next = change(current)
    if (next !== current) store.setText(Model.serialise(next))
    root.notes = next
  }

  function addNote(text) {
    mutate(function(current) { return Model.add(current, text, Date.now()) })
  }

  function deleteNote(id) {
    mutate(function(current) { return Model.remove(current, id) })
  }

  function timeLabel(ms) {
    return ms > 0 ? new Date(ms).toLocaleString(root.formatLocale, "d MMM HH:mm") : ""
  }

  // Reads and writes are synchronous (blockAllReads, blockWrites), so a
  // change always starts from the file's current contents and has landed
  // before the next one begins.
  FileView {
    id: store
    path: root.storePath
    atomicWrites: true
    blockAllReads: true
    blockWrites: true
    printErrors: false
  }

  // Watches the file, including changes from other bars and hand edits, and
  // refreshes this bar's list. Kept apart from the store as Commons'
  // WatchedFile does, so a reload never replaces the watcher mid-change.
  FileView {
    id: watcher
    path: root.storePath
    watchChanges: true
    printErrors: false
    preload: false
    onFileChanged: { reload(); root.notes = root.readStore() }
  }

  Component.onCompleted: root.notes = readStore()

  Commons.ShellIpc {
    target: "io.github.taatzone.quicknotes"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F1782}"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.panelOpen
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: FocusScope {
      id: body
      anchors.fill: parent
      implicitHeight: column.implicitHeight

      // Each open starts with an empty field, ready to type.
      Connections {
        target: root
        function onPanelOpenChanged() { if (root.panelOpen) field.text = "" }
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        Row {
          width: parent.width
          Text {
            width: parent.width - countLabel.width
            textFormat: Text.PlainText
            text: strings.t("title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          Text {
            id: countLabel
            textFormat: Text.PlainText
            text: strings.tn("count", root.notes.length).arg(Commons.I18n.formatNumber(root.notes.length))
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        TextField {
          id: field
          width: parent.width
          focus: true
          maximumLength: Model.MAX_LENGTH
          placeholderText: strings.t("placeholder")
          foreground: Commons.Color.popups.text
          Keys.onReturnPressed: { root.addNote(field.text); field.text = "" }
          Keys.onEnterPressed: { root.addNote(field.text); field.text = "" }
          Keys.onEscapePressed: root.close()
        }

        Text {
          visible: root.notes.length === 0
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("empty")
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          horizontalAlignment: Text.AlignHCenter
          topPadding: Style.space(4)
          bottomPadding: Style.space(4)
        }

        ListView {
          id: list
          visible: root.notes.length > 0
          width: parent.width
          height: Math.min(contentHeight, Style.space(320))
          clip: true
          spacing: Style.space(6)
          boundsBehavior: Flickable.StopAtBounds
          model: root.notes

          delegate: Item {
            id: row
            required property var modelData
            required property int index
            width: list.width
            height: noteColumn.implicitHeight + Style.space(12)

            Rectangle {
              anchors.fill: parent
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b,
                             rowMouse.containsMouse ? 0.10 : 0.05)
            }

            MouseArea {
              id: rowMouse
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
            }

            Column {
              id: noteColumn
              anchors {
                left: parent.left; right: deleteButton.left
                verticalCenter: parent.verticalCenter
                leftMargin: Style.space(10); rightMargin: Style.space(6)
              }
              spacing: Style.space(2)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: row.modelData.text
                wrapMode: Text.Wrap
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
              Text {
                visible: text !== ""
                textFormat: Text.PlainText
                text: root.timeLabel(row.modelData.time)
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            Text {
              id: deleteButton
              anchors { right: parent.right; rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
              textFormat: Text.PlainText
              text: "\u{F0156}"
              color: deleteMouse.containsMouse ? Commons.Color.accent : Commons.Color.muted
              opacity: rowMouse.containsMouse || deleteMouse.containsMouse ? 1 : 0.5
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle

              MouseArea {
                id: deleteMouse
                anchors.fill: parent
                anchors.margins: -Style.space(4)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.deleteNote(row.modelData.id)
              }
            }
          }
        }
      }
    }
  }
}
