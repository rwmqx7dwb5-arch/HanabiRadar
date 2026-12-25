import SwiftUI
import UIKit

/// The picture of the chosen burst, whole, over a blurred copy that fills the card.
struct FireworkPictureCard: View {
    let picture: FireworkPicture
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .blur(radius: 24)
                    .opacity(0.6)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 380)
        .background(Theme.cardFill)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.cardStroke))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("この花火の写真"))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("firework-picture")
        // Decoded once per picture, not once per redraw.
        .task(id: picture) { image = picture.image }
    }
}

extension View {
    /// Covers a result that is being worked out again.
    func workingOverlay(_ isWorking: Bool) -> some View {
        disabled(isWorking).overlay {
            if isWorking {
                ProgressView("解析中…")
                    .padding(24)
                    .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }
}
