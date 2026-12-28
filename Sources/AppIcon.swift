import SwiftUI

enum CoveIcon: String, CaseIterable {
  case dark = "Dark"
  case white = "White"

  var image: NSImage? {
    Bundle.main.url(forResource: "Cove" + rawValue, withExtension: "png")
      .flatMap { NSImage(contentsOf: $0) }
  }

  // Use template artwork so macOS chooses contrast against the actual menu bar.
  static func menu(_ phase: Session.Phase) -> NSImage {
    let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
      let waves = NSBezierPath()
      waves.lineWidth = 1.85
      waves.lineCapStyle = .round
      let count = phase == .on ? 3 : 2
      if phase == .starting || phase == .stopping { waves.setLineDash([2, 3], count: 2, phase: 0) }
      for i in 0..<count {
        let y = CGFloat(i * 5) + (count == 3 ? 3 : 5.5)
        waves.move(to: NSPoint(x: 1.5, y: y))
        for x: CGFloat in [1.5, 10] {
          waves.curve(
            to: NSPoint(x: x + 4.25, y: y + 2), controlPoint1: NSPoint(x: x + 1.6, y: y),
            controlPoint2: NSPoint(x: x + 2.65, y: y + 2))
          waves.curve(
            to: NSPoint(x: x + 8.5, y: y), controlPoint1: NSPoint(x: x + 5.85, y: y + 2),
            controlPoint2: NSPoint(x: x + 6.9, y: y))
        }
      }
      NSColor.black.setStroke()
      waves.stroke()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Cove · " + L(phase.rawValue)
    return image
  }
}

struct IconPicker: View {
  @AppStorage("dockIcon") private var selected = CoveIcon.dark
  var body: some View {
    HStack(spacing: 8) {
      Text(L("Dock icon"))
      Spacer()
      ForEach(CoveIcon.allCases, id: \.self) { icon in
        Button {
          selected = icon
        } label: {
          HStack(spacing: 4) {
            if let image = icon.image {
              Image(nsImage: image).resizable().frame(width: 36, height: 36)
            }
            Text(L(icon.rawValue)).font(.callout.weight(.medium))
          }.padding(.leading, 3).padding(.trailing, 9).padding(.vertical, 2)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
            .overlay(
              RoundedRectangle(cornerRadius: 11).stroke(
                selected == icon ? Theme.lemon : .clear, lineWidth: 1.5))
        }.buttonStyle(.plain).accessibilityAddTraits(selected == icon ? .isSelected : [])
      }
    }
  }
}
