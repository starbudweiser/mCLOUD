// Exécutable de tests : compte les échecs, sort avec 1 s'il y en a.
import Foundation

nonisolated(unsafe) var failures = 0

func check(_ cond: Bool, _ msg: String, file: String = #file, line: Int = #line) {
    if !cond {
        failures += 1
        print("ÉCHEC \((file as NSString).lastPathComponent):\(line) \(msg)")
    }
}

@main struct TestMain {
    static func main() async {
        let tests: [(String, () async -> Void)] = [
            ("testParseVfsStats", testParseVfsStats),
            ("testParseQueue", testParseQueue),
            ("testParseCoreStats", testParseCoreStats),
            ("testStateRules", testStateRules),
            ("testUnknownAfterMisses", testUnknownAfterMisses),
            ("testGlobalSafe", testGlobalSafe),
            ("testNoPurgeWithErrors", testNoPurgeWithErrors),
            ("testCloseDecision", testCloseDecision),
            ("testWaitSteps", testWaitSteps),
            ("testWaitBlockedOnErrors", testWaitBlockedOnErrors),
            ("testWaitUnknownKeepsWaiting", testWaitUnknownKeepsWaiting),
            ("testQuitKind", testQuitKind),
            ("testLedgerPersists", testLedgerPersists),
            ("testUnsentCount", testUnsentCount),
            ("testCacheMigrationPaths", testCacheMigrationPaths),
            ("testCacheMigrationMerge", testCacheMigrationMerge),
            ("testRcStatsAndQueue", testRcStatsAndQueue),
            ("testRcBadPassword", testRcBadPassword),
            ("testRcClosedPort", testRcClosedPort),
            ("testRcCacheMigrationUploads", testRcCacheMigrationUploads),
        ]
        for (_, t) in tests { await t() }
        print("\(tests.count) tests, \(failures) échecs")
        if failures > 0 { exit(1) }
    }
}
