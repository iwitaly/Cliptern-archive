import AppKit.NSEvent
import Defaults

extension ShelfAction {
  // The Select action in Shortcuts can run without a visible shelf.
  // Preserve the copy-only behavior of existing automations.
  init?(shortcutModifiers flags: NSEvent.ModifierFlags) {
    let pasteByDefault = Defaults[.pasteByDefault]
    let pasteKey: NSEvent.ModifierFlags = pasteByDefault ? .command : .option
    let copyKey: NSEvent.ModifierFlags = pasteByDefault ? .option : .command
    if flags == copyKey || (flags.isEmpty && !pasteByDefault) {
      self = .copy
    } else if flags.isEmpty || flags == pasteKey || flags == pasteKey.union(.shift) {
      self.init(flags: flags.intersection(.shift), pastePlainByDefault: Defaults[.shelfPastePlain])
    } else {
      return nil
    }
  }
}
