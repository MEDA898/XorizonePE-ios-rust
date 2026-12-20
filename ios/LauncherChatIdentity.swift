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

struct ChatIdentity: View {
    let appearance: LauncherChatPlayerAppearance
    var large = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.launcherEffectsActive) private var active
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo:.caption) private var side: CGFloat = 17

    private var badge: ChatBadge { ChatBadge(appearance.prefix) }

    var body: some View {
        let stack = type.isAccessibilitySize || large || appearance.admin || appearance.nickname.count > 14
            ? AnyLayout(VStackLayout(alignment:.leading,spacing:4))
            : AnyLayout(HStackLayout(alignment:.center,spacing:6))
        stack {
            if let prefix=appearance.prefix, !["admin","админ"].contains(prefix.lowercased()) {
                HStack(spacing:4) {
                    switch badge {
                    case .creator, .cofounder:
                        ChatCrown().fill(LinearGradient(colors:[.white,badge.tint,badge.tint],
                                                        startPoint:.topLeading,endPoint:.bottomTrailing))
                            .frame(width:side,height:side).accessibilityHidden(true)
                    case .tester:
                        ChatCodeMark().stroke(badge.tint,style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
                            .frame(width:side,height:side).accessibilityHidden(true)
                    case .other: EmptyView()
                    }
                    Text(verbatim:prefix).font(.caption.weight(.bold)).fixedSize(horizontal:false,vertical:true)
                }
                .foregroundStyle(badge.tint)
            }
            if appearance.admin {
                Label("Админ",systemImage:"shield.fill").font(.caption.bold()).foregroundStyle(Lagoon.ice)
            }
            nickname.font(large ? .title3.bold() : .subheadline.bold()).fixedSize(horizontal:false,vertical:true)
        }
        .accessibilityElement(children:.combine)
    }

    @ViewBuilder private var nickname: some View {
        if active && !reduced && (badge == .creator || badge == .cofounder) {
            TimelineView(.animation(minimumInterval:1.0/20.0)) { frame in
                let t=frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:4.5)/4.5
                let x=CGFloat(t*2.2-0.6)
                Text(verbatim:appearance.nickname)
                    .foregroundStyle(LinearGradient(colors:[badge.tint,.white,badge.tint],
                        startPoint:UnitPoint(x:x-0.48,y:0.2),endPoint:UnitPoint(x:x+0.48,y:0.8)))
            }
        } else {
            Text(verbatim:appearance.nickname).foregroundStyle(badge.tint)
        }
    }
}
