import Foundation

@main struct ChatMotionTests {
    static func main() {
        var state=LauncherChatMotion()
        state.request(false)
        precondition(!state.mounted)
        state.request(true)
        let opening=state.revision
        precondition(state.mounted)
        state.request(false)
        let closing=state.revision
        precondition(state.mounted && !state.finish(opening))
        state.request(true)
        precondition(!state.finish(closing) && state.mounted)
        state.request(false)
        let last=state.revision
        precondition(state.mounted && state.finish(last) && !state.mounted)
        precondition(!state.finish(last))
        for size in [CGSize(width:844,height:370),CGSize(width:390,height:740)] {
            let origin=CGPoint(x:size.width/2+12,y:size.height/2-8)
            let field=LauncherChatMotion.particleField(host:size,horizontal:24,vertical:16)
            for full in [true,false] {
                let frame=LauncherChatLayout(size:size,top:58,bottom:size.height-10,full:full)
                let end=frame.center(x:0.95,y:0.12)
                for i in 0...100 {
                    let t=CGFloat(i)/100
                    let a=LauncherChatMotion.position(t,from:origin,to:end)
                    let b=LauncherChatMotion.position(1-t,from:end,to:origin)
                    precondition(abs(a.x-b.x)<0.001 && abs(a.y-b.y)<0.001)
                    let change=frame.resized(x:0.0,y:0.0,delta:CGSize(width:200*t-100,height:140*t-70))
                    let resized=LauncherChatLayout(size:size,top:58,bottom:size.height-10,full:full,
                        width:change.panel.width,height:change.panel.height)
                    let next=LauncherChatMotion.particleField(host:resized.size,horizontal:24,vertical:16)
                    precondition(next==field && next.width>=resized.panel.width && next.height>=resized.panel.height)
                }
            }
        }
        print("PASS motion mount, reversal, stale completions, screen centre and fixed particle canvas")
    }
}
