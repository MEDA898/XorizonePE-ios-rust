import SwiftUI

enum AssistantMood { case idle, pressed, listening, processing, message, stopped }

struct AssistantFloatingButton<CardContent:View>: View {
    let style: AssistantStyle
    let mood: AssistantMood
    let inPlace: Bool
    let recording: Bool
    let loading: Bool
    let expanded: Bool
    let activate: () -> Void
    @ViewBuilder let card: () -> CardContent
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("launcherAssistant.circleX") private var x = 0.9
    @AppStorage("launcherAssistant.circleY") private var y = 0.77
    @GestureState private var tracking = false
    @State private var drag = AssistantDrag()

    var body: some View {
        GeometryReader { geo in
            let area = CGRect(origin: .zero, size: geo.size)
            let point = AssistantDrag.center(in: area, x: x, y: y, offset: drag.offset)
            let bubble = AssistantBubbleLayout(size:area.size,center:point)
            if expanded { speechBubble(bubble) }
            ZStack {
                Circle().fill(Color.clear)
                AssistantIcon(style: style, mood: tracking && mood == .idle ? .pressed : mood, size: 56)
                    .background {
                        Circle().stroke(.white.opacity(0.68),lineWidth:3)
                            .blur(radius:4).shadow(color:.white.opacity(0.7),radius:7)
                            .allowsHitTesting(false)
                    }
            }.frame(width:56,height:56)
                .overlay(alignment: .bottomTrailing) {
                    if recording || loading {
                        Image(systemName: "stop.fill").font(.caption2.bold()).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(Color.red, in: Circle())
                            .allowsHitTesting(false)
                    }
                }
                .opacity(tracking ? 0.88 : 1)
                .animation(reduced ? nil : .easeInOut(duration:0.16),value:tracking)
                .frame(width: 64, height: 64)
                .contentShape(Circle())
                .highPriorityGesture(gesture(area))
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Помощник лаунчера")
                .accessibilityValue(style.title)
                .accessibilityHint(recording || loading ? "Останавливает запрос" :
                                   (inPlace ? "Слушает на месте" : "Открывает текстовый чат"))
                .accessibilityAction { activate() }
                .accessibilityAction(named: Text("Переместить в другой угол")) {
                    x = x > 0.5 ? 0.1 : 0.9
                    y = y > 0.5 ? 0.18 : 0.82
                }
                .accessibilityIdentifier("assistant.circle")
                .position(point)
                .onChange(of: tracking) { _, value in
                    if !value { setDrag(AssistantDrag()) }
                }
                .onChange(of: area) { _, area in
                    var next = drag
                    next.invalidate(in:area)
                    setDrag(next)
                }
        }
    }

    private func speechBubble(_ placement:AssistantBubbleLayout) -> some View {
        let box = placement.frame
        let anchor = UnitPoint(x:placement.tail / box.width, y:placement.above ? 1 : 0)
        return card()
            .frame(width:box.width,height:box.height)
            .background {
                RoundedRectangle(cornerRadius:22).fill(Lagoon.night)
                    .overlay(RoundedRectangle(cornerRadius:22).strokeBorder(Lagoon.edge))
                    .overlay(alignment:placement.above ? .bottomLeading : .topLeading) {
                        RoundedRectangle(cornerRadius:3).fill(Lagoon.night)
                            .frame(width:17,height:17).rotationEffect(.degrees(45))
                            .offset(x:placement.tail - 8.5,y:placement.above ? 7 : -7)
                    }
                    .shadow(color:.black.opacity(0.24),radius:10,y:4)
            }
            .transition(reduced ? .opacity : .scale(scale:0.08,anchor:anchor).combined(with:.opacity))
            .position(x:box.midX,y:box.midY)
            .animation(reduced || tracking ? nil : .easeInOut(duration:0.18),value:placement.above)
    }

    private func withoutDragAnimation(_ changes: () -> Void) {
        var transaction = Transaction(animation:nil)
        transaction.disablesAnimations = true
        withTransaction(transaction,changes)
    }

    private func setDrag(_ value: AssistantDrag) {
        guard drag != value else { return }
        withoutDragAnimation { drag = value }
    }

