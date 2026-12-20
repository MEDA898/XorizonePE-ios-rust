import Foundation

@main struct ChatWindowTests {
    static func main() {
        let suite="horizon-chat-fixture-" + UUID().uuidString
        let store=UserDefaults(suiteName:suite)!
        defer { store.removePersistentDomain(forName:suite) }
        let sizes=[CGSize(width:852,height:350), CGSize(width:620,height:300),
                   CGSize(width:320,height:550), CGSize(width:390,height:700),
                   CGSize(width:375,height:143), CGSize(width:1024,height:690)]
        for size in sizes {
            let layout=LauncherChatLayout(size:size,top:58,bottom:size.height-76,full:false)
            let first=layout.center(x:-1,y:-1)
            precondition(first.x == size.width/2)
            precondition(first.y == size.height/2)
            for x in [0.0,0.5,1.0] {
                for delta in [-2000.0,-20,20,2000] {
                    let result=layout.resizedWidth(x:x,delta:CGFloat(delta))
                    let resized=LauncherChatLayout(size:size,top:58,bottom:size.height-76,
                                                   full:false,width:result.width)
                    let restored=resized.center(x:result.x,y:-1)
                    let old=layout.center(x:x,y:-1)
                    precondition(abs((old.x-layout.panel.width/2)-(restored.x-resized.panel.width/2))<0.001)
                    precondition(restored.x+resized.panel.width/2 <= size.width)
                }
            }
            for x in [-1200,0,1200] {
                for y in [-1200,0,1200] {
                    let drag=CGSize(width:x,height:y)
                    let end=layout.center(x:-1,y:-1,drag:drag)
                    let position=layout.saved(x:-1,y:-1,drag:drag)
                    store.set(position.0,forKey:"chat.window.x")
                    store.set(position.1,forKey:"chat.window.y")
                    let reopened=UserDefaults(suiteName:suite)!
                    let cx=reopened.double(forKey:"chat.window.x"), cy=reopened.double(forKey:"chat.window.y")
                    let restored=layout.center(x:cx,y:cy)
                    precondition(abs(end.x-restored.x)<0.001 && abs(end.y-restored.y)<0.001)
                    for bounds in sizes {
                        let next=LauncherChatLayout(size:bounds,top:58,bottom:bounds.height-76,full:false)
                        let center=next.center(x:cx,y:cy)
                        precondition(center.x >= next.panel.width/2 && center.x <= bounds.width-next.panel.width/2)
                        precondition(center.y >= next.panel.height/2 && center.y <= bounds.height-next.panel.height/2)
                        let full=LauncherChatLayout(size:bounds,top:58,bottom:bounds.height-76,full:true)
                        precondition(full.panel == bounds && full.center(x:cx,y:cy) == CGPoint(x:bounds.width/2,y:bounds.height/2))
                    }
                }
            }
        }
        print("PASS chat window bounds, default center, UserDefaults round trip, resizing and full screen")
    }
}
