# Using Fold

## Use the shelf

Copy some text, a link, an image or a Finder item. If macOS asks, allow Fold to read the clipboard. Open the shelf with **Control–Option–V** or the menu bar icon. Start typing to search. Use **↑** and **↓** to change the selection.

| Action | Shortcut |
| --- | --- |
| Open or close the shelf | ⌃⌥V, configurable in General |
| Paste the next clip from Paste Stack | Off by default. Turn on ⌃⌥⇧V in General, configurable |
| Find a clip | Type anywhere in the list, or press ⌘F |
| Copy or paste to the named app | Return or double-click |
| Copy only | ⌘C with a clip selected |
| Use plain text, image text, or file path | ⌥Return |
| Open link in browser or reveal file in Finder | ⌘O |
| Show or hide a larger preview | Space with the list focused |
| Open clip actions | ⌘K or right-click a row |
| Add selected clip to Paste Stack | ⌘S |
| Toggle Favorites | ⌘D |
| Open History, Favorites or another pinboard | ⌘1 through ⌘9 |
| Create a pinboard | ⌘N |
| Remove from the current board, or delete everywhere from History | Delete |
| Undo a recent deletion | ⌘Z with the list focused, or click Undo within 8 seconds |
| Clear search, leave the field, close a preview or dismiss Fold | Escape |
| Open Settings | ⌘, |
| Quit Fold | ⌘Q |

**Return follows the button.** When it says **Copy**, press ⌘V in the destination app. When it says **Paste into Notes**, for example, Fold waits for Notes to have focus and checks that the clipboard is unchanged before sending ⌘V. Turn on **Auto Paste** in General and grant Accessibility access for one-step pasting. Clipboard read permission is separate. You can use history without granting Accessibility access.

**Paste Previous** is optional. Record a global shortcut in General to restore the item you just replaced. It follows Auto Paste and private authentication settings. If Fold cannot identify the previous copy, it opens the shelf. For any global shortcut, use Control, Option or Shift–Command with a letter or number.

**Paste Stack** queues up to 50 clips and pastes them one by one, oldest or newest first. Click Paste Stack in the shelf, or right-click the menu bar icon and choose **Start Paste Stack**, then copy. **⌘S** adds the selected clip. Click **Paste Next** in the panel to paste one clip. The global shortcut is off by default. Turn it on in General and each press of **Control–Option–Shift–V** pastes one clip. Fold holds quick presses and waits half a second after each ⌘V, because an app never says when it has read the clipboard. An app that takes longer can paste the wrong clip. Private clips stay masked and still ask for authentication.

### Find and organize clips

- Search across the clip name, source app, type, preview text and recognized image text. Try `safari 241`, `app:Safari type:link`, `type:image invoice` or `type:private`. Exact phrases rank ahead of separate words and fuzzy matches. The search stays in place as you switch boards. When a board has no results, choose **Search All History** to look elsewhere.
- Fold builds link titles locally from the address. It never fetches page titles. **Rename Clip** changes only the searchable label. Clear a name to restore the automatic title.
- Turn on **Compact Shelf** in General to start with the search field and list. Press Space from the list to expand it.
- Press **⌘K** or right-click a clip to [choose what to paste](CLIP_ACTIONS.md). You can strip tracking parameters, copy text from a screenshot, format JSON or paste a file path. The original stays in history.
- Drag a row onto a pinboard or use **Actions → Pinboards**. The drag carries only an internal reference. **Add Clips from History** lets you pin several items at once. In **Settings → Pinboards**, rename and reorder boards, manage their contents or open a board.
- Removing a clip from a board keeps it in history. **Delete Everywhere** removes it from every board. **Clear** is available in unfiltered History in the split view and in Capture settings. It asks for confirmation and permanently removes the indicated unpinned clips, including private ones. Pinned clips and original Finder files stay intact.

## Private Clips

**Save Private Clips is on by default.** Fold keeps supported copies marked confidential, including password-manager copies. It also looks for common API keys, private keys, tokens, password assignments and verification codes. Detection is approximate. It can miss unmarked passwords or flag ordinary numbers. Use **⌘K → Make Private** on any clip, or **Remove Protection** to make its contents visible again.

- Private clips use the same history, pinboards and retention limits as ordinary clips, including after a restart. Search by name, source or category. The list never shows the value, thumbnail or extracted text. Choose a nonsensitive name because names are visible before authentication.
- Copy or paste a masked clip directly. Fold uses macOS authentication, such as Touch ID or the Mac password, and keeps the preview hidden. **Reveal** shows the selected clip for up to 15 seconds. Changing selection or closing the shelf hides it sooner.
- The default authentication window is one minute from successful verification. Choose **Every time** or a different duration in **Settings → Private Clips**. Sleep, screen lock, user switching and **Lock Private Clips** end access immediately.
- Restoring a private clip places its contents on the system clipboard, where other apps with clipboard access can read them. Fold marks the copy confidential and clears its own unchanged copy after one minute by default, or when you lock private clips or quit. Copying something else cancels that cleanup for the older value. The history entry remains available.
- Turning off **Save Private Clips** skips copies marked or detected as private at capture time. Previously saved clips stay protected. You can still make a clip private, and image text recognition can protect an image after capture. Use Pause to keep a copy out of Fold entirely.

## Settings and storage

Open the gear in the shelf header or right-click the menu bar icon and choose **Settings…**.

- **General** includes Open at Login, Compact Shelf, Auto Paste, shortcuts and update controls. If login approval is required, open Login Items from Settings. Automatic updates are off by default.
- **Capture** controls recording, pause duration, image text search, retention, storage usage and excluded apps. To repair denied access, open **System Settings → Privacy & Security → Paste from Other Apps**. For a timed pause, right-click the menu bar icon and choose **Pause for 15 Minutes**. Resuming leaves copies made during the pause out of history.
- **Search Text in Images** uses Vision on this Mac. Text may take a moment to appear. Fold skips images already marked private. If recognition finds a likely secret, Fold protects the image and discards the extracted text. An unmarked image can be visible while recognition is pending. Disabling the feature removes the saved search text.
- Fold checks for clipboard changes about every 100 ms. Rapid copies can still be missed. If Fold sees a gap between copies, Paste Previous opens the shelf so you can choose the right clip. Exclusions use the app in front at the time of sampling. Switching apps immediately can affect attribution. Fold ignores transient and autogenerated items unless they also carry a confidential marker. Unsupported formats and copies over 20 MiB are ignored.
- A new library starts without a count or age limit. Unpinned clips share a 256 MiB payload budget. Set a count or age limit in Capture to remove older copies sooner. Fold previews the number of clips an immediate reduction would remove. Favorites and other pinned clips are exempt.
- File clips refer to originals. If macOS requires access, Fold asks you to select the original item and saves the resulting file grant with the encrypted clip.

### Upgrading an existing library

Fold stores the history index and clip files in `~/Library/Application Support/Fold/`. Each file is encrypted and authenticated with AES-GCM. The random 256-bit key lives in your Mac’s login Keychain. The authentication prompt controls access within Fold. It does not protect against software that already has access to both the key and the files.

On first launch, Fold stages and verifies encrypted copies of the existing payloads, then atomically replaces the index before cleaning up the old files. Allow extra disk space for this migration. **Older versions cannot read the encrypted library.** Back up the original library securely before upgrading if you may need to return to an older version. Older backups may still contain plaintext.

Keep the matching Keychain and history files together when moving Macs or restoring backups. Losing the key makes the encrypted history unreadable. If Fold cannot access the key or verify the index, it stops capture and offers **Try Again**. Unlock or restore the original login Keychain and retry.
