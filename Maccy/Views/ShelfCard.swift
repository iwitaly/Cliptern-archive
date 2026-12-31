import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A compact preview and the larger, read-only preview share the same rendering
/// path. Neither view dereferences a copied web link or renders arbitrary HTML.
struct ShelfCard: View {
  let item: HistoryItemDecorator
  let selected: Bool
  let index: Int

  var body: some View {
    ShelfPreview(item: item, index: index, expanded: false)
      .clipShape(.rect(cornerRadius: 16, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .strokeBorder(.primary.opacity(0.10), lineWidth: 0.75)
      }
      .overlay {
        if selected {
          RoundedRectangle(cornerRadius: 19, style: .continuous)
            .inset(by: -2.5)
            .stroke(Color.blue, lineWidth: 3)
            .allowsHitTesting(false)
        }
      }
      .shadow(color: .black.opacity(selected ? 0.16 : 0.08), radius: 5, y: 2)
      .contentShape(.rect(cornerRadius: 16, style: .continuous))
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("shelf-item-\(index)")
      .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
  }
}

struct ShelfDetail: View {
  let item: HistoryItemDecorator

  var body: some View {
    ShelfPreview(item: item, index: nil, expanded: true)
      .id(item.id)
      .clipShape(.rect(cornerRadius: 20, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .strokeBorder(.primary.opacity(0.14), lineWidth: 1)
      }
  }
}

private struct ShelfPreview: View {
  let item: HistoryItemDecorator
  let index: Int?
  let expanded: Bool
  private let renderer = ShelfRenderer.shared

  @State private var artwork: ShelfThumbnail?
  @State private var finished = false
  @State private var styledText: AttributedString?
  @State private var alias: String?
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let summary = ShelfSummary(item)
    VStack(alignment: .leading, spacing: 0) {
      header(summary)
      preview(summary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
      footer(summary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(scheme == .dark ? Color(white: 0.15) : Color(white: 0.998))
    .onChange(of: item.title, initial: true) { _, title in
      // Never call generateTitle on image data here. It queues recognition.
      if title.isEmpty {
        alias = nil
      } else if summary.kind == .image || item.item.universalClipboard && !summary.files.isEmpty {
        alias = title.shortened(to: 120)
      } else if title == item.previewText.string {
        alias = nil
      } else {
        alias = title == item.item.generateTitle() ? nil : title.shortened(to: 120)
      }
    }
    .task(id: item.id) {
      artwork = nil
      styledText = nil
      finished = false
      if summary.kind == .richText, let data = item.item.rtfData, data.count < 256_000, let rtf = item.item.rtf {
        styledText = Self.formatted(rtf, expanded: expanded)
      }
      if let input = summary.artworkSource {
        let thumbnail = await renderer.image(
          for: item.id, input: input, maximum: expanded ? 2_048 : 640
        )
        guard !Task.isCancelled else { return }
        artwork = thumbnail
      }
      finished = true
    }
    // Keep decoded data alive only for visible cards and a bounded render cache.
    .onDisappear { artwork = nil }
  }

  // Preserve emphasis and monospaced runs without importing document
  // backgrounds, oversized fonts, remote images or clickable links.
  private static func formatted(_ source: NSAttributedString, expanded: Bool) -> AttributedString? {
    let prefix = String(source.string.prefix(expanded ? 80_000 : 1_400))
    guard !prefix.isEmpty else { return nil }
    let result = NSMutableAttributedString(string: prefix)
    source.enumerateAttribute(.font, in: NSRange(location: 0, length: result.length)) { value, range, _ in
      let traits = (value as? NSFont)?.fontDescriptor.symbolicTraits ?? []
      let size: CGFloat = expanded ? 17 : 14
      let weight: NSFont.Weight = traits.contains(.bold) ? .bold : .regular
      var font = traits.contains(.monoSpace) ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        : NSFont.systemFont(ofSize: size, weight: weight)
      if traits.contains(.italic) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
      result.addAttribute(.font, value: font, range: range)
    }
    return try? AttributedString(result, including: \.appKit)
  }

  private func header(_ summary: ShelfSummary) -> some View {
    HStack(spacing: 5) {
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: summary.application)
          .font(.system(size: expanded ? 16 : 14, weight: .semibold))
          .lineLimit(1)
        Text(item.item.lastCopiedAt, style: .relative)
          .font(.system(size: expanded ? 13 : 11, weight: .medium))
          .lineLimit(1)
          .foregroundStyle(.white.opacity(0.9))
      }
      if item.isPinned {
        Image(systemName: "pin.fill").font(.system(size: 11))
          .accessibilityLabel("Pinned")
      }
      Spacer(minLength: 2)
      if item.item.universalClipboard {
        Image(systemName: "icloud.fill").font(.system(size: 22))
      } else if item.applicationImage.bundleIdentifier == nil {
        Image(systemName: "clipboard").font(.system(size: 21))
      } else {
        Image(nsImage: item.applicationImage.nsImage)
          .resizable().interpolation(.high).scaledToFit()
          .frame(width: 49, height: 49)
          .shadow(color: .black.opacity(0.17), radius: 2, y: 1)
          .accessibilityHidden(true)
      }
    }
    .padding(.leading, expanded ? 18 : 13)
    .padding(.trailing, 6)
    .frame(height: expanded ? 56 : 49)
    .foregroundStyle(.white)
    .background(summary.tint.gradient)
  }

