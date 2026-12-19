import Foundation
import SwiftUI
import CoreGraphics

/// The only appearance data exposed in the public card; no account or player ID.
struct LauncherChatPlayerAppearance {
    let nickname: String
    let prefix: String?
    let skinFace: [UInt8]?
    let bio: String?

    init(nickname: String, prefix: String? = nil, skinFace: String? = nil, bio: String? = nil) {
        self.nickname = Self.label(nickname, limit: 24) ?? "Игрок"
        self.prefix = prefix.flatMap { Self.label($0, limit: 24) }
        self.skinFace = skinFace.flatMap(LauncherChatSkinFace.decode)
        self.bio = bio.flatMap(Self.cleanBio)
    }

    static func cleanBio(_ value: String) -> String? {
        label(value, limit: 160)
    }

    private static func label(_ value: String, limit: Int) -> String? {
        let cleaned = value.replacingOccurrences(of: "\\p{C}", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : String(cleaned.prefix(limit))
    }
}

enum LauncherChatSkinFace {
    private static let side = 8
    private static let rawCount = side * side * 4
    private static let encodedCount = 344

    static func decode(_ encoded: String) -> [UInt8]? {
        guard encoded.utf8.count == encodedCount,
              let data = Data(base64Encoded: encoded),
              data.count == rawCount else { return nil }
        let bytes = [UInt8](data)
        return stride(from: 3, to: rawCount, by: 4).contains(where: { bytes[$0] != 0 }) ? bytes : nil
    }

    /// Call only from the user's explicit "Share skin avatar" action.
    /// This reads locally; it never sends anything itself.
    static func selectedBase64() -> String? {
        let selection = SkinSelection.load()
        let preset = SkinPreset(rawValue: selection.preset) ?? .steve
        guard let pixels = SkinSelection.pixels(preset, slim: selection.slim) else { return nil }
        return normalizedBase64(pixels)
    }

    static func normalizedBase64(_ pixels: CGImage) -> String? {
        guard pixels.width == 64, pixels.height == 32 || pixels.height == 64,
              let head = pixels.cropping(to: CGRect(x: 8, y: 8, width: 8, height: 8)),
              let colors = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let normal = CGRect(x: 0, y: 0, width: 8, height: 8)
        let overlay = pixels.cropping(to: CGRect(x: 40, y: 8, width: 8, height: 8))
        var bytes = [UInt8](repeating: 0, count: rawCount)
        let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4, space: colors,
                                          bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                              CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(head, in: normal)
            if let overlay { context.draw(overlay, in: normal) }
            return true
        }
        guard rendered else { return nil }
        // Normalize to straight RGBA and discard RGB behind fully transparent pixels.
        for offset in stride(from: 0, to: rawCount, by: 4) {
            let alpha = Int(bytes[offset + 3])
            for component in 0..<3 {
                bytes[offset + component] = alpha == 0 ? 0
                    : UInt8(min(255, (Int(bytes[offset + component]) * 255 + alpha / 2) / alpha))
            }
        }
        guard stride(from: 3, to: rawCount, by: 4).contains(where: { bytes[$0] != 0 }) else { return nil }
        return Data(bytes).base64EncodedString()
    }
}

struct LauncherChatPlayerAvatar: View {
    let appearance: LauncherChatPlayerAppearance
    let side: CGFloat

    var body: some View {
        Group {
            if let bytes = appearance.skinFace {
                Canvas { context, size in
                    let pixel = min(size.width, size.height) / 8
                    for y in 0..<8 {
                        for x in 0..<8 {
                            let index = 4 * (y * 8 + x)
                            guard bytes[index + 3] != 0 else { continue }
                            let color = Color(red: Double(bytes[index]) / 255,
                                              green: Double(bytes[index + 1]) / 255,
                                              blue: Double(bytes[index + 2]) / 255,
                                              opacity: Double(bytes[index + 3]) / 255)
                            let tile = CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel,
                                              width: pixel, height: pixel)
                            context.fill(Path(tile), with: .color(color))
                        }
                    }
                }
            } else {
                Text(verbatim: String(appearance.nickname.prefix(1)).uppercased())
                    .font(.system(size: side * 0.41, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: side, height: side)
        .background(Lagoon.blue.opacity(0.28))
        .clipShape(RoundedRectangle(cornerRadius: side * 0.12))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct LauncherChatPlayerCard: View {
    let appearance: LauncherChatPlayerAppearance
    let look: LauncherLook
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Профиль игрока").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ChoicePress())
                .accessibilityLabel("Закрыть профиль игрока")
            }
            ScrollView {
                let arrangement = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                VStack(alignment: .leading, spacing: 8) {
                    arrangement {
                        LauncherChatPlayerAvatar(appearance: appearance, side: 64)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: appearance.nickname)
                                .font(.title3.bold())
                                .fixedSize(horizontal: false, vertical: true)
                            if let prefix = appearance.prefix {
                                Text(verbatim: prefix)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(look == .panorama ? Lagoon.ice : green)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityLabel("Префикс: \(prefix)")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let bio = appearance.bio {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("О себе").font(.caption.weight(.semibold))
                                .foregroundStyle(PanelLook.dim)
                                .accessibilityAddTraits(.isHeader)
                            Text(verbatim: bio).font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
        .frame(maxWidth: 360, maxHeight: 208, alignment: .topLeading)
        .background {
            if look == .panorama { Frost(radius: 18) }
            else { RoundedRectangle(cornerRadius: 14).fill(panel) }
        }
        .accessibilityIdentifier("launcher-chat-player-card")
        .accessibilityAction(.escape) { close() }
    }
}

struct LauncherChatBioEditor: View {
    let saved: String?
    let working: Bool
    let look: LauncherLook
    let save: (String?) -> Void
    @State private var draft: String

    init(saved: String?, working: Bool, look: LauncherLook, save: @escaping (String?) -> Void) {
        self.saved = saved
        self.working = working
        self.look = look
        self.save = save
        _draft = State(initialValue: saved ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("О себе").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Видно всем в общем чате, включая гостей. Не указывай личные данные.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            TextField("Кратко о себе", text: $draft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
                .onChange(of: draft) { _, value in
                    if value.count > 160 { draft = String(value.prefix(160)) }
                }
            Text("\(draft.count) / 160")
                .font(.caption.monospacedDigit()).foregroundStyle(PanelLook.dim)
                .accessibilityLabel("Символов: \(draft.count) из 160")
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack(alignment: .leading, spacing: 4) { actions }
            }
        }
        .onChange(of: saved) { previous, current in
            if draft == (previous ?? "") || LauncherChatPlayerAppearance.cleanBio(draft) == current {
                draft = current ?? ""
            }
        }
        .disabled(working)
    }

    @ViewBuilder private var actions: some View {
        let cleaned = LauncherChatPlayerAppearance.cleanBio(draft)
        Button("Сохранить") { save(cleaned) }
            .launcherAction(look, primary: true)
            .disabled(cleaned == saved)
        if saved != nil {
            Button("Очистить", role: .destructive) {
                draft = ""
                save(nil)
            }.launcherAction(look)
        }
    }
}
