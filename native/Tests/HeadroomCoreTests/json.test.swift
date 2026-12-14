import Foundation
import Testing
import HeadroomCore

@Suite struct JSONTests {
  @Test("numbers print like String(n) in Node") func numbers() {
    let nums: [Double] = [0, -0.0, 1, -1, 0.1, 0.5, 1.5, 100, 1e21, 1e-7, 123456789012345680000, 1.7976931348623157e308, 5e-324, 0.000001, 1234.5678, 9007199254740992, -3.14, 1.0 / 3,
                          8059.56, 26.1, 0.6, 4.19, 1e20, 12345678.9]
    let node = ["0", "0", "1", "-1", "0.1", "0.5", "1.5", "100", "1e+21", "1e-7", "123456789012345680000", "1.7976931348623157e+308", "5e-324", "0.000001", "1234.5678",
                "9007199254740992", "-3.14", "0.3333333333333333", "8059.56", "26.1", "0.6", "4.19", "100000000000000000000", "12345678.9"]
    #expect(nums.map(jsNumber) == node)
    #expect(jsNumber(.nan) == "NaN")
    #expect(jsNumber(-.infinity) == "-Infinity")
  }

  @Test("stringify with indent 2 matches Node, integer keys first") func stringifyPretty() {
    var o: JSON = ["b": 1, "a": [1, ["x": nil]]]
    o["2"] = true
    o["1"] = "s\n\"\\\u{01}é"
    let want = "{\n  \"1\": \"s\\n\\\"\\\\\\u0001é\",\n  \"2\": true,\n  \"b\": 1,\n  \"a\": [\n    1,\n    {\n      \"x\": null\n    }\n  ]\n}"
    #expect(o.stringify(2) == want)
    #expect((["b": 1, "a": [], "c": [:]] as JSON).stringify() == "{\"b\":1,\"a\":[],\"c\":{}}")
    #expect(JSON.number(.nan).stringify() == "null")
  }

  @Test("parse keeps Node key order and round-trips") func parse() throws {
    let j = try JSON.parse("{\"z\":1,\"10\":2,\"9\":3,\"-1\":4,\"01\":5}")
    #expect(j.stringify() == "{\"9\":3,\"10\":2,\"z\":1,\"-1\":4,\"01\":5}")
    let text = "{\"a\":[1,2.5,-3e-7,true,false,null,\"\\u00e9\\ud83d\\ude00\\n\"],\"b\":{\"c\":{}}}"
    #expect(try JSON.parse(text).stringify() == "{\"a\":[1,2.5,-3e-7,true,false,null,\"é😀\\n\"],\"b\":{\"c\":{}}}")
    #expect(try JSON.parse(" [ ] ") == [])
    #expect(try JSON.parse("{\"a\":1,\"a\":2}") == ["a": 2])
    for bad in ["", "{", "[1,]", "{\"a\" 1}", "01", "1.", "tru", "\"\\x\"", "{} x", "'a'"] {
      #expect(throws: JSONError.self, "\(bad)") { try JSON.parse(bad) }
    }
  }

  @Test("access like JS: missing keys are null, truthiness, text") func access() {
    let j: JSON = ["a": ["b": 0, "s": "", "l": [1, nil, "x"]], "n": nil]
    #expect(j.a.b == 0)
    #expect(j.a.missing.deeper.isNull)
    #expect(!j.a.b.truthy && !j.a.s.truthy && j.a.l.truthy && !j.n.truthy)
    #expect(j.has("n") && !j.has("zz"))
    #expect(j.a.l.jsText == "1,,x")
    #expect("\(j.a.b) \(j.n) \(j.a)" == "0 null [object Object]")
    #expect(j.a.l[2] == "x" && j.a.l[9].isNull)
    #expect(JSON.null.jsNum == 0 && JSON.string(" 12 ").jsNum == 12 && JSON.string("x").jsNum.isNaN)
  }

  @Test("set keeps first position, remove drops the key") func mutate() {
    var j: JSON = ["a": 1, "b": 2]
    j["a"] = 3
    j.c = 4
    j.remove("b")
    #expect(j.keys == ["a", "c"])
    #expect(j.stringify() == "{\"a\":3,\"c\":4}")
    var n = JSON.null
    n["x"]["y"] = 1
    #expect(n.stringify() == "{\"x\":{\"y\":1}}")
  }

  @Test("deep equality ignores key order like assert.deepEqual") func equality() {
    #expect((["a": 1, "b": 2] as JSON) == (["b": 2, "a": 1] as JSON))
    #expect(([1, 2] as JSON) != ([2, 1] as JSON))
  }
}
