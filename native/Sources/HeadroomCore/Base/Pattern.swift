import Darwin

struct Pattern {
  typealias View = UnsafeBufferPointer<UInt8>

  enum Step {
    case byte(UInt8)
    case one(ByteClass)
    case many(ByteClass, least: Int, most: Int, greedy: Bool)
    case fork(first: Int, second: Int)
    case jump(Int)
    case mark(Int)
    case start
    case end
    case edge(Bool)
    case look(ahead: Bool, resume: Int)
    case accept
  }

  struct Match {
    let range: Range<Int>
    fileprivate let marks: [Int]
    subscript(group: Int) -> Range<Int>? {
      let from = marks[group * 2 - 2], end = marks[group * 2 - 1]
      return from < 0 || end < 0 ? nil : from..<end
    }
  }

  private enum Choice {
    case resume(step: Int, at: Int)
    case shrink(step: Int, at: Int, floor: Int)
    case grow(step: Int, at: Int, left: Int)
    case restore(mark: Int, was: Int)
  }

  fileprivate var steps: [Step] = []
  fileprivate(set) var groups = 0

  static func read(_ source: String) -> Pattern? {
    var source = source
    return source.withUTF8 { try? Compiler.compile($0) }
  }

  func matches(_ text: View) -> Bool { first(in: text) != nil }

  func first(in text: View, from: Int = 0) -> Match? {
    if case .start = steps[0], case .byte(let byte) = steps[1], text.first != byte { return nil }
    var marks = [Int](repeating: -1, count: groups * 2), choices: [Choice] = [], at = from
    let opening: UInt8? = if case .byte(let byte) = steps[0] { byte } else { nil }
    let anchored = if case .start = steps[0] { true } else { false }
    while at <= text.count {
      if let opening {
        guard at < text.count, let found = memchr(text.baseAddress! + at, Int32(opening), text.count - at) else { return nil }
        at = UnsafeRawPointer(text.baseAddress!).distance(to: found)
      }
      if let end = run(0, text, at, &marks, &choices) { return Match(range: at..<end, marks: marks) }
      if anchored { return nil }
      at += 1
      while at < text.count, text[at] & 0xC0 == 0x80 { at += 1 }
    }
    return nil
  }

  func all(in text: View) -> [Match] {
    var out: [Match] = [], at = 0
    while let match = first(in: text, from: at) {
      out.append(match)
      at = max(match.range.upperBound, match.range.lowerBound + 1)
      while at < text.count, text[at] & 0xC0 == 0x80 { at += 1 }
    }
    return out
  }

  private static func isEdge(_ text: View, _ at: Int) -> Bool {
    func extends(_ scalar: UInt32) -> Bool {
      guard scalar >= 0x80, let known = Unicode.Scalar(scalar)?.properties else { return false }
      return known.isGraphemeExtend || known.generalCategory == .format
    }
    var after = false
    if at < text.count {
      let scalar = Self.scalar(text, at).value
      if extends(scalar) { return false }
      after = Self.isWord(scalar)
    }
    var i = at
    while i > 0 {
      repeat { i -= 1 } while text[i] & 0xC0 == 0x80
      let scalar = Self.scalar(text, i).value
      if !extends(scalar) { return Self.isWord(scalar) != after }
    }
    return after
  }

  private func run(_ entry: Int, _ text: View, _ from: Int, _ marks: inout [Int], _ choices: inout [Choice]) -> Int? {
    let base = choices.count
    var step = entry, at = from
    func previous(_ at: Int) -> Int {
      var i = at - 1
      while text[i] & 0xC0 == 0x80 { i -= 1 }
      return i
    }
    while true {
      var alive = true
      switch steps[step] {
      case .byte(let byte):
        alive = at < text.count && text[at] == byte
        at += 1
        step += 1
      case .one(let members):
        if let width = members.width(in: text, at: at) { at += width } else { alive = false }
        step += 1
      case .many(let members, let least, let most, let greedy):
        var taken = 0
        let want = greedy ? most : least
        var floor = at
        while taken < want, let width = members.width(in: text, at: at) {
          at += width
          taken += 1
          if taken == least { floor = at }
        }
        alive = taken >= least
        step += 1
        if alive && greedy && at > floor { choices.append(.shrink(step: step, at: at, floor: floor)) }
        if alive && !greedy && most > least { choices.append(.grow(step: step, at: at, left: most - least)) }
      case .fork(let first, let second):
        choices.append(.resume(step: step + second, at: at))
        step += first
      case .jump(let by): step += by
      case .mark(let mark):
        choices.append(.restore(mark: mark, was: marks[mark]))
        marks[mark] = at
        step += 1
      case .start:
        alive = at == 0
        step += 1
      case .end:
        alive = at == text.count
        step += 1
      case .edge(let wanted):
        alive = Self.isEdge(text, at) == wanted
        step += 1
      case .look(let ahead, let resume):
        alive = (run(step + 1, text, at, &marks, &choices) != nil) == ahead
        step += resume
      case .accept:
        choices.removeSubrange(base...)
        return at
      }
      while !alive {
        guard choices.count > base, let choice = choices.popLast() else { return nil }
        switch choice {
        case .resume(let to, let position):
          (step, at, alive) = (to, position, true)
        case .shrink(let to, let position, let floor):
          (step, at, alive) = (to, previous(position), true)
          if at > floor { choices.append(.shrink(step: to, at: at, floor: floor)) }
        case .grow(let to, let position, let left):
          guard case .many(let members, _, _, _) = steps[to - 1], let width = members.width(in: text, at: position) else { continue }
          (step, at, alive) = (to, position + width, true)
          if left > 1 { choices.append(.grow(step: to, at: at, left: left - 1)) }
        case .restore(let mark, let was): marks[mark] = was
        }
      }
    }
  }

