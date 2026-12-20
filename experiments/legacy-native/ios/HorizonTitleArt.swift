import SceneKit
import SwiftUI
import UIKit

extension LabResourcePack.TitleImage {
  var cg: CGImage? {
    guard let src = CGDataProvider(data: pixels as CFData) else { return nil }
    return CGImage(width: width, height: height, bitsPerComponent: 8,
                   bitsPerPixel: 32, bytesPerRow: width * 4,
                   space: CGColorSpaceCreateDeviceRGB(),
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                   provider: src, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }
}

/// Caller-owned six-face environment. No game artwork is included in the app.
struct HorizonTitleSky: UIViewRepresentable {
  let pack: LabResourcePack
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var phase

  func makeUIView(context: Context) -> SCNView {
    let view = SCNView(frame: .zero)
    view.preferredFramesPerSecond = 30
    view.isUserInteractionEnabled = false
    let scene = SCNScene()
    // Pack order front, right, back, left, sky, ground.
    let images = [1,3,4,5,2,0].compactMap { pack.titleArt[$0]?.cg }.map { UIImage(cgImage: $0) }
    if images.count == 6 { scene.background.contents = images }
    let eye = SCNNode()
    let camera = SCNCamera()
    camera.fieldOfView = 74
    eye.camera = camera
    eye.eulerAngles.x = -0.08
    scene.rootNode.addChildNode(eye)
    view.scene = scene
    view.pointOfView = eye
    return view
  }

  func updateUIView(_ view: SCNView, context: Context) {
    let moving = !reduceMotion && phase == .active
    if let eye = view.pointOfView {
      if moving && eye.action(forKey: "turn") == nil {
        let turn = SCNAction.rotateBy(x: 0, y: -.pi * 2, z: 0, duration: 155)
        eye.runAction(.repeatForever(turn), forKey: "turn")
      } else if !moving { eye.removeAction(forKey: "turn") }
    }
    view.isPlaying = moving
  }
}

/// Pack glyphs are used only when the requested script has a complete page.
/// The visible text remains accessible even with a custom bitmap font.
struct HorizonBitmapLabel: View {
  let caption: String
  let pack: LabResourcePack?
  @Environment(\.dynamicTypeSize) private var size

  private func glyphs() -> [CGImage?]? {
    guard !size.isAccessibilitySize, let pack else { return nil }
    var pages = [Int:CGImage]()
    var result = [CGImage?]()
    let text = caption.replacingOccurrences(of: "…", with: "...")
    for scalar in text.unicodeScalars {
      if scalar.value == 32 { result.append(nil); continue }
      let page: Int
      switch scalar.value {
      case 33...126: page = 6
      case 0x400...0x4ff: page = 10
      default: return nil
      }
      guard let source = pack.titleArt[page] else { return nil }
      if pages[page] == nil { pages[page] = source.cg }
      guard let atlas = pages[page] else { return nil }
      let code = Int(scalar.value) & 255
      let side = atlas.width / 16
      let x = (code % 16) * side, y = (code / 16) * side
      var left = side, right = -1
      for row in y..<(y+side) {
        let start = (row * source.width + x) * 4 + 3
        for column in 0..<side where source.pixels[start + 4*column] > 10 {
          left = min(left,column)
          right = max(right,column)
        }
      }
      guard right >= left else { return nil }
      let area = CGRect(x: x+left, y: y, width: right-left+1, height: side)
      guard let glyph = atlas.cropping(to: area) else { return nil }
      result.append(glyph)
    }
    return result
  }

  var body: some View {
    if let glyphs = glyphs() {
      HStack(spacing: 2) {
        ForEach(glyphs.indices, id: \.self) { i in
          if let glyph = glyphs[i] {
            Image(decorative: glyph, scale: 1).interpolation(.none).resizable()
              .frame(width: 16 * CGFloat(glyph.width) / CGFloat(glyph.height), height: 16)
          } else {
            Color.clear.frame(width: 5, height: 16)
          }
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(caption)
    } else { Text(caption) }
  }
}

struct HorizonTitleAction: ButtonStyle {
  let pack: LabResourcePack?
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(.body,design:.monospaced).weight(.bold))
      .multilineTextAlignment(.center)
      .frame(maxWidth:.infinity,minHeight:44)
      .padding(.horizontal,8)
      .foregroundStyle(.white)
      .background {
        if let image = (pack?.titleArt[configuration.isPressed ? 9 : 8] ?? pack?.titleArt[8])?.cg {
          Image(decorative: image, scale: 1).interpolation(.none).resizable()
        } else {
          Rectangle().fill(Color(red:0.26,green:0.32,blue:0.39))
            .overlay(alignment:.top) { Rectangle().fill(.white.opacity(0.24)).frame(height:2) }
            .overlay(alignment:.bottom) { Rectangle().fill(.black.opacity(0.42)).frame(height:3) }
        }
      }
      .overlay { Rectangle().strokeBorder(configuration.isPressed ? Color.white : Color.black, lineWidth:2) }
      .brightness(configuration.isPressed ? 0.1 : 0)
      .opacity(enabled ? 1 : 0.48)
      .contentShape(Rectangle())
  }
}
