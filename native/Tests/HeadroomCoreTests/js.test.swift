import Foundation
import Testing
import HeadroomCore

@Suite struct JSTests {
  @Test("toFixed rounds the exact value half up like Node") func fixed() {
    let cases: [(Double, Int)] = [(0.25, 1), (0.35, 1), (1.005, 2), (2.5, 0), (-0.04, 1), (0, 1), (1.45, 1), (8.25, 1), (-2.5, 0), (0.05, 1), (1e-10, 2), (123.456, 0), (9.995, 2), (99.95, 1)]
    let node = ["0.3", "0.3", "1.00", "3", "-0.0", "0.0", "1.4", "8.3", "-3", "0.1", "0.00", "123", "9.99", "100.0"]
    #expect(cases.map { toFixed($0.0, $0.1) } == node)
  }

  @Test("Math.round") func round() {
    #expect([2.5, -2.5, 0.49999999999999994, -0.5, 1.5, -1.5].map { jsNumber(jsRound($0)) } == ["3", "-2", "0", "0", "2", "-1"])
  }

  @Test("strings count UTF-16 units") func strings() {
    #expect("é😀abc".jsSlice(1, 3).jsLength == 2)
    #expect("abc".padStart(5, "xy") == "xyabc")
    #expect("abc".jsSlice(-2) == "bc")
    #expect("ab".padEnd(9) == "ab       ")
    #expect("abcdef".jsSlice(2, 1) == "")
  }

  @Test("regex: $ is end of input without m, groups, replace, flags") func regex() throws {
    #expect(!re("foo$").test("foo\n"))
    #expect(re("foo$", "m").test("foo\nbar"))
    #expect(re("^[^\\s*?\\[-]x$").test("ax"))
    #expect(re("chrom", "i").test("Google Chrome"))
    let m = re("^(\\d+)-(x)?").exec("12-y")!
    #expect(m[1] == "12" && m[2] == nil)
    #expect(re("^.*\\/").replace("/usr/bin/node", "") == "node")
    #expect(re("(\\d+) MB", "g").replace("1 MB and 22 MB", "<$1>") == "<1> and <22>")
    #expect(re("a", "g").replace("banana") { _ in "o" } == "bonono")
    #expect(throws: JSONError.self) { try JSRegExp("(") }
  }

  @Test("ISO dates like toISOString") func dates() {
    #expect(isoString(1800000000123) == "2027-01-15T08:00:00.123Z")
    #expect(isoString(0) == "1970-01-01T00:00:00.000Z")
    #expect(parseISO("2027-01-15T08:00:00.123Z") == 1800000000123)
  }

  @Test("paths join like path.join") func paths() {
    #expect(joinPath("/a/b", "../c", "d") == "/a/c/d")
    #expect(joinPath("a", "b/") == "a/b")
    #expect(basename("/x/y/node") == "node")
    #expect(basename("node") == "node")
  }
}