  @inline(__always)
  static func scalar(_ bytes: View, _ at: Int) -> (value: UInt32, width: Int) {
    let first = UInt32(bytes[at])
    if first < 0x80 { return (first, 1) }
    func tail(_ i: Int) -> UInt32 { UInt32(bytes[at + i] & 0x3F) }
    if first < 0xE0 { return ((first & 0x1F) << 6 | tail(1), 2) }
    if first < 0xF0 { return ((first & 0x0F) << 12 | tail(1) << 6 | tail(2), 3) }
    return ((first & 0x07) << 18 | tail(1) << 12 | tail(2) << 6 | tail(3), 4)
  }

  static func isBlank(_ scalar: UInt32) -> Bool {
    switch scalar {
    case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: true
    default: false
    }
  }

  static func isWord(_ scalar: UInt32) -> Bool {
    switch scalar {
    case 0x30...0x39, 0x41...0x5A, 0x5F, 0x61...0x7A, 0x200C, 0x200D: return true
    case ..<0x80: return false
    default:
      guard let known = Unicode.Scalar(scalar)?.properties else { return false }
      if known.isAlphabetic { return true }
      switch known.generalCategory {
      case .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .connectorPunctuation: return true
      default: return false
      }
    }
  }
}

struct ByteClass {
  struct Wide: OptionSet {
    let rawValue: UInt8
    static let inverted = Wide(rawValue: 1)
    static let blank = Wide(rawValue: 2)
    static let notBlank = Wide(rawValue: 4)
    static let word = Wide(rawValue: 8)
    static let notWord = Wide(rawValue: 16)
    static let digit = Wide(rawValue: 32)
    static let notDigit = Wide(rawValue: 64)
    static let lineEnd = Wide(rawValue: 128)
  }

  private var low: UInt64 = 0
  private var high: UInt64 = 0
  private var wide: Wide = []

  static let blank = ByteClass(low: 0x1_0000_3E00, high: 0, wide: .blank)
  static let word = ByteClass(low: 0x03FF_0000_0000_0000, high: 0x07FF_FFFE_87FF_FFFE, wide: .word)
  static let digit = ByteClass(low: 0x03FF_0000_0000_0000, high: 0, wide: .digit)
  static let lineEnd = ByteClass(low: 0x3C00, high: 0, wide: .lineEnd)

  init() {}

  init(_ byte: UInt8) { insert(byte) }

  private init(low: UInt64, high: UInt64, wide: Wide) { (self.low, self.high, self.wide) = (low, high, wide) }

  mutating func insert(_ byte: UInt8) {
    if byte < 64 { low |= 1 << UInt64(byte) } else { high |= 1 << UInt64(byte - 64) }
  }

  mutating func formUnion(_ other: ByteClass) {
    low |= other.low
    high |= other.high
    wide.formUnion(other.wide)
  }

  var inverted: ByteClass {
    var out = self
    out.low = ~low
    out.high = ~high
    switch wide {
    case .blank: out.wide = .notBlank
    case .word: out.wide = .notWord
    case .digit: out.wide = .notDigit
    default: out.wide.formSymmetricDifference(.inverted)
    }
    return out
  }

