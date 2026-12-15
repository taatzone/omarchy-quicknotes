# Quick Notes

A bar widget for [Omarchy](https://omarchy.org) that opens a small panel for jotting down quick notes.

![Quick Notes panel](preview.png)

- Type a note and press **Enter** to save it.
- Notes are listed newest first, with the date and time.
- Hover a note and click **×** to delete it.
- **Esc**, or a click anywhere else, closes the panel.

## Install

```bash
omarchy plugin add https://github.com/taatzone/omarchy-quicknotes --enable
```

It goes in the center of the bar, next to the clock. To place it somewhere else:

```bash
omarchy bar move io.github.taatzone.quicknotes --section right
```

### Keyboard shortcut (optional)

Add this to `~/.config/hypr/bindings.lua` to open the panel with **Super + N**:

```lua
o.bind("SUPER + N", "Quick notes", { panel = "io.github.taatzone.quicknotes" })
```

Or from a script: `omarchy-shell shell toggle io.github.taatzone.quicknotes`

## Where notes are kept

`~/.local/share/quick-notes/notes.json`: a plain JSON list you can back up, sync or edit by hand. The panel picks up changes to the file right away. It keeps up to 200 notes of up to 1,000 characters each.

## Dependencies

None beyond Omarchy 4.5 or newer. The plugin makes no network requests and runs no commands.

## Remove

```bash
omarchy plugin remove io.github.taatzone.quicknotes
```

Then delete the Super + N line from `~/.config/hypr/bindings.lua` if you added it. Your notes stay in `~/.local/share/quick-notes/` until you delete that folder.

## License

MIT
