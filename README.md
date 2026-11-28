# QType

QType is a small Mac app for quick, local Markdown notes. It uses SwiftUI, AppKit, Carbon, and WebKit. It has no accounts or network features.
The Dock icon shows blank pinned notes. The source image is in `Resources/QTypeIcon.png`, and the build script makes the Mac icon file.

## Requirements

- macOS 13 or later.
- Apple Command Line Tools with Swift. Run `xcode-select --install` if Swift is missing.
- No Xcode project or App Store account is required.

## Build and open

From this repository, run:

```sh
./script/build_and_run.sh --verify
```

The script builds `outputs/QType.app` and `outputs/QType.zip`, signs the app for local use, and opens it. Use `./script/build_and_run.sh` after a code change. You can also use the **Run** action in Codex. Use the zip when you copy the app outside this workspace.

The build uses the Mac's current processor architecture. A copied app may need a rebuild on another Mac.

## First use

1. In the first QType window, choose an existing `QType` folder or choose its parent folder.
2. QType creates only `QType/general` if it does not exist.
3. Add a rule. Select `general` or a folder you created in Finder.
4. Select **Record shortcut**, then press a key with Command, Option, or Control.
5. Check the rule status. Select **Test**, then press the recorded shortcut.
6. Press an active shortcut to create and open a new `.md` note.

The app checks the folder list every three seconds. Select **Refresh** if you want to check at once. Use Finder to create or rename other folders inside `QType`.

## Writing

- The name field and folder menu move or rename a saved note. QType will not replace a note with the same name.
- QType saves text automatically. The bottom edge shows the save state.
- Use **Preview** to read CommonMark. Use **Edit** to return to the unchanged Markdown source.
- Type `- ` for dashes, `. ` for dots, or `1. ` for numbers. QType stores dots as valid Markdown `* ` markers.
- Press Return to continue a list. Press Return on an empty item to end it. Use Tab and Shift-Tab for sublists.
- Use the **Format** menu for bold, italic, headings, and all three list styles.
- Use the **Insert** menu to add any element from the [Markdown Guide cheat sheet](https://www.markdownguide.org/cheat-sheet/). The menu shows each available keyboard shortcut. You can also type normal Markdown syntax.
- Press Command-E for inline code, Command-K for a link, Command-T for a table, or Command-L for a task list. Use Command-Shift-E for a code block. Other Insert shortcuts appear in the menu.
- A pinned note has an Insert button because its app menu is hidden. QType marks a global note shortcut unavailable if it conflicts with an app menu shortcut.
- Preview supports headings, emphasis, quotes, lists, code, rules, links, images, tables, footnotes, heading IDs, definitions, strikethrough, tasks, emoji, highlight, subscript, and superscript. Task boxes in Preview are read only; edit their Markdown to change them.
- Use the standard **Edit** menu for selection, clipboard, undo, redo, find, and replace.
- Each shortcut press opens a separate note window. The menu bar icon opens settings and quits the app.
- Unpinned note windows stay open when you work in another app. Click a note to resume editing it.
- Use the trash button to move a note to Trash. QType asks for confirmation before it moves the file.
- Use the pin button to float a resizable note above other windows, including eligible full-screen apps. Its width and height each stay within half the screen. A note created over a full-screen app pins automatically.
- Unpinned notes show QType's app menu and Dock icon. Pinned notes hide both so they can stay over full-screen apps. The menu bar control stays available.
Some video players and protected full-screen content can still hide other apps' windows. macOS controls those cases.

## Local data and permissions

QType stores notes only in your chosen folder. It stores its settings in `~/Library/Application Support/QType/settings.json` on this Mac. QType does not provide cloud sync. macOS or another app may sync a folder you choose. Choose a local folder for notes that stay on this Mac.

The folder picker grants access to the selected location. macOS may ask you to allow access to protected folders, such as Documents or Desktop. Choose a location you want QType to use. QType does not ask for Accessibility or Input Monitoring permission. It registers only the key combinations you define.

The **Start QType at login** setting is off until you enable it. macOS may ask you to approve QType in **System Settings → General → Login Items**. If registration fails, QType shows the reason.

macOS can reject a global shortcut that another app or the system has registered. QType reports that failure. Other app shortcuts and Apple Shortcuts cannot always be inspected. Use **Test** to confirm that QType receives your key combination.

This build uses a local ad hoc signature. It is intended for this Mac and is not notarized for distribution.

## Preview source

QType bundles the Markdown preview code in `Resources/MarkdownPreview.js`. The app loads it locally. It does not fetch preview code or note content from the internet. The preview packages and their notices are in `Preview/THIRD_PARTY_LICENSES.md`.

The checked-in bundle builds with the app. If you change `Preview/index.js` or its packages, install Node.js and run:

```sh
npm ci --prefix Preview
npm run bundle --prefix Preview
./script/build_and_run.sh --verify
```
