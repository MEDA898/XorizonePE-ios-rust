import Foundation

@main struct ChatAdminLayoutTests {
    static func main() {
        let empty=CGRect(x:-1,y:-1,width:0,height:0)
        let roomy=ChatAdminLayout(size:CGSize(width:1024,height:900),preferred:empty)
        precondition(roomy.frame.midX==512 && roomy.frame.midY==450)
        let grown=roomy.adjusted(resize:CGSize(width:100,height:75))
        precondition(grown.width==810 && grown.height==755 && grown.origin==roomy.frame.origin)
        let moved=roomy.adjusted(move:CGSize(width:-100,height:90))
        precondition(moved.minX==roomy.frame.minX-100 && moved.minY==roomy.frame.minY+90)
        for size in [CGSize(width:320,height:540),CGSize(width:780,height:190),
                     CGSize(width:1024,height:768),CGSize(width:307,height:78),.zero] {
            for saved in [empty,grown,moved,CGRect(x:1500,y:3000,width:900,height:700)] {
                let box=ChatAdminLayout(size:size,preferred:saved)
                for delta in [CGSize(width:9000,height:-5000),CGSize(width:-8000,height:6000),.zero] {
                    for rect in [box.frame,box.adjusted(move:delta),box.adjusted(resize:delta)] {
                        precondition(rect.minX>=0 && rect.minY>=0 && rect.maxX<=size.width && rect.maxY<=size.height)
                        precondition(rect.width>=min(box.area.width,302) && rect.height>=min(box.area.height,246))
                    }
                }
            }
        }
        print("PASS administration window centering, corner, move, safe bounds and keyboard")
    }
}
