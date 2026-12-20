import SwiftUI
import TicMacCore

/// A face as a still image, for a card of the gallery's catalog: what a live miniature shows at the
/// showcase time, laid out at `referenceSize` and scaled down to `size`, without any tick or flip.
/// The image is drawn off the view body and cached, so hovering or selecting a card never draws it
/// again; it changes only with the face's options, the size, the display scale or the appearance.
struct FaceThumbnail: View {
    /// The face and its options.
    let settings: ClockSettings
    let referenceSize: CGSize
    let size: CGSize

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    /// The last image drawn for this card, shown until the image for new options is ready.
    @State private var drawn: CGImage?

    var body: some View {
        let request = FaceThumbnailCache.Request(
            settings: settings, referenceSize: referenceSize, size: size,
            scale: displayScale, colorScheme: colorScheme
        )
        Group {
            if let image = FaceThumbnailCache.shared.cachedImage(for: request) ?? drawn {
                Image(decorative: image, scale: displayScale)
                    .resizable()
            } else {
                Rectangle()
                    .fill(.quaternary)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: request) {
            drawn = FaceThumbnailCache.shared.image(for: request)
        }
    }
}

/// The images of `FaceThumbnail`, most recently used last. A dozen are enough for the three faces
/// in light and dark appearance, with the options of the moment and of a change or two before; at
/// 176 × 110 points on a 2x display each takes about 300 KB.
@MainActor
final class FaceThumbnailCache {
    static let shared = FaceThumbnailCache()

    /// Everything an image depends on.
    struct Request: Equatable {
        var settings: ClockSettings
        var referenceSize: CGSize
        var size: CGSize
        var scale: CGFloat
        var colorScheme: ColorScheme
    }

    private static let capacity = 12

    /// Saturday 19 December 2026 at 10:09:30 local time, the day of `dev-snapshots.sh`: the moment
    /// every thumbnail shows.
    private static var showcaseDate: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = DateComponents(year: 2026, month: 12, day: 19, hour: 10, minute: 9, second: 30)
        return calendar.date(from: components) ?? Date()
    }

    private var entries: [(request: Request, image: CGImage)] = []

    /// The image for `request` if it has been drawn already.
    func cachedImage(for request: Request) -> CGImage? {
        entries.last { $0.request == request }?.image
    }

    /// The image for `request`, drawn now if it isn't cached.
    func image(for request: Request) -> CGImage? {
        if let index = entries.lastIndex(where: { $0.request == request }) {
            let entry = entries.remove(at: index)
            entries.append(entry)
            return entry.image
        }
        guard let image = draw(request) else { return nil }
        entries.append((request, image))
        if entries.count > Self.capacity { entries.removeFirst() }
        return image
    }

    /// Draws the face as a live miniature: laid out at the reference size with the display scale
    /// of the window, scaled down, through a hosting view in a window. ImageRenderer, or a hosting
    /// view outside any window, would draw the small text and lines a little differently.
    private func draw(_ request: Request) -> CGImage? {
        let scale = min(request.size.width / request.referenceSize.width, request.size.height / request.referenceSize.height)
        let face = ClockFaceView(settings: request.settings, fixedDate: Self.showcaseDate)
            .frame(width: request.referenceSize.width, height: request.referenceSize.height)
            .environment(\.ticMacIsThumbnail, request.size.width < FacePreview.thumbnailWidth)
            .environment(\.ticMacAnimationsEnabled, false)
            .environment(\.displayScale, request.scale)
            .scaleEffect(scale)
            .frame(width: request.size.width, height: request.size.height)
            .environment(\.colorScheme, request.colorScheme)
        let host = NSHostingView(rootView: face)
        // Never shown: it only gives the hosting view the window it draws its text for.
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: request.size), styleMask: [.borderless], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        defer { window.close() }

        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int((request.size.width * request.scale).rounded()),
            pixelsHigh: Int((request.size.height * request.scale).rounded()),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB) else { return nil }
        bitmap.size = request.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap.cgImage
    }
}