    // One recognizer owns the sequence. A drag never becomes a tap again,
    // even after returning to its starting point or changing the viewport.
    private func gesture(_ area: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($tracking) { _, state, _ in state = true }
            .onChanged { value in
                var next = drag
                next.track(value.translation,in:area)
                setDrag(next)
            }
            .onEnded { value in
                var end = drag
                end.track(value.translation,in:area)
                guard !end.invalidated else { setDrag(AssistantDrag()); return }
                guard end.moved else { setDrag(AssistantDrag()); activate(); return }
                guard area.width > 0, area.height > 0 else { setDrag(AssistantDrag()); return }
                let point = AssistantDrag.center(in:area,x:x,y:y,offset:end.offset)
                withoutDragAnimation {
                    x = Double((point.x - area.minX) / area.width)
                    y = Double((point.y - area.minY) / area.height)
                    drag = AssistantDrag()
                }
            }
    }
}

// All artwork is drawn in a 100-point local coordinate system.
struct AssistantIcon: View {
    let style: AssistantStyle
    let mood: AssistantMood
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var rim: Color {
        switch mood {
        case .idle: Lagoon.ice
        case .pressed: .white
        case .listening: .cyan
        case .processing: green
        case .message: .mint
        case .stopped: .orange
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: mood == .idle ? 1.0/15 : 1.0/24, paused: reduced)) { timeline in
            let time = reduced ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, bounds in
                context.scaleBy(x: bounds.width / 100, y: bounds.height / 100)
                context.translateBy(x: 50, y: 50)
                render(&context, time)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: rim.opacity(mood == .idle ? 0.25 : 0.55), radius: size * 0.11)
        .allowsHitTesting(false)
    }

    private func render(_ c: inout GraphicsContext, _ t: Double) {
        let voice = mood == .listening
        let wave = sin(t * (voice ? 8 : 1.85))
        let pulse = voice ? 1.07 + wave * 0.08 : 1 + wave * 0.035
        let disc = Path(ellipseIn: CGRect(x: -48, y: -48, width: 96, height: 96))
        c.fill(disc, with: .radialGradient(Gradient(colors: [
            style == .star ? Color.indigo : Lagoon.night,
            Color(red: 0.015, green: 0.018, blue: 0.08).opacity(opaque ? 1 : 0.89)
        ]), center: CGPoint(x: -12, y: -22), startRadius: 1, endRadius: 72))
        var art = c
        art.clip(to: disc)
        let zoom = mood == .pressed ? 0.86 : (mood == .message ? 1.11 : (mood == .stopped ? 0.89 : pulse))
        art.scaleBy(x: zoom, y: zoom)
        switch style {
        case .star: star(&art, t)
        case .sphere: sphere(&art, t)
        case .eyes: eyes(&art, t)
        case .pet: pet(&art, t)
        case .calico, .terrier: pixelFace(&art,t)
        case .beacon: beacon(&art,t)
        }
        if style == .sphere || style == .star {
            var glass = c
            glass.clip(to: disc)
            glass.fill(Path(ellipseIn: CGRect(x: -37, y: -45, width: 68, height: 38)),
                       with: .linearGradient(Gradient(colors: [.white.opacity(0.38), .clear]),
                                             startPoint: CGPoint(x: -9, y: -44), endPoint: CGPoint(x: 0, y: -10)))
        }
        c.stroke(disc, with: .linearGradient(Gradient(colors: [.white.opacity(0.9), rim.opacity(0.28), rim]),
                                            startPoint: CGPoint(x: -30, y: -38), endPoint: CGPoint(x: 30, y: 40)),
                 lineWidth: mood == .idle ? 1.7 : 3.5)
        // A non-colour signal for recording, visible on every artwork.
        if mood == .listening {
            for i in 0..<3 {
                let h = reduced ? 5.0 : 4 + 3 * (1 + sin(t * 4 + Double(i)))
                c.fill(Path(roundedRect:CGRect(x:Double(i)*5-7,y:40-h,width:3,height:h),
                            cornerRadius:1.5),with:.color(.white))
            }
        }
        if mood == .processing {
            var arc = Path()
            let angle = t.truncatingRemainder(dividingBy: 2) * 180
            arc.addArc(center: .zero, radius: 45, startAngle: .degrees(angle),
                       endAngle: .degrees(angle + 105), clockwise: false)
            c.stroke(arc, with: .color(.white), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
    }

    /// Original 13×12 pixel portraits. Square pixels, short idle blink;
    /// moods change their eyes and the listening light, not their tap target.
    private func pixelFace(_ c: inout GraphicsContext, _ t:Double) {
        let cat = style == .calico
        let rows = cat ? [
            "..o.......o..","..oo.....oo..","..opo...opo..","..ooooowwoo..",
            ".ooowwwwwwoo.",".ooewwwwwewo.",".ooewwpwwewo.","..wwwwnwwww..",
            ".nwwwpppwwwn.","...wwwwwww...","....ttttt....",".....tgt....."
        ] : [
            ".ooo.....ooo.",".oooowwwoooo.",".ooowwwwwooo.",".oonwwwwwnoo.",
            ".oonwewewnoo.","..onwewewno..","...wwwowww...","...wwnnnww...",
            "....wwpww....","....wpppw....","...ttttttt...",".....gtg....."
        ]
        let fur = cat ? Color(red:0.98,green:0.55,blue:0.24) : Color(red:0.63,green:0.38,blue:0.22)
        let palette:[Character:Color] = ["o":fur,"w":.init(red:1,green:0.88,blue:0.69),"n":Lagoon.night,
            "p":.pink,"t":.teal,"g":mood == .listening ? .cyan : .yellow,"e":Lagoon.night]
        let blink = !reduced && t.truncatingRemainder(dividingBy:5.2) > 5.04
        var draw = c
        draw.translateBy(x:0,y:reduced ? 0 : sin(t * 1.8) * 1.4)
        for (r,row) in rows.enumerated() {
            for (col,pixel) in row.enumerated() {
                guard let ink = palette[pixel] else { continue }
                if blink && pixel == "e" && r.isMultiple(of:2) { continue }
                draw.fill(Path(CGRect(x:Double(col)*5.5-35.75,y:Double(r)*5.5-32,
                                      width:5.55,height:5.55)),with:.color(ink))
            }
        }
    }

    private func beacon(_ c: inout GraphicsContext, _ t: Double) {
        var sky = c
        sky.rotate(by:.degrees(reduced ? -12 : sin(t * 0.75) * 19))
        for i in 0..<3 {
            var line = Path()
            let y = CGFloat(i) * 9 - 18
            line.move(to:CGPoint(x:-36,y:y))
            line.addQuadCurve(to:CGPoint(x:36,y:y+3),control:CGPoint(x:5,y:y-27))
            sky.stroke(line,with:.color([Color.mint,.cyan,.indigo][i]),style:StrokeStyle(lineWidth:5,lineCap:.round))
        }
        c.fill(Path(CGRect(x:-5,y:1,width:10,height:20)),with:.color(.white))
        c.fill(Path(CGRect(x:-8,y:20,width:16,height:4)),with:.color(.teal))
        c.fill(Path(ellipseIn:CGRect(x:-6,y:-9,width:12,height:12)),with:.color(rim))
    }

    private func star(_ c: inout GraphicsContext, _ t: Double) {
        c.rotate(by: .degrees(sin(t * 1.3) * 9))
        for i in 0..<4 {
            var facet = Path()
            facet.move(to: .zero)
            facet.addLine(to: CGPoint(x: 0, y: -37))
            facet.addQuadCurve(to: CGPoint(x: 34, y: 0), control: CGPoint(x: 4, y: -5))
            facet.closeSubpath()
            let tint = [Color.cyan, green, Color.mint, Lagoon.blue][i]
            c.fill(facet, with: .linearGradient(Gradient(colors: [.white, tint, .white]),
                                                startPoint: .zero, endPoint: CGPoint(x: 17, y: -21)))
            c.stroke(facet, with: .color(.white.opacity(0.48)), lineWidth: 1)
            c.rotate(by: .degrees(90))
        }
        c.fill(Path(ellipseIn: CGRect(x: 18, y: -27, width: 7, height: 7)), with: .color(.white))
    }

    private func sphere(_ c: inout GraphicsContext, _ t: Double) {
        c.blendMode = .screen
        let speed = mood == .processing ? 3.1 : (mood == .listening ? 2 : 0.72)
        for i in 0..<4 {
            var lens = c
            let phase = Double(i) * 1.57 + t * speed
            lens.rotate(by: .degrees(42 * Double(i) + sin(phase) * 21))
            lens.translateBy(x: cos(phase) * 9, y: sin(phase) * 10)
            lens.scaleBy(x: 1, y: 0.34 + 0.14 * cos(phase))
            let color = [Color.pink, Color.cyan, Color.purple, Color.mint][i]
            let spectrum = Gradient(colors: [color.opacity(0.13), color.opacity(0.84), color.opacity(0.12), .clear])
            lens.fill(Path(ellipseIn: CGRect(x: -48, y: -48, width: 96, height: 96)),
                      with: .radialGradient(spectrum, center: .zero, startRadius: 0, endRadius: 48))
            var ribbon = Path()
            ribbon.move(to: CGPoint(x: -38, y: 0))
            ribbon.addCurve(to: CGPoint(x: 38, y: 0), control1: CGPoint(x: -18, y: -33 * cos(phase)),
                            control2: CGPoint(x: 15, y: 32 * sin(phase)))
            lens.stroke(ribbon, with: .color(color.opacity(0.9)), lineWidth: 3)
        }
        c.fill(Path(ellipseIn: CGRect(x: -24, y: -24, width: 48, height: 48)),
               with: .radialGradient(Gradient(colors: [.white, Lagoon.ice.opacity(0.7), .clear]),
                                     center: .zero, startRadius: 0, endRadius: 23))
    }

    private func eyes(_ c: inout GraphicsContext, _ t: Double) {
        let blink = abs(t.truncatingRemainder(dividingBy: 5.7) - 4.2)
        let height = mood == .pressed ? 5 : (mood == .listening ? 50 : max(4, min(43, blink * 450)))
        let gaze = mood == .processing ? sin(t * 6) * 6 : sin(t * 1.1) * 4
        for x in [-18.0, 18.0] {
            var eye = c
            eye.translateBy(x: x, y: -3)
            eye.scaleBy(x: 1, y: height / 43)
            eye.fill(Path(ellipseIn: CGRect(x: -15, y: -22, width: 30, height: 44)), with: .color(.white))
            eye.translateBy(x: gaze, y: mood == .message ? -6 : cos(t * 1.6) * 4)
            eye.fill(Path(ellipseIn: CGRect(x: -10, y: -12, width: 20, height: 24)), with: .color(Lagoon.blue))
            eye.fill(Path(ellipseIn: CGRect(x: -8, y: -10, width: 16, height: 20)), with: .color(Lagoon.night))
            eye.fill(Path(ellipseIn: CGRect(x: -5, y: -8, width: 6, height: 6)), with: .color(.white))
        }
        var smile = Path()
        smile.move(to: CGPoint(x: -10, y: 24))
        smile.addQuadCurve(to: CGPoint(x: 10, y: 24), control: CGPoint(x: 0, y: mood == .message ? 42 : 31))
        c.stroke(smile, with: .color(.mint), style: StrokeStyle(lineWidth: 4, lineCap: .round))
    }

    private func pet(_ c: inout GraphicsContext, _ t: Double) {
        let fur = Color(red: 0.62, green: 0.43, blue: 0.99)
        let light = Color(red: 0.86, green: 0.76, blue: 1)
        let rows = ["    vv  vv    ", "   vvvvvvvv   ", " vvvvvvvvvvvv ", "  vlvvvvvvlv  ",
                    " vvvnnvvnnvvv ", "vvvvwnvvwnvvvv", " vvvnnvvnnvvv ", "vvppvllllvppvv",
                    " vvlllpnlllvv ", "  vllllllllv  ", "   vvllllvv   ", "  lll    lll  "]
        let palette: [Character:Color] = ["v":fur,"l":light,"n":Lagoon.night,"w":.white,"p":.pink]
        c.translateBy(x: 0, y: 5 + sin(t * 2.4) * 1.7)
        for sign in [-1.0, 1.0] {
            var ear = c
            ear.translateBy(x: sign * 18, y: -16)
            let tilt = mood == .listening ? 4.0 : (mood == .message ? 40 : 17 + 10 * sin(t * 2 + sign))
            ear.rotate(by: .degrees(sign * tilt))
            ear.fill(Path(CGRect(x: -8, y: -16, width: 16, height: 20)), with: .color(fur))
            ear.fill(Path(CGRect(x: -4, y: -12, width: 8, height: 12)), with: .color(.pink))
        }
        for (row, pixels) in rows.enumerated() {
            for (column, pixel) in pixels.enumerated() {
                guard let color = palette[pixel] else { continue }
                let box = CGRect(x: Double(column - 7) * 5, y: Double(row - 6) * 5, width: 5.2, height: 5.2)
                c.fill(Path(box), with: .color(color))
            }
        }
    }
}
