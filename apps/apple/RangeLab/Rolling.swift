#if ROLLING_LAB
import Foundation

// Finite loopback fixture. Validate the visible prefix before advancing it.
// A slow range cannot hold back assignment on the other three connections.
@main struct RollingLab {
    static func main() async throws {
        let args = CommandLine.arguments
        let reference = try Data(contentsOf: URL(fileURLWithPath:args[2]))
        let url = URL(string:"http://127.0.0.1:\(UInt16(args[1])!)/\(args[3])/\(args[4])")!
        let rolling = args[4].hasPrefix("rolling")
        let mib = 1 << 20, length = Int(args[4].suffix(1))!
        precondition([1,2,4,8].contains(length))
        let lanes = (0..<4).map { _ in LocalLane() }
        defer { for lane in lanes { lane.close() } }
        let start = ProcessInfo.processInfo.systemUptime
        func ms() -> Int { Int(1000*(ProcessInfo.processInfo.systemUptime-start)) }
        let total = reference.count
        let (head,tag) = try await lanes[0].fetch(url,0..<mib,total,nil)
        precondition(head == reference.prefix(mib))
        var next = mib, prefix = mib, peak = 0, ready = -1, count = 1
        var pieces = [Int:Data]()
        var idle = Array(lanes.indices)
        try await withThrowingTaskGroup(of:(Int,Int,Data).self) { group in
            while prefix < total {
                while !idle.isEmpty && next < total {
                    let size = next < 4*mib ? mib : length*mib
                    let end = min(total,next+size)
                    guard end-prefix <= 16*mib else { break }
                    let id = idle.removeFirst(), lane = lanes[id], span = next..<end
                    next = end
                    peak = max(peak,next-prefix)
                    count += 1
                    group.addTask {
                        let (data,_) = try await lane.fetch(url,span,total,tag)
                        return (id,span.lowerBound,data)
                    }
                }
                repeat {
                    guard let (id,offset,data) = try await group.next() else { preconditionFailure() }
                    idle.append(id)
                    precondition(data == reference[offset..<offset+data.count])
                    pieces[offset] = data
                    while let bytes = pieces.removeValue(forKey:prefix) { prefix += bytes.count }
                    if ready < 0 && prefix >= 12*mib { ready = ms() }
                } while !rolling && !group.isEmpty
            }
        }
        precondition(prefix == total && pieces.isEmpty)
        print(args[3],args[4],"requests",count,"prefix12_ms",ready,"complete_ms",ms(),"peak_window",peak)
    }
}
#endif
