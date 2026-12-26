import Testing
import Foundation
@testable import SiglaCore

@Test func recentFilesOrdersDeduplicatesAndCaps() {
    let suiteName = "com.intelligencebyintent.sigla.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let mgr = RecentFilesManager(defaults: defaults, key: "recents", maxCount: 3)
    let a = URL(fileURLWithPath: "/tmp/folderA/notes.md")
    let b = URL(fileURLWithPath: "/tmp/folderB/notes.md")
    let c = URL(fileURLWithPath: "/tmp/c.md")
    let d = URL(fileURLWithPath: "/tmp/d.md")

    mgr.add(a)
    mgr.add(b)
    mgr.add(c)
    // Promote 'a' back to top (deduplicated)
    mgr.add(a)
    let list1 = mgr.entries(pruneMissing: false)
    #expect(list1.map(\.fullPath) == [a.path, c.path, b.path])
    // Duplicate filename disambiguation
    #expect(list1[0].displayTitle == "notes.md — folderA")
    #expect(list1[2].displayTitle == "notes.md — folderB")
    #expect(list1[1].displayTitle == "c.md")

    // Exceed maxCount (3) -> oldest ('b') drops off
    mgr.add(d)
    let list2 = mgr.entries(pruneMissing: false)
    #expect(list2.map(\.fullPath) == [d.path, a.path, c.path])

    mgr.clear()
    #expect(mgr.entries(pruneMissing: false).isEmpty)
}
