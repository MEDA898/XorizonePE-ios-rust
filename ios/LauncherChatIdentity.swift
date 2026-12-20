import SwiftUI

// Purely decorative. The shield always comes from the independently projected role.
private enum ChatBadge {
    case creator, cofounder, tester, other
    init(_ prefix:String?) {
        switch prefix?.lowercased() {
        case "создатель","creator": self = .creator
        case "сооснователь","co-founder","cofounder": self = .cofounder
        case "тестер","tester": self = .tester
        default: self = .other
        }
    }

    var tint: Color {
        switch self {
        case .creator: Color(red:1,green:0.80,blue:0.33)
        case .cofounder: Color(red:0.78,green:0.84,blue:0.93)
        case .tester: Color(red:0.36,green:0.95,blue:0.88)
        case .other: Lagoon.ice
        }
    }
}

private struct ChatCrown: Shape {
    func path(in rect:CGRect) -> Path {
        var path=Path()
        func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {
            CGPoint(x:rect.minX+x*rect.width,y:rect.minY+y*rect.height)
        }
        path.move(to:point(0.03,0.22))
        for (x,y) in [(0.30,0.46),(0.5,0.05),(0.70,0.46),(0.97,0.22),(0.86,0.75),(0.14,0.75)] {
            path.addLine(to:point(CGFloat(x),CGFloat(y)))
        }
        path.closeSubpath()
        path.addRoundedRect(in:CGRect(x:rect.minX+0.14*rect.width,y:rect.minY+0.81*rect.height,
                                      width:0.72*rect.width,height:0.13*rect.height),
                            cornerSize:CGSize(width:1,height:1))
        return path
    }
}

private struct ChatCodeMark: Shape {
    func path(in rect:CGRect) -> Path {
        var path=Path()
        func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {
            CGPoint(x:rect.minX+x*rect.width,y:rect.minY+y*rect.height)
        }
        path.move(to:point(0.25,0.24))
        path.addLine(to:point(0.03,0.50))
        path.addLine(to:point(0.25,0.76))
        path.move(to:point(0.59,0.08))
        path.addLine(to:point(0.41,0.92))
        path.move(to:point(0.75,0.24))
        path.addLine(to:point(0.97,0.50))
        path.addLine(to:point(0.75,0.76))
        return path
    }
}

/// Decorative badges share one rendering path in the launcher and chat.
struct ChatPrefixLabels: View {
    let prefix: String?
    let tester: Bool
    var compact = false

    @ScaledMetric(relativeTo:.caption) private var side: CGFloat = 17
    private var badge: ChatBadge { ChatBadge(prefix) }

    var body: some View {
        HStack(spacing:6) {
            if let prefix, !["admin","админ"].contains(prefix.lowercased()) {
                badgeLabel(prefix, kind:badge)
            }
            if tester && badge != .tester {
                badgeLabel("Тестер",kind:.tester)
            }
        }
        .accessibilityElement(children:.combine)
    }

    private func badgeLabel(_ title:String, kind:ChatBadge) -> some View {
        HStack(spacing:4) {
            switch kind {
            case .creator, .cofounder:
                ChatCrown().fill(LinearGradient(colors:[.white,kind.tint,kind.tint],
                    startPoint:.topLeading,endPoint:.bottomTrailing))
                    .frame(width:compact ? side*0.8 : side,height:compact ? side*0.8 : side)
                    .accessibilityHidden(true)
            case .tester:
                ChatCodeMark().stroke(kind.tint,style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
                    .frame(width:compact ? side*0.8 : side,height:compact ? side*0.8 : side)
                    .accessibilityHidden(true)
            case .other:
                EmptyView()
            }
            Text(verbatim:title)
                .font((compact ? Font.caption2 : .caption).weight(.bold))
                .lineLimit(compact ? 1 : nil)
                .modifier(ChatAccent(tint:kind.tint,animate:kind != .other))
        }
    }
}

private struct ChatAccent: ViewModifier {
    let tint: Color
    let animate: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.launcherEffectsActive) private var active

    func body(content: Content) -> some View {
        if active && !reduced && animate {
            TimelineView(.animation(minimumInterval:1.0/20.0)) { frame in
                let t=frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:4.5)/4.5
                let x=CGFloat(t*2.2-0.6)
                content.foregroundStyle(LinearGradient(colors:[tint,.white,tint],
                    startPoint:UnitPoint(x:x-0.48,y:0.2),endPoint:UnitPoint(x:x+0.48,y:0.2)))
            }
        } else {
            content.foregroundStyle(tint)
        }
    }
}

struct ChatIdentity: View {
    let appearance: LauncherChatPlayerAppearance
    var large = false
    @Environment(\.dynamicTypeSize) private var type
    private var badge: ChatBadge { ChatBadge(appearance.prefix) }

    var body: some View {
        Group {
            if large || type.isAccessibilitySize {
                VStack(alignment:.leading,spacing:4) { labels }
            } else {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:7) { labels }.fixedSize(horizontal:true,vertical:false)
                    VStack(alignment:.leading,spacing:4) { labels }
                }
            }
        }
        .accessibilityElement(children:.combine)
    }

    @ViewBuilder private var labels: some View {
        ChatPrefixLabels(prefix:appearance.prefix,tester:appearance.tester)
        if appearance.admin {
            Label("Админ",systemImage:"shield.fill").font(.caption.bold()).foregroundStyle(Lagoon.ice)
        }
        Text(verbatim:appearance.nickname)
            .font(large ? .title3.bold() : .subheadline.bold())
            .modifier(ChatAccent(tint:badge.tint,animate:badge == .creator || badge == .cofounder))
            .fixedSize(horizontal:false,vertical:true)
    }
}
