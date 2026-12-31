<div align="center">
  <img src="docs/assets/cliptern.png" alt="" width="104">
  <h1>Cliptern</h1>
  <p><strong>A free, open-source clipboard manager for macOS.</strong><br>
  Press <kbd>⇧⌘V</kbd> to browse your clips across the bottom of the screen.</p>
  <p>
    <a href="https://github.com/iwitaly/Cliptern/releases/download/v3.1.3/Cliptern-3.1.3.dmg"><strong>Download for Mac</strong></a> ·
    <a href="#install">Homebrew</a> ·
    <a href="https://github.com/iwitaly/Cliptern/releases">Release notes</a> ·
    <a href="README.zh-CN.md">简体中文</a>
  </p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/shelf-dark.png">
  <img src="docs/assets/shelf-light.png" alt="Cliptern shelf with sample clips from Preview, Notes, Safari and TextEdit" width="100%">
</picture>

Find a link you copied this morning, paste a quote without its formatting, or fill out a form from several clips. Each card shows a preview and the source app when available. Your history stays on your Mac.

## Install

**macOS 14 or later · Apple silicon and Intel**

Choose one method. Both install the same universal app.

**Homebrew**

```sh
brew install --cask iwitaly/tap/cliptern
```

**Disk image**

[Download Cliptern 3.1.3](https://github.com/iwitaly/Cliptern/releases/download/v3.1.3/Cliptern-3.1.3.dmg), open the disk image and drag **Cliptern** into **Applications**. Eject the image.

> [!IMPORTANT]
> The public build is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. If you already use a personally signed build of Maccy Extended, [update it in place](docs/BUILDING.md) to keep your signing identity and avoid a second copy.

<details>
<summary>Verify the disk image or update Cliptern</summary>

Download the [SHA-256 file](https://github.com/iwitaly/Cliptern/releases/download/v3.1.3/Cliptern-3.1.3.dmg.sha256) into the same folder as the disk image. From that folder, run

```sh
shasum -a 256 -c Cliptern-3.1.3.dmg.sha256
```

You should see `Cliptern-3.1.3.dmg: OK`. A matching checksum confirms that the file matches the published download. If macOS blocks the app, only allow it in **System Settings → Privacy & Security** if you trust the source.

To update a Homebrew installation, run `brew upgrade --cask iwitaly/tap/cliptern`. For a manual installation, quit Cliptern and replace the app in Applications with the [latest release](https://github.com/iwitaly/Cliptern/releases/latest).

</details>

## First launch

1. Open **Cliptern** from Applications. Its icon appears in the menu bar.
2. Copy two pieces of text. Click where you want to paste and press **⇧⌘V**.
3. Use **←** or **→** to pick the earlier clip. Press **Return** to paste it, or **Shift + Return** for plain text.

**If the destination stays empty**, press **⌘V** to paste the selected clip manually. To enable automatic paste, open the shelf from the destination app and choose **Enable auto-paste…**.

- On macOS 27.3 or later, open **System Settings → Privacy & Security → System & App Protection Override**. Allow Cliptern to control only the apps where you want automatic paste.
- On earlier versions, look under **Privacy & Security → Accessibility**.

[Shortcut not opening the shelf?](docs/keyboard-shortcut-password-fields.md)

## Paste several clips

Select a range with **Shift + arrows**, or **⌘-click** individual cards in the order you want. The numbers on the cards show the paste order.

| What you want to do | How to do it |
| --- | --- |
| Combine several quotes in one note | Press **Return**. Text clips go on separate lines by default. Choose a space or comma in **Settings → General → Join text clips**. |
| Fill in a name, email and address | Select the three clips and press **⇧⌘C** to start **Paste Queue**. Press **⌘V** in each field, using **Tab** to move between them. |

Paste Queue needs **Input Monitoring** to detect **⌘V** in other apps. It stops when you copy something new or after five minutes of inactivity. Pasting a group with **Return** works without Input Monitoring. Support for multiple images and files depends on the receiving app.

## Keyboard shortcuts

| Keys | Action |
| --- | --- |
| **⇧⌘V** | Show or hide the shelf |
| **←** / **→** | Browse clips |
| **⌘F** or start typing | Search history |
| **Space** | Toggle a larger preview while browsing |
| **Return** or double-click | Paste with original formatting by default |
| **Shift + Return** | Paste as plain text by default |
| **⌘1** … **⌘9** | Paste a numbered card |
| **⌘C** or **⌥Return** | Copy the selection without pasting |
| **Shift + arrows** or **⌘-click** | Select several cards |
| **⇧⌘C** | Queue two or more selected clips for pasting one at a time |
| **⌫ Backspace** | Delete selected cards while browsing. In a text field, edit the text. |
| **⌘Z** | Undo the last deletion, including a group of cards, while the shelf is open (3.1.2+). |
| **⇧⌘N** | Create a pinboard |
| **⌘,** | Open settings |
| **Esc** | Dismiss the preview, clear the search or close the shelf |

Under **Settings → General → Paste format**, choose your usual format. Hold **Shift** to use the other format for one paste.

<details>
<summary>More ways to browse and organize clips</summary>

- Filter by source app, clip type or time. Use **⌘↑** and **⌘↓** to jump to the first or last card.
- Right-click a card to pin it. Group reusable clips on named, color-coded pinboards.
- Press **⌘N** to create a text clip, **⌘E** to edit one or **⌘R** to rename a card.
- Drag the top edge to resize the shelf. Under **Settings → Appearance**, adjust card width or pick **System**, **Light** or **Dark**.

</details>

## Privacy and history

**Ignore passwords** is on by default under **Settings → Privacy**. It skips clips identified as coming from supported password managers, including Apple Passwords and 1Password. A password copied as ordinary text can still enter history. Cliptern always skips items marked as concealed.

**Settings → History** keeps up to 999 unpinned clips by default, with no time limit. You can expire clips after 7, 30 or 90 days. Shortening that period can delete older clips immediately. Pinned clips are exempt from both limits.

## Build or update locally

See the [build guide](docs/BUILDING.md) for Xcode setup, choosing a signing certificate, running tests and packaging a DMG. Cliptern keeps the history and settings of Maccy Extended. Its data is separate from the original Maccy.

## Credits

Cliptern is an independently maintained fork of [Maccy](https://github.com/p0deje/Maccy) by [Alex Rodionov](https://github.com/p0deje) and [contributors](https://github.com/p0deje/Maccy/graphs/contributors). The full-width shelf, pinboards and Paste Queue are developed here in Cliptern.

[MIT license](LICENSE)
