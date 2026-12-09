import Foundation
let mix = "Abc/✓ 🌍 &?+="
let repetitions = 19
for n in [1024, 65536, 262144] {
    let value = String(repeating: mix, count: n / mix.utf8.count)
    for tool in [LocalTool.base64, .urlEncode, .htmlEntities] {
        var ns: [UInt64] = [], checksum = 0
        for i in 0...repetitions {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = try tool.run(value)
            let stop = DispatchTime.now().uptimeNanoseconds
            checksum += result.utf8.count
            if i > 0 { ns.append(stop - start) }
        }
        ns.sort()
        print(tool.rawValue, value.utf8.count, "p50-ms", Double(ns[ns.count / 2]) / 1e6, "p95-ms", Double(ns[Int(Double(ns.count - 1) * 0.95)]) / 1e6, "checksum", checksum)
    }
}
