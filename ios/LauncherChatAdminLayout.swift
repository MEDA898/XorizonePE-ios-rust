import Foundation

/// SwiftUI proposes the keyboard- and safe-area-adjusted size. Persist the
/// preferred rectangle only at the end of a drag, never on a transient inset.
struct ChatAdminLayout {
    let area: CGRect
    let frame: CGRect

    init(size:CGSize, preferred:CGRect) {
        let inset = min(8,max(0,min(size.width,size.height)/10))
        let bounds = CGRect(x:inset,y:inset,width:max(0,size.width-2*inset),height:max(0,size.height-2*inset))
        area=bounds
        let width=preferred.width > 0 && preferred.width.isFinite ? preferred.width : min(710,bounds.width*0.9)
        let height=preferred.height > 0 && preferred.height.isFinite ? preferred.height : min(680,bounds.height*0.84)
        let w=min(bounds.width,max(302,width)), h=min(bounds.height,max(246,height))
        let x=preferred.origin.x >= 0 && preferred.origin.x.isFinite ? preferred.origin.x : bounds.midX-w/2
        let y=preferred.origin.y >= 0 && preferred.origin.y.isFinite ? preferred.origin.y : bounds.midY-h/2
        frame=CGRect(x:min(bounds.maxX-w,max(bounds.minX,x)),y:min(bounds.maxY-h,max(bounds.minY,y)),
                     width:w,height:h)
    }

    func adjusted(move:CGSize = .zero, resize:CGSize = .zero) -> CGRect {
        let w=min(area.maxX-frame.minX,max(302,frame.width+resize.width))
        let h=min(area.maxY-frame.minY,max(246,frame.height+resize.height))
        return CGRect(x:min(area.maxX-w,max(area.minX,frame.minX+move.width)),
                      y:min(area.maxY-h,max(area.minY,frame.minY+move.height)),width:w,height:h)
    }
}
