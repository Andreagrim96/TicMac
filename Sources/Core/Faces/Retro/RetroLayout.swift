import CoreGraphics

/// Where the retro face puts its cards and the date, derived only from the frame it fills.
/// Landscape and ultrawide frames show the cards side by side, as large as the height allows.
/// Portrait frames, where side by side they would shrink to the width, stack them: hours above
/// minutes, the seconds below. Either way the cards are centred on the frame and the date sits
/// below them.
struct RetroLayout {
    /// Hours and minutes cards.
    let cardSize: CGSize
    let secondsCardSize: CGSize
    let hoursCentre: CGPoint
    let minutesCentre: CGPoint
    /// Centre of the seconds card, when it is shown.
    let secondsCentre: CGPoint
    let dateFontSize: CGFloat
    let dateTracking: CGFloat
    let dateCentre: CGPoint

    /// Card width / height.
    private static let cardAspect: CGFloat = 1.15
    /// Seconds card height / big card height.
    private static let secondsScale: CGFloat = 0.5
    /// Space between cards, in card widths.
    private static let spacing: CGFloat = 0.07
    /// Side by side: the largest card height and group width, as fractions of the frame.
    private static let rowMaxHeight: CGFloat = 0.44
    private static let rowMaxWidth: CGFloat = 0.8
    /// Stacked: the largest card width, as a fraction of the frame width.
    private static let columnMaxWidth: CGFloat = 0.72
    /// Stacked: the least room left below the date, as a fraction of the frame height.
    private static let columnMargin: CGFloat = 0.07
    /// From the bottom of the cards to the centre of the date, in card heights.
    private static let dateGap: CGFloat = 0.19
    /// Room the date takes below the cards, in card heights.
    private static let dateRoom: CGFloat = dateGap + 0.03

    init(frame: CGSize, showSeconds: Bool, isThumbnail: Bool) {
        let width = max(frame.width, 1)
        let height = max(frame.height, 1)
        let seconds: CGFloat = showSeconds ? 1 : 0
        let gapRatio = Self.cardAspect * Self.spacing

        // The card height each arrangement allows, from the size of its group of cards in card
        // heights. Room for the date is always kept, so showing or hiding it never resizes the clock.
        let rowGroupWidth = Self.cardAspect * 2 + gapRatio + seconds * (gapRatio + Self.cardAspect * Self.secondsScale)
        let rowCardHeight = min(height * Self.rowMaxHeight, width * Self.rowMaxWidth / rowGroupWidth)
        let columnGroupHeight = 2 + gapRatio + seconds * (gapRatio + Self.secondsScale)
        let columnCardHeight = min(
            width * Self.columnMaxWidth / Self.cardAspect,
            height * (0.5 - Self.columnMargin) / (columnGroupHeight / 2 + Self.dateRoom)
        )
        let isStacked = height > width && columnCardHeight > rowCardHeight

        let cardHeight = max(floor(isStacked ? columnCardHeight : rowCardHeight), 8)
        let cardWidth = (cardHeight * Self.cardAspect).rounded()
        cardSize = CGSize(width: cardWidth, height: cardHeight)
        let secondsHeight = (cardHeight * Self.secondsScale).rounded()
        secondsCardSize = CGSize(width: (secondsHeight * Self.cardAspect).rounded(), height: secondsHeight)
        let gap = (cardWidth * Self.spacing).rounded()

        let centre = CGPoint(x: width / 2, y: height / 2)
        let cardsBottom: CGFloat
        if isStacked {
            let total = 2 * cardHeight + gap + seconds * (gap + secondsHeight)
            let top = centre.y - total / 2
            hoursCentre = CGPoint(x: centre.x, y: top + cardHeight / 2)
            minutesCentre = CGPoint(x: centre.x, y: top + cardHeight + gap + cardHeight / 2)
            secondsCentre = CGPoint(x: centre.x, y: top + 2 * (cardHeight + gap) + secondsHeight / 2)
            cardsBottom = top + total
        } else {
            // The hinges line up on the frame's horizontal centre line.
            let total = 2 * cardWidth + gap + seconds * (gap + secondsCardSize.width)
            let left = centre.x - total / 2
            hoursCentre = CGPoint(x: left + cardWidth / 2, y: centre.y)
            minutesCentre = CGPoint(x: left + cardWidth + gap + cardWidth / 2, y: centre.y)
            secondsCentre = CGPoint(x: left + 2 * (cardWidth + gap) + secondsCardSize.width / 2, y: centre.y)
            cardsBottom = centre.y + cardHeight / 2
        }

        // A caption: sized as for side-by-side cards, so stacked ones don't make it shout.
        // Thumbnails keep it legible with a relatively larger, less spaced line.
        let captionScale = min(cardHeight, min(width, height) * Self.rowMaxHeight)
        dateFontSize = captionScale * (isThumbnail ? 0.085 : 0.06)
        dateTracking = dateFontSize * (isThumbnail ? 0.2 : 0.32)
        dateCentre = CGPoint(x: centre.x, y: cardsBottom + cardHeight * Self.dateGap)
    }
}
