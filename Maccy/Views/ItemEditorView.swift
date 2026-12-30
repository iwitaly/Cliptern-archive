import AppKit
import SwiftUI

struct ItemEditorView: View {
  @Environment(AppState.self) private var appState
  @Environment(\.dismiss) private var dismiss

  let item: HistoryItemDecorator?
  private let shelf: Bool
  private let rename: Bool
  private let initialTitle: String
  private let initialPin: String?
  private let titleDisabled: Bool
  @State private var saveError: String?

  @State private var editableTitle: String
  @State private var editableContent: LargeTextView.EditorState
  @State private var selectedPin: String?
  @State private var availablePins: [String] = []
  @State private var isTextContent: Bool
  @State private var isRichText: Bool
  @State private var isContentTooLarge: Bool

  private var hasWarning: Bool {
    isContentTooLarge || (isRichText && editableContent.hasChanges)
  }

  private enum Field: Hashable {
    case title
    case pin
  }

  @FocusState private var focusedField: Field?

  init(for item: HistoryItemDecorator?, shelf: Bool = false, rename: Bool = false) {
    self.item = item
    self.shelf = shelf
    self.rename = rename
    initialTitle = item?.item.title ?? ""
    initialPin = item?.item.pin
    titleDisabled = !shelf && item?.hasImage == true
    self._editableTitle = State(initialValue: initialTitle)
    self._editableContent = State(initialValue: LargeTextView.EditorState(text: item?.previewText.string ?? ""))
    self._selectedPin = State(initialValue: initialPin)

    self._isContentTooLarge = State(initialValue: item?.previewText.isTruncated ?? false)

    // Content can only be edited safely as plain text.
    let allowText = !rename && item?.hasFileURLs != true && item?.item.imageData == nil
    self._isTextContent = State(initialValue: allowText && (item?.hasPlainText ?? true))
    self._isRichText = State(initialValue: allowText && (item?.item.rtfData != nil || item?.item.htmlData != nil))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if shelf {
        Text(item == nil ? "New Text Item" : rename ? "Rename Item" : "Edit Item")
          .font(.headline)
      }
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text("Alias", tableName: "PinsSettings")
            .frame(width: 80, alignment: .leading)

          TextField("", text: $editableTitle)
            .accessibilityLabel(Text("Alias", tableName: "PinsSettings"))
            .disabled(titleDisabled)
            .focused($focusedField, equals: .title)
            .onSubmit(saveChanges)
        }

