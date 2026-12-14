import Testing
import HeadroomCore

@Suite struct FormatTests {
  @Test("span") func span() {
    let xs: [Double?] = [nil, 0, -4.6, 59.4, 59.5, 60, 61, 3599, 3600, 3661, 86399, 90000]
    #expect(xs.map(Format.span) == ["unknown", "0s", "-5s", "59s", "1m00s", "1m00s", "1m01s", "59m59s", "1h00m", "1h01m", "23h59m", "25h00m"])
  }

  @Test("roughSpan") func roughSpan() {
    let xs: [Double?] = [nil, 0, 59.4, 89, 3599, 7199, 172799, 172800, 1e6]
    #expect(xs.map(Format.roughSpan) == ["unknown", "0s", "59s", "1m", "60m", "2h", "48h", "2d", "12d"])
  }

  @Test("size") func size() {
    let xs: [Double?] = [nil, 0, 0.5, 999.4, 999.5, 1000, -1500, 12345, -3]
    #expect(xs.map(Format.size) == ["unknown", "0 MB", "1 MB", "999 MB", "1000 MB", "1.0 GB", "-1.5 GB", "12.3 GB", "-3 MB"])
  }

  @Test("gb") func gb() {
    let xs: [Double?] = [nil, -5, 0, 49, 50, 1234, 1e6]
    #expect(xs.map(Format.gb) == ["0.0 GB", "0.0 GB", "0.0 GB", "0.0 GB", "0.1 GB", "1.2 GB", "1000.0 GB"])
  }

  @Test("who and plural") func whoPlural() {
    #expect(Format.who(["type": "test-suite", "label": "Run it", "project": "shop", "session": "abcdef123456"], "x") == "test-suite \"Run it\" in shop (session abcdef12, x)")
    #expect(Format.who(["type": "other"]) == "other in ?")
    #expect(Format.who(["type": "bench", "project": nil], "") == "bench in ?")
    #expect([Format.plural(1, "run"), Format.plural(0, "run"), Format.plural(2.5, "run")] == ["1 run", "0 runs", "2.5 runs"])
  }
}