  @ViewBuilder
  private func preview(_ summary: ShelfSummary) -> some View {
    if let artwork {
      ZStack {
        Color.primary.opacity(0.04)
        if [.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(artwork.image.alphaInfo) {
          Canvas { context, size in
            let side: CGFloat = 10
            for row in 0..<Int(ceil(size.height / side)) {
              for column in stride(from: row % 2, to: Int(ceil(size.width / side)), by: 2) {
                let tile = CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)
                context.fill(Path(tile), with: .color(.primary.opacity(0.045)))
              }
            }
          }
        }
        Image(decorative: artwork.image, scale: 1)
          .resizable().interpolation(.high).scaledToFit()
      }
      .accessibilityLabel(artwork.dimensions ?? summary.kind.title)
    } else if summary.artworkSource != nil && !finished {
      ProgressView().controlSize(.small)
    } else if !summary.files.isEmpty {
      files(summary.files)
    } else if summary.kind == .image {
      Image(systemName: "photo.badge.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
        .accessibilityLabel("Image unavailable")
    } else if let color = summary.swatch {
      VStack(spacing: 8) {
        color
          .clipShape(.rect(cornerRadius: 9))
          .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)) }
        Text(verbatim: summary.text).font(.system(size: expanded ? 21 : 14, weight: .medium, design: .monospaced))
      }.padding(expanded ? 24 : 10)
    } else if summary.kind == .richText, let styledText {
      if expanded {
        ScrollView {
          Text(styledText).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
      } else {
        Text(styledText).lineSpacing(2).lineLimit(12)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .padding(.horizontal, 13).padding(.vertical, 10)
      }
    } else if expanded {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(Array(Self.paragraphs(item.previewText.string).enumerated()), id: \.offset) { _, paragraph in
            Text(verbatim: paragraph.isEmpty ? " " : paragraph)
              .font(.system(size: 17))
              .lineSpacing(3)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .padding(20)
      }
    } else if let host = summary.host {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 6) {
          Image(systemName: "link").foregroundStyle(summary.tint)
          Text(verbatim: host).font(.system(size: 16, weight: .semibold)).lineLimit(2)
        }
        Text(verbatim: summary.text)
          .foregroundStyle(.secondary)
          .font(.system(size: 13))
          .lineLimit(4)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(13)
    } else {
      Text(verbatim: summary.text)
        .font(.system(size: 14))
        .lineSpacing(2)
        .lineLimit(12)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }
  }

  private static func paragraphs(_ text: String) -> [String] {
    // Bound layout work for very large payloads. The original copy remains intact.
    let prefix = text.prefix(80_000)
    let paragraphs = String(prefix).removingScalarsUnsafeForTitleLayout().components(separatedBy: "\n")
    return paragraphs + (prefix.endIndex != text.endIndex ? ["…"] : [])
  }

