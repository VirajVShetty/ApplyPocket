import Foundation

func runWheelGeometryChecks() -> Int {
    var checks = 0
    func check(_ ok: @autoclosure () -> Bool, _ name: String) { if !ok() { print("FAIL: \(name)"); exit(1) }; checks += 1; print("PASS: \(name)") }
    let geometry = WheelGeometry(size: CGSize(width: 440,height: 440))
    check(geometry.innerRadius == geometry.hubDiameter/2, "hub and all sector cutouts share one exact circular boundary")
    check(geometry.index(at: geometry.center, count: 3) == nil, "centre hub never highlights an outer sector")
    for count in 1...6 {
        for index in 0..<count {
            check(geometry.index(at: geometry.labelPoint(index: index,count: count), count: count) == index, "polar hover selects sector \(index) of \(count)")
        }
    }
    check(geometry.index(at: CGPoint(x: 220,y: 0), count: 3) == nil, "pointer outside the ring does not retain a highlight")
    check(geometry.index(at: CGPoint(x: 220,y: 50), count: 3) == nil, "divider gaps do not highlight either neighbour")
    check(geometry.index(at: geometry.center, count: 0) == nil, "empty wheel geometry is safe")
    let small = WheelGeometry(size: CGSize(width: 220,height: 220))
    check(small.innerRadius * 2 == geometry.innerRadius && small.hubDiameter/2 == small.innerRadius, "scaled ring and hub remain concentric and aligned")
    return checks
}

@main
struct WheelGeometryTestRunner {
    static func main() { print("PASS: \(runWheelGeometryChecks()) shared wheel geometry checks") }
}