  @inline(__always)
  func width(in text: Pattern.View, at: Int) -> Int? {
    guard at < text.count else { return nil }
    let byte = text[at]
    if byte < 0x80 { return (byte < 64 ? low >> UInt64(byte) : high >> UInt64(byte - 64)) & 1 == 1 ? 1 : nil }
    let (scalar, width) = Pattern.scalar(text, at)
    return holds(scalar) ? width : nil
  }

  private func holds(_ scalar: UInt32) -> Bool {
    let isBlank = scalar == 0x85 || scalar != 0xFEFF && Pattern.isBlank(scalar)
    let found = wide.contains(isBlank ? .blank : .notBlank)
      || !wide.isDisjoint(with: [.word, .notWord]) && wide.contains(Pattern.isWord(scalar) ? .word : .notWord)
      || !wide.isDisjoint(with: [.digit, .notDigit]) && wide.contains(Unicode.Scalar(scalar)?.properties.generalCategory == .decimalNumber ? .digit : .notDigit)
      || wide.contains(.lineEnd) && (scalar == 0x85 || scalar == 0x2028 || scalar == 0x2029)
    return found != wide.contains(.inverted)
  }
}

private struct Compiler {
  struct Unsupported: Error {}

  let source: Pattern.View
  var at = 0
  var out = Pattern()

  init(_ source: Pattern.View) { self.source = source }

  static func compile(_ source: Pattern.View) throws(Unsupported) -> Pattern {
    var compiler = Compiler(source)
    compiler.out.steps.reserveCapacity(source.count)
    _ = try compiler.alternatives()
    guard compiler.at == source.count else { throw Unsupported() }
    compiler.out.steps.append(.accept)
    return compiler.out
  }

  private var next: UInt8? { at < source.count ? source[at] : nil }

  private mutating func take(_ text: StaticString) -> Bool {
    let count = text.utf8CodeUnitCount
    guard at + count <= source.count, memcmp(source.baseAddress! + at, text.utf8Start, count) == 0 else { return false }
    at += count
    return true
  }

  private mutating func alternatives() throws(Unsupported) -> Int {
    let begin = out.steps.count
    let width = try sequence()
    guard next == UInt8(ascii: "|") else { return width }
    at += 1
    out.steps.insert(.fork(first: 1, second: out.steps.count - begin + 2), at: begin)
    let leave = out.steps.count
    out.steps.append(.jump(0))
    let other = try alternatives()
    out.steps[leave] = .jump(out.steps.count - leave)
    return min(width, other)
  }

  private mutating func sequence() throws(Unsupported) -> Int {
    var width = 0
    while let byte = next, byte != UInt8(ascii: "|"), byte != UInt8(ascii: ")") { width += try item() }
    return width
  }

  private mutating func item() throws(Unsupported) -> Int {
    let begin = out.steps.count
    guard let byte = next, byte < 0x80 else { throw Unsupported() }
    at += 1
    let single: ByteClass
    switch byte {
    case UInt8(ascii: "^"):
      out.steps.append(.start)
      return try unrepeated()
    case UInt8(ascii: "$"):
      out.steps.append(.end)
      return try unrepeated()
    case UInt8(ascii: "("):
      guard let width = try group() else { return 0 }
      return try repetition(of: nil, from: begin, width: width)
    case UInt8(ascii: "["): single = try members()
    case UInt8(ascii: "."): single = ByteClass.lineEnd.inverted
    case UInt8(ascii: "\\"):
      if next == UInt8(ascii: "b") || next == UInt8(ascii: "B") {
        out.steps.append(.edge(next == UInt8(ascii: "b")))
        at += 1
        return try unrepeated()
      }
      single = try escape()
    default:
      if Self.isSpecial(byte) { throw Unsupported() }
      if !repeats {
        out.steps.append(.byte(byte))
        return 1
      }
      single = ByteClass(byte)
    }
    out.steps.append(.one(single))
    return try repetition(of: single, from: begin, width: 1)
  }

  private mutating func group() throws(Unsupported) -> Int? {
    let begin = out.steps.count, before = out.groups
    if take("?:") {
      let width = try alternatives()
      guard take(")") else { throw Unsupported() }
      return width
    }
    if take("?=") || take("?!") {
      let ahead = source[at - 1] == UInt8(ascii: "=")
      out.steps.append(.accept)
      _ = try alternatives()
      guard take(")"), out.groups == before else { throw Unsupported() }
      out.steps.append(.accept)
      out.steps[begin] = .look(ahead: ahead, resume: out.steps.count - begin)
      _ = try unrepeated()
      return nil
    }
    if next == UInt8(ascii: "?") { throw Unsupported() }
    out.groups += 1
    out.steps.append(.mark(before * 2))
    let width = try alternatives()
    out.steps.append(.mark(before * 2 + 1))
    guard take(")") else { throw Unsupported() }
    return width
  }

