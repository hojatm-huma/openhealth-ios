import SwiftUI

/// Every color, size and spacing value the app uses. Change the look here, not in views.
enum Theme {
    enum Colors {
        static let background = Color(hex: 0xF2F2F7)
        static let card = Color.white
        static let accent = Color(hex: 0x0062CC)
        static let secondaryText = Color(hex: 0x6E6E73)
        static let quoteText = Color(hex: 0x3C3C43)
        static let destructive = Color(hex: 0xD70015)
        static let separator = Color(hex: 0xE5E5EA)
        static let disabled = Color(hex: 0xC7C7CC)

        static let heartTitle = Color(hex: 0xD70040)
        static let heartChart = Color(hex: 0xFF2D55)
        static let heartTint = Color(hex: 0xFFD5DE)
        static let sleepTitle = Color(hex: 0x4B49C9)
        static let sleepChart = Color(hex: 0x5E5CE6)
        static let sleepTint = Color(hex: 0xC9C8F7)
        static let stepsTitle = Color(hex: 0xB84700)
        static let stepsRing = Color(hex: 0xFF6A00)
        static let stepsTrack = Color(hex: 0xFFE2CC)
        static let stepsTint = Color(hex: 0xFFE2CC)
        static let teal = Color(hex: 0x30B0C7)

        static let avatar = Color(hex: 0xDCDCE1)
        static let avatarGlyph = Color(hex: 0x48484A)
        static let removeBadge = Color(hex: 0x6E6E73)

        static let sampleLine = Color(hex: 0xAEAEB2)
        static let sampleFill = Color(hex: 0xF0F0F2)
        static let sampleBar = Color(hex: 0xEBEBEE)
        static let sampleTitle = Color(hex: 0x3C3C43)
        static let sampleTag = Color(hex: 0xF2F2F7)
        static let spinnerTrack = Color(hex: 0xE5E5EA)
    }

    enum Metrics {
        static let sideMargin: CGFloat = 16
        static let cardGap: CGFloat = 16
        static let cardPadding: CGFloat = 16
        static let cardRadius: CGFloat = 22
        static let cardHeight: CGFloat = 172
        static let buttonHeight: CGFloat = 50
        static let buttonRadius: CGFloat = 14
        static let iconTile: CGFloat = 56
        static let iconTileRadius: CGFloat = 16
        static let minTap: CGFloat = 44
    }

    /// iOS text styles already have the sizes the design asks for, and they grow with Dynamic Type.
    enum Fonts {
        /// 28 bold
        static let stepTitle = Font.title.bold()
        /// 22 bold
        static let summaryTitle = Font.title2.bold()
        /// 20 bold
        static let cardHeadline = Font.title3.bold()
        /// 17
        static let body = Font.body
        /// 17 semibold
        static let button = Font.body.weight(.semibold)
        /// 15
        static let card = Font.subheadline
        /// 13
        static let small = Font.footnote
        /// 11
        static let tag = Font.caption2.weight(.semibold)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension View {
    /// White rounded card with the standard padding.
    func cardStyle(padding: CGFloat = Theme.Metrics.cardPadding) -> some View {
        self
            .padding(padding)
            .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
    }
}
