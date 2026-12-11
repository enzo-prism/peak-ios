import SwiftUI

/// The cover is editorial artwork. It never represents conditions at a saved break.
struct JournalCover: View {
    var body: some View {
        GeometryReader { bounds in
            Image(decorative: "JournalSwell")
                .resizable()
                .scaledToFill()
                .frame(width: bounds.size.width, height: bounds.size.height)
                .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
