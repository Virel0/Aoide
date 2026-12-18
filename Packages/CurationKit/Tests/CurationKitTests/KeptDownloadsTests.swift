import Testing
@testable import CurationKit

@Suite("Keeping a playlist downloaded")
struct KeptDownloadsTests {
    @Test("fetches what isn't here, in order, and remembers only what it fetched")
    func fetches() {
        let plan = KeptDownloads.plan(
            current: ["a", "b", "c", "b"], fetched: [], present: ["b"], heldElsewhere: []
        )
        #expect(plan.toDownload == ["a", "c"])
        #expect(plan.toRemove.isEmpty)
        #expect(plan.fetched == ["a", "c"], "b was downloaded by someone else")
    }

    @Test("a song that left is deleted only if it fetched it and nothing else holds it")
    func removes() {
        let plan = KeptDownloads.plan(
            current: ["a"], fetched: ["a", "x", "y"], present: ["a", "x", "y", "z"], heldElsewhere: ["y"]
        )
        #expect(plan.toRemove == ["x"], "y is in a downloaded album; z was never its own")
        #expect(plan.toDownload.isEmpty)
        #expect(plan.fetched == ["a"])
    }

    @Test("turned off, it removes what it fetched but not what another download holds")
    func stops() {
        let plan = KeptDownloads.stop(fetched: ["a", "b"], heldElsewhere: ["b"])
        #expect(plan.toRemove == ["a"])
        #expect(plan.fetched.isEmpty)
    }

    @Test("asks on the third play away from home, never at home, and never after a no")
    func nudges() {
        var nudge = DownloadNudge()
        var asks: [Bool] = []
        for away in [false, true, true, true] {
            asks.append(nudge.played(away: away, keeping: false))
        }
        #expect(asks == [false, false, false, true])
        nudge.decline()
        let afterNo = nudge.played(away: true, keeping: false)
        #expect(!afterNo)

        var keeping = DownloadNudge()
        var asked = false
        for _ in 0..<5 where keeping.played(away: true, keeping: true) { asked = true }
        #expect(!asked)
    }
}