        if !rename && initialPin != nil {
          HStack(alignment: .firstTextBaseline) {
            Text("Key", tableName: "PinsSettings")
              .frame(width: 80, alignment: .leading)

            Picker("", selection: $selectedPin) {
              ForEach(uniquePins, id: \.self) { pin in
                Text(pin).tag(pin as String?)
              }
            }
            .labelsHidden()
            .accessibilityLabel(Text("Key", tableName: "PinsSettings"))
            .focused($focusedField, equals: .pin)
            .frame(maxWidth: 220, alignment: .leading)
          }
        }
      }

      if !rename { contentSection }

      HStack {
        Spacer()
        Button(Self.cancelButtonTitle, role: .cancel) {
          dismiss()
        }
        .keyboardShortcut(.cancelAction)

        Button(Self.doneButtonTitle, action: saveChanges)
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!hasChangesToApply)
      }
    }
    .padding(16)
    .frame(minWidth: rename ? 410 : 540, minHeight: rename ? 0 : 360)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("EditItem", tableName: "PreviewItemView"))
    .onAppear {
      availablePins = appState.history.availablePins
      if shelf && !rename && !isContentTooLarge {
        DispatchQueue.main.async { editableContent.focus() }
      } else {
        focusedField = titleDisabled ? .pin : .title
      }
    }
    .onExitCommand { dismiss() }
    .alert("Could not save the item", isPresented: Binding(
      get: { saveError != nil }, set: { if !$0 { saveError = nil } }
    )) {
      Button("OK", role: .cancel) {}
    } message: { Text(verbatim: saveError ?? "") }
  }

  private var contentSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text("Content", tableName: "PinsSettings")
          .font(.headline)

        if hasWarning {
          Label {
            if isContentTooLarge {
              Text(NSLocalizedString(
                "ParagraphsTooLongToEdit",
                tableName: "PinsSettings",
                value: "Text contains paragraphs that are too long to edit.",
                comment: ""
              ))
            } else {
              Text("RichTextEditWarning", tableName: "PinsSettings")
            }
          } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
              .foregroundStyle(.orange)
          }
        }
      }

      contentEditor
    }
  }

  private static var cancelButtonTitle: String {
    appKitString("Cancel")
  }

  private static var doneButtonTitle: String {
    appKitString("Done")
  }

  private static func appKitString(_ key: String) -> String {
    guard let bundle = Bundle(identifier: "com.apple.AppKit") else {
      return key
    }

    return NSLocalizedString(key, bundle: bundle, value: key, comment: "")
  }

  @ViewBuilder
  private var contentEditor: some View {
    Group {
      if isTextContent || isRichText {
        LargeTextView(
          editorState: editableContent,
          isEditable: !isContentTooLarge,
          accessibilityLabel: NSLocalizedString("Content", tableName: "PinsSettings", comment: ""),
          onCancel: { dismiss() }
        )
          .disabled(isContentTooLarge)
          .padding(.horizontal, 8)
          .padding(.vertical, 6)
      } else {
        Text("ContentIsNotText", tableName: "PinsSettings")
          .foregroundStyle(.secondary)
          .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: .topLeading
          )
          .padding(12)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 180)
    .background {
      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(Color(nsColor: .textBackgroundColor))
    }
    .overlay {
      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
    }
    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
  }

  private var uniquePins: [String] {
    HistoryItem.sortedPins(Set(availablePins + [initialPin, selectedPin].compactMap { $0 }))
  }

  private var hasChangesToApply: Bool {
    if item == nil { return editableContent.hasChanges }
    let titleChanged = !titleDisabled && editableTitle != initialTitle
    let pinChanged = selectedPin != nil && selectedPin != initialPin
    let contentChanged = (isTextContent || isRichText) && editableContent.hasChanges
    return titleChanged || pinChanged || contentChanged
  }

  private func applyChanges(to item: HistoryItemDecorator, title: String) {
    if let selectedPin, selectedPin != initialPin {
      appState.history.updatePin(item.item, to: selectedPin)
    }

    let historyItem = item.item
    let contentChanged = (isTextContent || isRichText) && editableContent.hasChanges &&
      editableContent.text != item.previewText.string
    if contentChanged {
      let autoTitle = initialTitle == historyItem.generateTitle()
      let previous = historyItem.contents
      historyItem.contents = [
        HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(editableContent.text.utf8))
      ]
      previous.forEach(Storage.shared.context.delete)
      if autoTitle { historyItem.title = historyItem.generateTitle() }
    }
    if !titleDisabled && title != initialTitle {
      historyItem.title = title.isEmpty && historyItem.imageData == nil ? historyItem.generateTitle() : title
    }
    item.title = historyItem.title
  }

  private func saveChanges() {
    guard hasChangesToApply else { return }
    if editableContent.hasChanges && editableContent.text.isEmpty {
      saveError = "Enter some text first."
      return
    }
    let title = editableTitle.removingScalarsUnsafeForTitleLayout()
    do {
      if let item {
        // Another copy can supersede the original while its editor is open.
        guard !shelf || appState.history.items.contains(item) else {
          saveError = "This item changed or was removed. Copy your edits before closing."
          return
        }
        applyChanges(to: item, title: title)
        try Storage.shared.context.save()
        if shelf { appState.revealSavedShelfItem(item) }
      } else {
        try appState.saveNewShelfText(editableContent.text, title: title)
      }
      dismiss()
    } catch {
      saveError = error.localizedDescription
    }
  }
}
