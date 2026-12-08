import AppKit
import ImageIO
import SwiftUI
import WidgetKit

// MARK: - Posters (downsampled so the extension stays well under its memory limit)

private let imageCache = NSCache<NSString, NSImage>()

private func downsampled(_ url: URL, maxPixels: Int) -> NSImage? {
    let key = "\(url.path)#\(maxPixels)" as NSString
    if let hit = imageCache.object(forKey: key) { return hit }
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixels,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
    let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    imageCache.setObject(img, forKey: key)
    return img
}

extension FeedItem {
    func poster() -> NSImage? {
        posterFile.flatMap { downsampled(FeedPaths.postersDir.appendingPathComponent($0), maxPixels: 300) }
    }
}

// MARK: - Timeline

struct NextUpEntry: TimelineEntry {
    let date: Date
    let feed: NextUpFeed
}

struct NextUpProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextUpEntry { NextUpEntry(date: .now, feed: .empty) }

    private func current() -> NextUpEntry { NextUpEntry(date: .now, feed: FeedStore.load() ?? .empty) }

    func getSnapshot(in context: Context, completion: @escaping (NextUpEntry) -> Void) {
        completion(current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextUpEntry>) -> Void) {
        // The menu bar app asks for a reload whenever it has new data; this is only a fallback.
        completion(Timeline(entries: [current()], policy: .after(.now.addingTimeInterval(3600))))
    }
}

// MARK: - Pieces

private struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
            .tracking(0.9)
            .foregroundStyle(Brand.violet)
    }
}

private struct PosterTile: View {
    let item: FeedItem
    let width: CGFloat
    let height: CGFloat
    var showText = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack {
                if let img = item.poster() {
                    Image(nsImage: img)
                        .resizable()
                        .widgetAccentedRenderingMode(.fullColor)
                        .aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [Brand.dusk, Brand.night], startPoint: .top, endPoint: .bottom)
                    Text(item.title).font(.system(size: 9, weight: .bold)).foregroundStyle(Brand.mist)
                        .multilineTextAlignment(.center).padding(4)
                }
            }
            .frame(width: width, height: height)
            .clipped()
            .overlay(alignment: .bottom) {
                if let p = item.progress {
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.black.opacity(0.6))
                        Rectangle().fill(Brand.mint).frame(width: width * p)
                    }
                    .frame(height: 3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))

            if showText {
                Text(item.title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                Text(item.subtitle.isEmpty ? " " : item.subtitle)
                    .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

/// A labelled row of posters that shows as many as fit.
private struct PosterRow: View {
    let title: String
    let items: [FeedItem]
    let posterHeight: CGFloat
    var showText = true
    var trailing: String? = nil

    var body: some View {
        let width = (posterHeight * 2 / 3).rounded()
        let gap: CGFloat = 10
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SectionLabel(text: title)
                Spacer()
                if let trailing {
                    Text(trailing).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            GeometryReader { geo in
                let fit = max(1, Int((geo.size.width + gap) / (width + gap)))
                // Spread a full row across the width instead of leaving a gap on the right.
                let spread = items.count >= fit && fit > 1
                    ? (geo.size.width - CGFloat(fit) * width) / CGFloat(fit - 1) : gap
                HStack(alignment: .top, spacing: spread) {
                    if items.isEmpty {
                        Text("Nothing here right now").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    ForEach(items.prefix(fit)) { item in
                        Link(destination: NextUpURL.open(item)) {
                            PosterTile(item: item, width: width, height: posterHeight, showText: showText)
                        }
                    }
                }
            }
            .frame(height: posterHeight + (showText ? 26 : 0))
        }
    }
}

// MARK: - Layouts

struct NextUpWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: NextUpEntry

    private var feed: NextUpFeed { entry.feed }

    var body: some View {
        content
            .containerBackground(for: .widget) {
                LinearGradient(colors: [Brand.night, Brand.dusk], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var content: some View {
        if !feed.signedIn {
            message(title: "Not signed in", detail: feed.message ?? "Click to sign in with your Plex account.",
                    url: NextUpURL.signIn)
        } else if feed.onDeck.isEmpty && feed.recent.isEmpty {
            message(title: "Nothing to show yet", detail: feed.message ?? "NextUp is loading your server.",
                    url: NextUpURL.refresh)
        } else {
            switch family {
            case .systemSmall: small
            case .systemMedium: medium
            case .systemLarge: large
            default: extraLarge
            }
        }
    }

    private var header: some View {
        HStack {
            Wordmark(size: 12)
            Spacer()
            if let name = feed.serverName {
                Text(name).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var small: some View {
        let isDeck = !feed.onDeck.isEmpty
        let item = (isDeck ? feed.onDeck : feed.recent)[0]
        return VStack(alignment: .leading, spacing: 6) {
            Wordmark(size: 11)
            HStack(alignment: .top, spacing: 8) {
                PosterTile(item: item, width: 50, height: 75, showText: false)
                VStack(alignment: .leading, spacing: 3) {
                    SectionLabel(text: isDeck ? "Continue" : "New")
                    Text(item.title).font(.system(size: 12, weight: .bold)).lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(item.subtitle).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(NextUpURL.open(item))
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            if feed.onDeck.isEmpty {
                PosterRow(title: "Recently Added", items: feed.recent, posterHeight: 102, showText: false)
            } else {
                PosterRow(title: "Continue Watching", items: feed.onDeck, posterHeight: 102, showText: false)
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .topTrailing) { Wordmark(size: 11).offset(y: -2) }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            PosterRow(title: "Continue Watching", items: feed.onDeck, posterHeight: 105)
            PosterRow(title: "Recently Added", items: feed.recent, posterHeight: 105)
            Spacer(minLength: 0)
        }
    }

    private var extraLarge: some View {
        VStack(alignment: .leading, spacing: 10) {
            PosterRow(title: "Continue Watching", items: feed.onDeck, posterHeight: 104, trailing: nil)
                .overlay(alignment: .topTrailing) { Wordmark(size: 11).offset(y: -2) }
            PosterRow(title: "Recently Added", items: feed.recent, posterHeight: 104, trailing: feed.serverName)
            Spacer(minLength: 0)
        }
    }

    private func message(title: String, detail: String, url: URL) -> some View {
        VStack(spacing: 8) {
            GlyphView().frame(width: 34, height: 34)
            Text(title).font(.system(size: 13, weight: .bold, design: .rounded))
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(url)
    }
}

@main
struct NextUpWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: widgetKind, provider: NextUpProvider()) { entry in
            NextUpWidgetView(entry: entry)
        }
        .configurationDisplayName("NextUp")
        .description("Continue Watching and Recently Added from your Plex server.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}
