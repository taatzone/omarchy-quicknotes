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

`~/.local/share/quick-notes/notes.json` (or `$XDG_DATA_HOME/quick-notes/notes.json` if you set `XDG_DATA_HOME`): a plain JSON list you can back up, sync or edit by hand. Every bar on every monitor shares it, and the panel picks up changes to the file right away. It keeps up to 200 notes of up to 1,000 characters each; at 200, delete a note to add another, since older notes are never dropped to make room.

Quick Notes never replaces a notes file it can't read or understand. If the file can't be opened (or is write-only), or isn't a valid list (say, after a typo in a hand edit), the panel says so and leaves the file exactly as it is until you fix or move it. Entries it can't show, and any fields it doesn't know, are kept as they are.

## Dependencies

None beyond Omarchy 4.5 or newer. The plugin makes no network requests. It runs one command, and only when the notes file reads back empty: a short `sh` script that creates a missing notes file, or fills an empty one, with an empty list, without ever replacing or truncating a file (it uses `mktemp`, `ln` and `flock`, which come with every Omarchy install). The file's path is passed to it as an argument.

## Remove

```bash
omarchy plugin remove io.github.taatzone.quicknotes
```

Then delete the Super + N line from `~/.config/hypr/bindings.lua` if you added it. Your notes stay in `~/.local/share/quick-notes/` until you delete that folder.

## License

MIT
