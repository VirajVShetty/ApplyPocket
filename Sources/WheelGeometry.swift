import Foundation

/// One polar layout shared by drawing, hub placement, labels and pointer tracking.
struct WheelGeometry {
    let size: CGSize
    var scale: CGFloat { min(size.width,size.height)/440 }
    var center: CGPoint { CGPoint(x: size.width/2,y: size.height/2) }
    var outerInset: CGFloat { 8*scale }
    var outerRadius: CGFloat { min(size.width,size.height)/2-outerInset }
    var innerRadius: CGFloat { 76*scale }
    var hubDiameter: CGFloat { innerRadius*2 }
    var labelRadius: CGFloat { 145*scale }
    static let halfGapDegrees = 2.0
    func angles(index: Int, count: Int) -> (start: Double,end: Double) {
        let span = 360/Double(max(count,1))
        return (-90+Double(index)*span+Self.halfGapDegrees, -90+Double(index+1)*span-Self.halfGapDegrees)
    }
    func labelPoint(index: Int, count: Int) -> CGPoint {
        let angles = angles(index: index,count: count)
        let middle = (angles.start+angles.end)/2 * .pi/180
        return CGPoint(x: center.x+labelRadius*cos(middle),y: center.y+labelRadius*sin(middle))
    }
    func index(at point: CGPoint, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let dx = point.x-center.x, dy = point.y-center.y
        let radius = hypot(dx,dy)
        guard radius > innerRadius, radius <= outerRadius else { return nil }
        let relative = (atan2(dy,dx)*180 / .pi+450).truncatingRemainder(dividingBy: 360)
        let span = 360/Double(count)
        let index = min(Int(relative/span),count-1)
        let offset = relative-Double(index)*span
        guard offset >= Self.halfGapDegrees, offset <= span-Self.halfGapDegrees else { return nil }
        return index
    }
}
