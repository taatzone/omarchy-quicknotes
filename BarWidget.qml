import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Quick notes: a bar icon that opens a small panel for jotting things down.
// Type a note and press Enter to keep it; notes are listed newest first and
// each has an × to delete it. Esc closes the panel.
//
// Notes live in $XDG_DATA_HOME/quick-notes/notes.json (by default
// ~/.local/share/quick-notes/notes.json). Every bar on every monitor reads,
// changes and watches the same file, so they stay in step.
//
// Summon from a key: omarchy-shell shell toggle io.github.taatzone.quicknotes
BarWidget {
  id: root
  moduleName: "io.github.taatzone.quicknotes"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var notes: notesStore.notes
  property bool panelOpen: false

  // $XDG_DATA_HOME/quick-notes/notes.json, by default
  // ~/.local/share/quick-notes/notes.json. A relative XDG_DATA_HOME is
  // ignored, as the XDG spec asks. Empty (no notes kept) if HOME is unset.
  readonly property string storePath: {
    var data = Quickshell.env("XDG_DATA_HOME") || ""
    if (data.charAt(0) !== "/") {
      var home = Quickshell.env("HOME") || ""
      if (home.charAt(0) !== "/") return ""
      data = home + "/.local/share"
    }
    return data + "/quick-notes/notes.json"
  }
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
  // NotesStore keeps every bar's changes safe from each other and never
  // replaces a file it couldn't read or understand; see NotesStore.qml.
  NotesStore {
    id: notesStore
    path: root.storePath
    onChangeSettled: function(token, saved) {
      if (token !== root.pendingToken) return
      root.pendingToken = ""
      root.noteSettled(saved)
    }
  }

  // An added note that waits for the store to confirm a new file; the field
  // keeps its text until then.
  property string pendingToken: ""
  signal noteSettled(bool saved)

  // Saves a note. Returns "saved", "refused" or "pending" (noteSettled
  // follows), so the text stays in the field until it has been saved.
  function addNote(text) {
    var result = notesStore.add(text)
    if (result === "saved" || result === "refused") return result
    root.pendingToken = result
    return "pending"
  }

  function deleteNote(id) {
    notesStore.remove(id)
  }

  function timeLabel(ms) {
    return ms > 0 ? new Date(ms).toLocaleString(root.formatLocale, Locale.ShortFormat) : ""
  }

  function errorText(error) {
    var file = root.storePath
    switch (error) {
    case "access": return strings.t("error.access").arg(file)
    case "emptyFile": return strings.t("error.emptyFile").arg(file)
    case "invalid": return strings.t("error.invalid").arg(file)
    case "tooLarge": return strings.t("error.tooLarge").arg(file)
    case "wouldBeTooLarge": return strings.t("error.wouldBeTooLarge").arg(file)
    case "busy": return strings.t("error.busy")
    case "write": return strings.t("error.write").arg(file)
    case "full": return strings.tn("error.full", notesStore.maxNotes).arg(Commons.I18n.formatNumber(notesStore.maxNotes))
    }
    return ""
  }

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
        function onPanelOpenChanged() {
          if (!root.panelOpen) return
          field.text = ""
          notesStore.clearTransientError()
          notesStore.refresh()
        }
      }

      Connections {
        target: root
        function onNoteSettled(saved) {
          // Clear only if the user hasn't typed something else meanwhile.
          if (saved && field.text === field.pendingText) field.text = ""
          field.pendingText = ""
        }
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
          maximumLength: notesStore.maxLength
          placeholderText: strings.t("placeholder")
          foreground: Commons.Color.popups.text
          // The text sent with a note still waiting to be saved.
          property string pendingText: ""

          function submit() {
            var sent = field.text
            var result = root.addNote(sent)
            if (result === "saved") field.text = ""
            else if (result === "pending") field.pendingText = sent
          }

          Keys.onReturnPressed: submit()
          Keys.onEnterPressed: submit()
          Keys.onEscapePressed: root.close()
        }

        // Why the notes can't be read or the last change wasn't saved.
        Text {
          visible: text !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: root.errorText(notesStore.error)
          wrapMode: Text.Wrap
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          visible: root.notes.length === 0 && notesStore.error === ""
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

              Accessible.role: Accessible.Button
              Accessible.name: strings.t("delete")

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