  @ViewBuilder
  private func files(_ urls: [URL]) -> some View {
    if urls.count == 1, let url = urls.first {
      VStack(spacing: 8) {
        fileIcon(url).frame(maxHeight: expanded ? 128 : 64)
        Text(verbatim: url.lastPathComponent.removingScalarsUnsafeForTitleLayout())
          .font(.system(size: expanded ? 18 : 13, weight: .medium))
          .lineLimit(2)
          .multilineTextAlignment(.center)
      }.padding(9)
    } else {
      let rows = LazyVStack(alignment: .leading, spacing: 6) {
        ForEach(Array(urls.prefix(expanded ? urls.count : 4).enumerated()), id: \.offset) { _, url in
          HStack(spacing: 8) {
            fileIcon(url).frame(width: 25, height: 25)
            Text(verbatim: url.lastPathComponent.removingScalarsUnsafeForTitleLayout()).lineLimit(1)
          }
        }
      }.padding(10)
      if expanded { ScrollView { rows } } else { rows }
    }
  }

  private func fileIcon(_ url: URL) -> some View {
    let type = UTType(filenameExtension: url.pathExtension) ?? (url.hasDirectoryPath ? .folder : .data)
    return Image(nsImage: NSWorkspace.shared.icon(for: type)).resizable().scaledToFit()
  }

  private func footer(_ summary: ShelfSummary) -> some View {
    HStack(spacing: 5) {
      Image(systemName: summary.kind.symbol)
      if let alias {
        Text(verbatim: alias)
          .fontWeight(.medium)
        if let dimensions = artwork?.dimensions {
          Text(verbatim: dimensions).monospacedDigit().layoutPriority(1)
        }
      } else if let file = summary.files.first {
        Text(verbatim: summary.files.count == 1 ? file.lastPathComponent.removingScalarsUnsafeForTitleLayout()
              : "\(summary.files.count) files")
      } else if let dimensions = artwork?.dimensions {
        Text(verbatim: dimensions).monospacedDigit()
      } else if (summary.kind == .text || summary.kind == .richText) && !item.previewText.isTruncated {
        let count = item.previewText.string.count
        Text(verbatim: "\(count) " + (count == 1 ? "character" : "characters"))
      } else {
        Text(verbatim: summary.kind.title)
      }
      Spacer(minLength: 0)
      if !expanded, let position = item.multiSelectionIndex {
        Text(verbatim: "\(position + 1)")
          .font(.system(size: 12, weight: .bold).monospacedDigit())
          .foregroundStyle(.white)
          .padding(.horizontal, 5)
          .frame(minWidth: 20, minHeight: 20)
          .background(Color.blue, in: Capsule())
          .layoutPriority(1)
          .accessibilityLabel("Selection \(position + 1)")
      } else if let index, (0..<9).contains(index) {
        Text(verbatim: "⌘\(index + 1)")
          .monospacedDigit()
          .fontWeight(.medium)
          .padding(.horizontal, 4).padding(.vertical, 1)
          .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 4))
      } else if expanded {
        Text(item.item.lastCopiedAt, format: .dateTime.day().month().hour().minute())
      }
    }
    .font(.system(size: expanded ? 13 : 11))
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .padding(.horizontal, expanded ? 18 : 12)
    .frame(height: expanded ? 37 : 28)
    .background(.primary.opacity(0.025))
  }
}

private struct ShelfSummary {
  enum Kind {
    case text, richText, link, files, image, color

    var title: String {
      switch self {
      case .text: "Text"
      case .richText: "Rich text"
      case .link: "Link"
      case .files: "Files"
      case .image: "Image"
      case .color: "Color"
      }
    }

    var symbol: String {
      switch self {
      case .text: "text.alignleft"
      case .richText: "textformat"
      case .link: "link"
      case .files: "doc.on.doc"
      case .image: "photo"
      case .color: "paintpalette"
      }
    }
  }