  private var repeats: Bool {
    switch next {
    case UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "?"), UInt8(ascii: "{"): true
    default: false
    }
  }

  private func unrepeated() throws(Unsupported) -> Int {
    if repeats { throw Unsupported() }
    return 0
  }

  private mutating func repetition(of single: ByteClass?, from begin: Int, width: Int) throws(Unsupported) -> Int {
    guard repeats else { return width }
    let least: Int, most: Int
    if take("*") { (least, most) = (0, .max) }
    else if take("+") { (least, most) = (1, .max) }
    else if take("?") { (least, most) = (0, 1) }
    else if take("{") {
      guard let from = count() else { throw Unsupported() }
      least = from
      if take(",") { most = count() ?? .max } else { most = from }
      guard take("}"), most >= least, most > 0 else { throw Unsupported() }
    } else { throw Unsupported() }
    let greedy = !take("?")
    if repeats { throw Unsupported() }
    if let single {
      out.steps[begin] = .many(single, least: least, most: most, greedy: greedy)
      return least
    }
    let size = out.steps.count - begin
    func fork(_ inside: Int, _ outside: Int) -> Pattern.Step { greedy ? .fork(first: inside, second: outside) : .fork(first: outside, second: inside) }
    guard width > 0 else { throw Unsupported() }
    switch (least, most) {
    case (0, 1): out.steps.insert(fork(1, size + 1), at: begin)
    case (0, .max):
      out.steps.insert(fork(1, size + 2), at: begin)
      out.steps.append(.jump(-size - 1))
    case (1, .max): out.steps.append(fork(-size, 1))
    default: throw Unsupported()
    }
    return least * width
  }

  private mutating func count() -> Int? {
    var value: Int?
    while let byte = next, byte &- 48 < 10, value ?? 0 < 100_000 {
      value = (value ?? 0) * 10 + Int(byte - 48)
      at += 1
    }
    return value
  }

  private static func isSpecial(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "\\"), UInt8(ascii: "["), UInt8(ascii: "]"), UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: "^"),
      UInt8(ascii: "$"), UInt8(ascii: "."), UInt8(ascii: "|"), UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "?"): true
    default: false
    }
  }

  private mutating func escape() throws(Unsupported) -> ByteClass {
    guard let byte = next else { throw Unsupported() }
    at += 1
    switch byte {
    case UInt8(ascii: "s"): return .blank
    case UInt8(ascii: "S"): return ByteClass.blank.inverted
    case UInt8(ascii: "w"): return .word
    case UInt8(ascii: "W"): return ByteClass.word.inverted
    case UInt8(ascii: "d"): return .digit
    case UInt8(ascii: "D"): return ByteClass.digit.inverted
    case UInt8(ascii: "n"): return ByteClass(0x0A)
    case UInt8(ascii: "r"): return ByteClass(0x0D)
    case UInt8(ascii: "t"): return ByteClass(0x09)
    case UInt8(ascii: "/"), UInt8(ascii: "-"): return ByteClass(byte)
    default:
      guard Self.isSpecial(byte) else { throw Unsupported() }
      return ByteClass(byte)
    }
  }

  private mutating func members() throws(Unsupported) -> ByteClass {
    let inverted = take("^")
    var out = ByteClass(), first = true
    if next == UInt8(ascii: "]") { throw Unsupported() }
    while !take("]") {
      guard let byte = next, byte < 0x80 else { throw Unsupported() }
      at += 1
      if byte == UInt8(ascii: "&"), next == byte { throw Unsupported() }
      if byte == UInt8(ascii: "\\") {
        out.formUnion(try escape())
        if next == UInt8(ascii: "-"), at + 1 < source.count, source[at + 1] != UInt8(ascii: "]") { throw Unsupported() }
      } else if byte == UInt8(ascii: "-") {
        guard first || next == UInt8(ascii: "]") else { throw Unsupported() }
        out.insert(byte)
      } else if next == UInt8(ascii: "-"), at + 1 < source.count, source[at + 1] != UInt8(ascii: "]") {
        let last = source[at + 1]
        guard last >= byte, last < 0x80, last != UInt8(ascii: "\\"), last != UInt8(ascii: "[") else { throw Unsupported() }
        for member in byte...last { out.insert(member) }
        at += 2
      } else { out.insert(byte) }
      first = false
    }
    return inverted ? out.inverted : out
  }
}
