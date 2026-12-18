import SwiftUI

enum PanelLook {
    static let canvas = Color(red:0.051,green:0.055,blue:0.075)
    static let stroke = Color.white.opacity(0.10)
    static let dim = Color(red:0.69,green:0.70,blue:0.76)
    static let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.21.0"
}

struct HorizonPanel<Content: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    let section: String
    var closeEnabled = true
    let close: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("HORIZON PE")
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .tracking(1.7)
                    .foregroundStyle(PanelLook.dim)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(panel,in:RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть")
                .disabled(!closeEnabled)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    content
                }
                .frame(maxWidth: 650)
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background(PanelLook.canvas.ignoresSafeArea())
        .foregroundStyle(.white)
        .tint(green)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                panel
                if let banner=Artwork.image("Valley") {
                    Image(uiImage: banner).resizable().interpolation(.none).scaledToFill()
                        .frame(width:geo.size.width,height:geo.size.height)
                        .clipped().opacity(0.48)
                }
                LinearGradient(colors:[PanelLook.canvas.opacity(0.02),PanelLook.canvas.opacity(0.94)],
                               startPoint:.topTrailing,endPoint:.bottomLeading)
                VStack(alignment:.leading,spacing:7) {
                    Label(section,systemImage:icon)
                        .font(.system(.caption2,design:.monospaced).weight(.semibold))
                        .tracking(1.5).foregroundStyle(green)
                    Text(title).font(.system(.title,weight:.semibold)).accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(.subheadline).foregroundStyle(PanelLook.dim)
                        .fixedSize(horizontal:false,vertical:true)
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            }
        }
        .frame(height: 148)
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(PanelLook.stroke))
        .accessibilityElement(children: .combine)
    }
}

struct PanelHeading: View {
    let title: String
    let icon: String
    var body: some View {
        Label(title, systemImage: icon)
            .font(.headline.weight(.semibold))
            .symbolRenderingMode(.hierarchical)
            .accessibilityAddTraits(.isHeader)
    }
}

struct PanelOption: View {
    let title: String
    let subtitle: String
    let icon: String
    let selected: Bool
    var compact = false
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:9) {
                Image(systemName:icon).foregroundStyle(green)
                if !compact { Spacer(minLength:0) }
                if selected { Image(systemName:"checkmark.circle.fill").foregroundStyle(green) }
            }.font(.subheadline.weight(.semibold))
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            if !subtitle.isEmpty {
                Text(subtitle).font(.caption).foregroundStyle(PanelLook.dim)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
        }
        .frame(maxWidth:.infinity,minHeight:compact ? 50 : 108,alignment:.topLeading)
        .padding(11)
        .background(selected ? green.opacity(0.13) : PanelLook.canvas.opacity(0.6),
                    in:RoundedRectangle(cornerRadius:10))
        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(selected ? green.opacity(0.8) : PanelLook.stroke))
        .contentShape(RoundedRectangle(cornerRadius:10))
        .accessibilityElement(children:.combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ReleaseNotesCard: View {
    private struct Note: Identifiable {
        let id: String
        let text: String
        init(_ icon: String, _ text: String) { id = icon; self.text = text }
    }
    private let lines = [
        Note("hand.tap", "Четыре режима управления инвентарём"),
        Note("viewfinder", "Экранные кнопки HUD и гироскоп"),
        Note("square.grid.2x2", "Новый дизайн вкладок лаунчера"),
    ]
    var body: some View {
        Card {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text("Что нового").font(.headline)
                Spacer(minLength:4)
                Text("Альфа-релиз")
                    .font(.caption2.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal,7).padding(.vertical,4)
                    .foregroundStyle(green)
                    .background(green.opacity(0.12),in:Capsule())
            }
            Text("Версия \(PanelLook.version)")
                .font(.system(.caption,design:.monospaced).weight(.medium))
                .foregroundStyle(PanelLook.dim)
            ForEach(lines) { item in
                Label {
                    Text(item.text).font(.subheadline).foregroundStyle(.white)
                        .fixedSize(horizontal:false,vertical:true)
                } icon: {
                    Image(systemName:item.id).foregroundStyle(green).frame(width:22)
                }
            }
        }.accessibilityElement(children:.contain)
    }
}
