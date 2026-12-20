import SwiftUI
import TicMacCore

/// A live clock face laid out at `referenceSize` (a whole screen) and scaled down to fit, so that it
/// looks exactly like the face drawn at that size. Faces displayed narrower than 320 points switch
/// to their thumbnail rendering, which drops detail too fine to see.
struct FacePreview: View {
    let settings: ClockSettings
    let referenceSize: CGSize

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / referenceSize.width, proxy.size.height / referenceSize.height)
            ClockFaceView(settings: settings)
                .frame(width: referenceSize.width, height: referenceSize.height)
                .environment(\.ticMacIsThumbnail, proxy.size.width < 320)
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(referenceSize.width / referenceSize.height, contentMode: .fit)
        .clipped()
        // A departures board would make a very long VoiceOver description: describe it by name.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Anteprima di \(settings.face.displayName)"))
    }
}
