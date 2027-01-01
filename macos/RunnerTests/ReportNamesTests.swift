import XCTest
@testable import SpinRack

final class ReportNamesTests: XCTestCase {
    private let names = ReportNames(
        home: "/Users/ryanhaines", user: "ryanhaines", fullName: "Ryan Haines",
        computer: ["Ryan’s Mac mini", "Ryans-Mac-mini.local"],
        folders: ["/Users/ryanhaines/Dirty Laundry/Comics", "/Volumes/Haines Family/Café Shelf", "/Users/Shared/Manga"],
        drives: ["Haines Family", "Backup of Mum"])

    /// Every line a report can have with a name in it, and what is left of it.
    func testNamesNobody() {
        for (line, want) in [
            ("scanner: /Users/ryanhaines/Dirty Laundry/Comics/Batman (2016)/Batman 001.cbz: bad zip",
             "scanner: ‹folder 1›/Batman (2016)/Batman 001.cbz: bad zip"),
            ("scanning /Users/ryanhaines/Dirty Laundry/Comics/For Ella/Bedtime/Saga/Saga 001.cbz",
             "scanning ‹folder 1›/…/Saga/Saga 001.cbz"),
            ("a: /Volumes/Haines Family/Café Shelf/X/A.cbz -> /Volumes/Haines Family/Café Shelf/Y/B.cbz: no",
             "a: ‹folder 2›/X/A.cbz -> ‹folder 2›/Y/B.cbz: no"),
            // As an old drive spells the é.
            ("open /Volumes/Haines Family/Cafe\u{301} Shelf/X/A.cbz", "open ‹folder 2›/X/A.cbz"),
            ("serving comics from: [/Users/ryanhaines/Dirty Laundry/Comics /Users/Shared/Manga]",
             "serving comics from: [‹folder 1› ‹folder 3›]"),
            ("[app] comics folder removed: /Users/ryanhaines/Old Secret Shelf", "[app] comics folder removed: ~/‹private›"),
            ("[app] comics folder removed: /Users/ella/Secret", "[app] comics folder removed: ~/‹private›"),
            ("[app] volume unmounted: /Volumes/Backup of Mum", "[app] volume unmounted: /Volumes/‹drive›"),
            ("[app] volume unmounted: /Volumes/A Drive Now Gone", "[app] volume unmounted: /Volumes/‹drive›"),
            ("[app] /Volumes/Haines Family isn't answering", "[app] /Volumes/‹drive› isn't answering"),
            ("~/x /Users/ryanhaines/Library/CloudStorage/GoogleDrive-ryan@example.com/My Drive", "~/‹private›"),
            ("store: copied the library to /Users/ryanhaines/Library/Application Support/SpinRack/gutter.db",
             "store: copied the library to ~/Library/Application Support/SpinRack/gutter.db"),
            ("[app] can't connect smb://nas-of-ella/Private: 64", "[app] can't connect smb://‹server› 64"),
            ("[app] addresses: http://192.168.1.20:8081 http://ryans-mac-mini.local:8081 http://mini.tail12ab.ts.net:8081",
             "[app] addresses: http://192.168.1.20:8081 http://‹name›.local:8081 http://‹name›.ts.net:8081"),
            ("Detail: Waiting for Café Shelf. Connect it, then retry.", "Detail: Waiting for ‹folder›. Connect it, then retry."),
            ("a device: Ryan's iPad, RYANHAINES, Haines", "a device: ‹name›'s iPad, ‹name›, ‹name›"),
            ("Detail: LCS already runs in Ella van Dyk’s account on this Mac, on port 8081.",
             "Detail: LCS already runs in ‹name›’s account on this Mac, on port 8081."),
            ("[app] comics folder /Users/ryanhaines/Dirty Laundry/Comics is /Volumes/Ella/Comics now",
             "[app] comics folder ‹folder 1› is /Volumes/‹drive›"),
            ("write to ryan@example.com", "write to ‹email›"),
        ] {
            XCTAssertEqual(names.hide(line), want)
        }
    }

    func testKeepsWhatHelps() {
        for line in ["LCS 1.4.0 (23)", "macOS Version 15.7 (Build 24G222)", "State: running", "Problem: none", "Port: 8081",
                     "GET /comics/abc/pages/3 200", "scanner: 12 of 40 series", "a crash in server/scanner.go:120 +0x1f",
                     "http://•••@nas:8090/api refused", "https://github.com/rthaines211/local-comic-server/tree/abc",
                     "2026/12/31 10:11:12 the comics server is online", "The Bryant Comics 001.cbz"] {
            XCTAssertEqual(names.hide(line), line)
        }
    }

    /// An account named after something that is in every report doesn't blank it.
    func testAPlainNameIsLeftAlone() {
        let n = ReportNames(home: "/Users/comics", user: "comics", fullName: "Mac", computer: ["Mac mini"], folders: ["/Users/comics/Comics"])
        XCTAssertEqual(n.hide("LCS on a Mac: comics folders in /Users/comics/Comics"), "LCS on a Mac: comics folders in ‹folder 1›")
    }

    /// macOS has two names for the same place, and a report can hold both.
    func testAFolderWithTwoNames() {
        for folder in ["/private/var/shelf/Comics", "/var/shelf/Comics"] {
            let n = ReportNames(home: "/Users/ella", user: "ella", fullName: "Ella", computer: [], folders: [folder])
            XCTAssertEqual(n.hide("a /private/var/shelf/Comics b /var/shelf/Comics c"), "a ‹folder 1› b ‹folder 1› c")
        }
    }

    func testPlaces() {
        XCTAssertEqual(names.name(of: "/Users/Shared/Manga"), "‹folder 3›")
        XCTAssertEqual(names.folders.map(names.place), ["in the home folder", "on another drive", "on this Mac"])
        XCTAssertEqual(names.place(of: "/Users/ryanhaines/Library/Mobile Documents/x"), "cloud folder")
    }
}
