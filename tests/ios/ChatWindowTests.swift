import Foundation

@main struct ChatWindowTests {
    static func main() {
        let suite="horizon-chat-fixture-" + UUID().uuidString
        let store=UserDefaults(suiteName:suite)!
        defer { store.removePersistentDomain(forName:suite) }
        let chat = LauncherChatLayout(size:CGSize(width:920,height:400),top:40,bottom:350,full:false)
        for points in [-72,-48,-24,24,48,72] {
            let saved = chat.shiftedX(x:-1,y:-1,points:points)!
            store.set(saved,forKey:"chat.window.x")
            let recovered = UserDefaults(suiteName:suite)!.double(forKey:"chat.window.x")
            precondition(abs(chat.center(x:recovered,y:-1).x - 460 - CGFloat(points)) < 0.001)
        }
        precondition(chat.shiftedX(x:0,y:0,points:-48) == nil)
        precondition(chat.shiftedX(x:1,y:0,points:24) == nil)
        precondition(chat.shiftedX(x:0.5,y:0,points:300) == nil)
        print("PASS six chat displacements, persisted fraction, edge refusal, unsupported magnitude")
        let sizes=[CGSize(width:852,height:350), CGSize(width:620,height:300),
                   CGSize(width:320,height:550), CGSize(width:390,height:700),
                   CGSize(width:375,height:143), CGSize(width:1024,height:690)]
        for size in sizes {
            let layout=LauncherChatLayout(size:size,top:58,bottom:size.height-76,full:false)
            let first=layout.center(x:-1,y:-1)
            precondition(first.x == size.width/2)
            precondition(first.y == size.height/2)
            for x in [0.0,0.5,1.0] {
                for y in [0.0,0.5,1.0] {
                    let old=layout.center(x:x,y:y)
                    for dx in [-2000,-20,0,20,2000] {
                        for dy in [-2000,-20,0,20,2000] {
                            let result=layout.resized(x:x,y:y,delta:CGSize(width:dx,height:dy))
                            let resized=LauncherChatLayout(size:size,top:58,bottom:size.height-76,
                                full:false,width:result.panel.width,height:result.panel.height)
                            let restored=resized.center(x:result.x,y:result.y)
                            precondition(resized.panel == result.panel)
                            precondition(abs((old.x-layout.panel.width/2)-(restored.x-resized.panel.width/2))<0.001)
                            precondition(abs((old.y-layout.panel.height/2)-(restored.y-resized.panel.height/2))<0.001)
                            precondition(restored.x+resized.panel.width/2+26 <= size.width)
                            precondition(restored.y+resized.panel.height/2+6 <= size.height)
                            if dx == 0 { precondition(result.panel.width == layout.panel.width && result.x == x) }
                            if dy == 0 { precondition(result.panel.height == layout.panel.height && result.y == y) }
                        }
                    }
                }
            }
            let small=LauncherChatLayout(size:CGSize(width:900,height:600),top:0,bottom:600,
                                         full:false,width:300,height:200)
            precondition(small.resized(x:0,y:0,delta:CGSize(width:60,height:100)).panel == CGSize(width:360,height:300))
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