  let kind: Kind
  let application: String
  let tint: Color
  let text: String
  let files: [URL]
  var host: String?
  var swatch: Color?
  var artworkSource: ShelfSource?

  // Resolve each source name once. Icons are cached separately by Maccy.
  private static var appNames: [String: String] = [:]

  private static func source(_ item: HistoryItemDecorator) -> String {
    if item.item.universalClipboard { return "iCloud" }
    guard let bundle = item.item.application, !bundle.isEmpty else { return "Clipboard" }
    if let name = appNames[bundle] { return name }
    let name = item.application ?? bundle.split(separator: ".").last.map(String.init) ?? bundle
    appNames[bundle] = name
    return name
  }

  init(_ item: HistoryItemDecorator) {
    application = Self.source(item)
    let base = item.item.application ?? application
    let hash = base.utf8.reduce(UInt32(5381)) { ($0 &* 33) &+ UInt32($1) }
    // Keep a consistent hue for each source, including after the app restarts.
    let hues: [Double] = [0.60, 0.70, 0.92, 0.51, 0.04, 0.79, 0.41, 0.64, 0.985]
    let hue: Double = switch base.lowercased() {
    case "com.apple.safari": 0.588
    case "com.apple.finder": 0.625
    case "com.apple.notes": 0.095
    case "com.google.chrome": 0.021
    case "com.apple.preview": 0.528
    case "com.openai.chat", "com.openai.codex": 0.467
    case "com.tinyspeck.slackmacgap": 0.839
    case "ru.keepcoder.telegram", "org.telegram.desktop": 0.559
    default: hues[Int(hash) % hues.count]
    }
    let brightness = (0.40...0.56).contains(hue) ? 0.49 : 0.66
    tint = Color(hue: hue, saturation: 0.77, brightness: brightness)
    files = item.item.fileURLs
    let raw = item.previewText.string.isEmpty ? item.title : item.previewText.string
    text = String(raw.prefix(1_400)).removingScalarsUnsafeForTitleLayout()
      .trimmingCharacters(in: .whitespacesAndNewlines)

    if !files.isEmpty {
      kind = .files
      if files.count == 1, let file = files.first, file.isFileURL, file.host?.isEmpty != false,
         let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .image) || type.conforms(to: .pdf) {
        artworkSource = .localFile(file, pdf: type.conforms(to: .pdf))
      }
    } else if let image = item.item.contents.first(where: { content in
      StorageType.images.types.contains { $0.rawValue == content.type }
    }) {
      kind = .image
      if let data = image.value { artworkSource = .bytes(data) }
    } else if text.hasPrefix("#"), let color = Self.color(text) {
      kind = .color
      swatch = color
    } else if text.lowercased().hasPrefix("http"), let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              !text.contains(where: \.isWhitespace), let domain = url.host {
      kind = .link
      host = domain
    } else {
      kind = item.item.contents.contains { $0.type == NSPasteboard.PasteboardType.rtf.rawValue ||
        $0.type == NSPasteboard.PasteboardType.html.rawValue } ? .richText : .text
    }
  }

  fileprivate static func color(_ value: String) -> Color? {
    var hex = String(value.dropFirst())
    if [3, 4].contains(hex.count) { hex = hex.map { "\($0)\($0)" }.joined() }
    guard [6, 8].contains(hex.count), let bits = UInt32(hex, radix: 16) else { return nil }
    let rgb = hex.count == 6 ? bits : (bits >> 8)
    let alpha = hex.count == 6 ? 1.0 : Double(bits & 255) / 255
    return Color(.sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                 blue: Double(rgb & 255) / 255, opacity: alpha)
  }
}

// Only immutable data crosses actors. Do not materialize a full NSImage on
// the main thread just to decide whether a card is an image.
nonisolated enum ShelfSource: Sendable {
  case bytes(Data)
  case localFile(URL, pdf: Bool)
}

nonisolated struct ShelfThumbnail: Sendable {
  let image: CGImage
  let dimensions: String?
}

