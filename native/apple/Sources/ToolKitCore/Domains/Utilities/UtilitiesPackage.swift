import Foundation

public enum UtilitiesPackage {
    public static func engines() -> [String: any ToolEngine] {
        var all: [String: any ToolEngine] = [:]
        for part in [healthStatsEngines(), financeEngines(), mathEngines(), randomEngines(), unitEngines(), timeEngines(), timerEngines(), toneEngines()] {
            for (key, value) in part { all[key] = value }
        }
        return all
    }
}
