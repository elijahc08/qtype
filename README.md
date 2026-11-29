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

Close QType before you run the script. QType checks each open note during a normal quit. The script builds `outputs/QType.zip`, installs `~/Applications/QType.app`, checks the installed signature, and opens it. Use `./script/build_and_run.sh` after a code change. You can also use the **Run** action in Codex. The zip is the portable build artifact.

Run `./build.sh` to build without opening QType. Run `./script/install.sh` to install the zip and check its signature. The installer keeps the runnable app outside managed workspaces, where Finder metadata can invalidate a signature.

Run `./script/test.sh` for file, list, search, and Markdown checks. This command needs Node.js for the Markdown check.

The build uses the Mac's current processor architecture. A copied app may need a rebuild on another Mac.

## Separate test app

Run `QTYPE_BUILD_VARIANT=test ./script/build_and_run.sh --verify` to build and open **QType Test**. It installs as `~/Applications/QType Test.app`. It uses a blue icon with a TEST badge, a different menu bar symbol, and its own settings file at `~/Library/Application Support/QType Test/settings.json`. Choose a separate notes folder for this app. The normal QType app and its notes stay untouched.

The test build is in `outputs/QType-Test.zip`. Its icon source is `Resources/QTypeTestIcon.png`. Close QType Test before you rebuild it.

## First use

QType opens Home at launch. Home shows recent notes and the main settings. Open a recent note from the left side. Use **Open Note** for the full list and search. Close Home to keep QType in the menu bar. Open Home again from the menu bar or with Command-comma.

1. In the first QType window, choose an existing `QType` folder or choose its parent folder.
2. QType creates only `QType/general` if it does not exist.
3. Add a rule. Select `general` or a folder you created in Finder.
4. Select **Record shortcut**, then press a key with Command, Option, or Control.
5. Check the rule status. Select **Test**, then press the recorded shortcut.
6. Press an active shortcut to create and open a new `.md` note.

QType watches the chosen folder for Finder changes. It refreshes folders and note results after changes. Select **Refresh** when a drive or file provider misses an event. Use Finder to create or rename other folders inside `QType`.

## Writing

- The name field and folder menu move or rename a saved note. QType will not replace a note with the same name.
- QType saves text automatically. The bottom edge shows the save state.
- QType checks the disk file before each save. If another app changed or moved it, QType keeps your edits open. Choose **Locate Moved File**, **Reload Disk Version**, or **Save Separate Copy** as offered.
- If a whole note folder moves, **Save Separate Copy** uses `general`, then the QType root when needed. The moved file stays unchanged.
- Use **Preview** to read Markdown. Use **Edit** to return to the source with keyboard focus and selection.
- Type `- ` for dashes, `. ` for dots, or `1. ` for numbers. QType stores dots as valid Markdown `* ` markers.
- Press Return to continue a list or task checkbox. Press Return on an empty item to end it. Use Tab and Shift-Tab for sublists.
- Press Command-Shift-L to switch a task between `[ ]` and `[x]`.
- Use the **Format** menu for bold, italic, headings, and all three list styles.
- Use the **Insert** menu to add any element from the [Markdown Guide cheat sheet](https://www.markdownguide.org/cheat-sheet/). The menu shows each available keyboard shortcut. You can also type normal Markdown syntax.
- Press Command-E for inline code, Command-K for a link, Command-T for a table, or Command-L for a task list. Command-K uses selected text as the label and selects the URL. Tab adds a row at the end of a Markdown table.
- Use Command-Shift-E for a code block. Type a language after the opening fence, or leave it empty. Command-Shift-M inserts an image with a selected relative path. **Image from File…** copies a chosen image beside the note.
- A pinned note has an Insert button with note actions and basic and extended Markdown commands. QType marks a global note shortcut unavailable if it conflicts with an app menu shortcut.
- Preview supports headings, emphasis, quotes, lists, code, rules, links, images, tables, footnotes, heading IDs, definitions, strikethrough, tasks, emoji, highlight, subscript, and superscript. Task boxes in Preview are read only; edit their Markdown to change them.
- Use the standard **Edit** menu for selection, clipboard, undo, redo, find, and replace.
- Each shortcut press opens a separate note window. Use **Open Note** in the menu bar or Command-O for recent notes and search. Use Up and Down to select a result, Return to open it, and Escape to close the list. Filter by an existing folder. Finder can open Markdown files inside the chosen QType folder with QType. Use **Open Markdown File…** to choose one in QType, or **Reveal in Finder** to show the current note.
- Unpinned note windows stay open when you work in another app. Click a note to resume editing it.
- Use the trash button to move a note to Trash. QType asks for confirmation before it moves the file.
- Use the pin button to float a resizable note above other windows. QType asks macOS to show it in eligible full-screen Spaces. Its width and height each stay within half the screen. A note created over a full-screen app pins automatically.
- Unpinned notes keep QType's app menu and Dock icon, even when another note is pinned. QType hides both when only pinned notes remain and the Dock setting is off. The menu bar control stays available.
macOS decides which full-screen apps accept floating windows. Check a pinned note in each app you use.

## Local data and permissions

QType stores notes only in your chosen folder. It stores its settings in `~/Library/Application Support/QType/settings.json` on this Mac. QType does not provide cloud sync. macOS or another app may sync a folder you choose. Choose a local folder for notes that stay on this Mac.

The folder picker grants access to the selected location. macOS may ask you to allow access to protected folders, such as Documents or Desktop. Choose a location you want QType to use. QType does not ask for Accessibility or Input Monitoring permission. It registers only the key combinations you define.

The **Start QType at login** setting is off until you enable it. macOS may ask you to approve QType in **System Settings → General → Login Items**. If registration fails, QType shows the reason.

macOS can reject a global shortcut that another app or the system has registered. QType reports that failure. Other app shortcuts and Apple Shortcuts cannot always be inspected. Use **Test** to confirm that QType receives your key combination.

This build uses a local ad hoc signature. It is intended for this Mac and is not notarized for distribution.

## Preview source

QType bundles the Markdown preview code in `Resources/MarkdownPreview.js`. The app loads it locally. It does not fetch preview code or note content from the internet. The preview packages and their notices are in `Preview/THIRD_PARTY_LICENSES.md`.

Preview reads local images from the note's folder and its subfolders. It does not load web images. Some extended Markdown forms can look different in other editors. The `.md` file stays plain text.

The checked-in bundle builds with the app. If you change `Preview/index.js` or its packages, install Node.js and run:

```sh
npm ci --prefix Preview
npm run bundle --prefix Preview
./script/build_and_run.sh --verify
```