actor ShelfRenderer {
  // Capture the renderer when each view is created. Retiring the entire cache
  // means a late decode from the old panel cannot refill the next session.
  @MainActor private(set) static var shared = ShelfRenderer()

  @MainActor static func endSession() {
    shared = ShelfRenderer()
  }

  private let cache = NSCache<NSString, Entry>()

  private nonisolated final class Entry {
    let value: ShelfThumbnail
    init(_ value: ShelfThumbnail) { self.value = value }
  }

  init() {
    cache.totalCostLimit = 32 * 1024 * 1024
    cache.countLimit = 64
  }

  func image(for id: UUID, input: ShelfSource, maximum: Int) -> ShelfThumbnail? {
    let key = "\(id)-\(maximum)" as NSString
    if let cached = cache.object(forKey: key) { return cached.value }
    guard !Task.isCancelled else { return nil }
    let source: CGImageSource?
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    switch input {
    case .bytes(let data):
      source = CGImageSourceCreateWithData(data as CFData, options)
    case .localFile(let url, let pdf):
      // Avoid initiating iCloud downloads and tolerate inaccessible or moved files.
      guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isUbiquitousItemKey,
                                                          .ubiquitousItemDownloadingStatusKey, .volumeIsLocalKey]),
            values.isRegularFile == true, values.volumeIsLocal == true,
            values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus != .notDownloaded
      else { return nil }
      if pdf {
        guard let image = renderPDF(url, maximum: maximum), !Task.isCancelled else { return nil }
        cache.setObject(Entry(image), forKey: key, cost: image.image.bytesPerRow * image.image.height)
        return image
      }
      source = CGImageSourceCreateWithURL(url as CFURL, options)
    }
    guard let source, !Task.isCancelled else { return nil }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let thumbnailOptions: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maximum,
      kCGImageSourceShouldCacheImmediately: true
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
      return nil
    }
    var dimensions: String?
    if let w = properties?[kCGImagePropertyPixelWidth] as? Int,
       let h = properties?[kCGImagePropertyPixelHeight] as? Int {
      let rotated = (properties?[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
      dimensions = rotated ? "\(h) × \(w)" : "\(w) × \(h)"
    }
    let thumbnail = ShelfThumbnail(image: image, dimensions: dimensions)
    if !Task.isCancelled {
      cache.setObject(Entry(thumbnail), forKey: key, cost: image.bytesPerRow * image.height)
    }
    return thumbnail
  }

  private func renderPDF(_ url: URL, maximum: Int) -> ShelfThumbnail? {
    guard let document = CGPDFDocument(url as CFURL), !document.isEncrypted, let page = document.page(at: 1) else {
      return nil
    }
    let box = page.getBoxRect(.cropBox)
    guard box.width > 0, box.height > 0, box.width.isFinite, box.height.isFinite else { return nil }
    let rotated = abs(page.rotationAngle % 180) == 90
    let scale = CGFloat(maximum) / max(box.width, box.height)
    guard scale.isFinite, scale > 0 else { return nil }
    let width = max(1, Int(((rotated ? box.height : box.width) * scale).rounded()))
    let height = max(1, Int(((rotated ? box.width : box.height) * scale).rounded()))
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(rect)
    context.concatenate(page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(page)
    guard let cgImage = context.makeImage() else { return nil }
    return ShelfThumbnail(image: cgImage, dimensions: nil)
  }
}

extension HistoryItemDecorator {
  // Filter on types and the existing short preview without reading image bytes.
  var shelfContentKind: ShelfFilter.Kind {
    if item.contents.contains(where: { $0.type == NSPasteboard.PasteboardType.fileURL.rawValue }) { return .files }
    if item.contents.contains(where: { data in StorageType.images.types.contains { $0.rawValue == data.type } }) {
      return .images
    }
    let value = previewText.string.prefix(1400).trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("#"), ShelfSummary.color(value) != nil { return .colors }
    if value.lowercased().hasPrefix("http"), !value.contains(where: \.isWhitespace),
       let url = URL(string: value), let scheme = url.scheme?.lowercased(),
       ["http", "https"].contains(scheme), url.host != nil { return .links }
    return .text
  }
}
