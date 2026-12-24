import SwiftUI

/// A service's logo, or its SF Symbol when there's no logo. Fills its frame and keeps its shape.
/// Color logos can vanish on some backgrounds: pass `BrandIcons.visibleStyle(for:onDark:)` as the style when unsure.
struct BrandIcon: View {
    private let name: String, style: BrandStyle
    init(_ envName: String, style: BrandStyle = .color) { name = envName; self.style = style }

    var body: some View {
        Group {
            if let logo = BrandIcons.image(for: name, style: style) {
                Image(nsImage: logo).resizable().interpolation(.high)
            } else {
                Image(systemName: Provider.of(name).symbol).resizable().fontWeight(.semibold).scaledToFit().padding(1).scaleEffect(0.86)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)   // the title is always beside it
    }
}
