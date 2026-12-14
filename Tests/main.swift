// Тести логіки жестів Rimshot. Запуск: ./test.sh
// Без XCTest: досить Command Line Tools.

import Foundation

// MARK: - Міні-фреймворк

var failures = 0
var passed = 0
var currentTest = ""

func test(_ name: String, _ body: () -> Void) {
    currentTest = name
    let before = failures
    body()
    if failures == before { passed += 1; print("  ✓ \(name)") }
}

func expect(_ cond: @autoclosure () -> Bool, _ msg: @autoclosure () -> String = "",
            file: StaticString = #file, line: UInt = #line) {
    if !cond() {
        failures += 1
        print("  ✗ \(currentTest) — рядок \(line): \(msg())")
    }
}

func near(_ a: Float, _ b: Float, _ eps: Float = 0.002) -> Bool { abs(a - b) <= eps }

// MARK: - Симуляція трекпада

let frame = 1.0 / 120  // трекпад шле ~120 кадрів на секунду

final class Finger {
    let r: GestureRecognizer
    var t: Double = 0
    var events: [GestureEvent] = []
    init(_ r: GestureRecognizer = GestureRecognizer()) { self.r = r }

    func touch(_ x: Float, _ y: Float, id: Int32 = 1, state: Int32 = 4) {
        events += r.handle([Touch(id: id, state: state, x: x, y: y)], time: t)
        t += frame
    }
    /// Веде палець від однієї точки до іншої за `frames` кадрів.
    func drag(from a: (Float, Float), to b: (Float, Float), frames: Int = 30) {
        for i in 0...frames {
            let k = Float(i) / Float(frames)
            touch(a.0 + (b.0 - a.0) * k, a.1 + (b.1 - a.1) * k)
        }
    }
    func hold(_ x: Float, _ y: Float, seconds: Double) {
        let n = Int(seconds / frame)
        for _ in 0...n { touch(x, y) }
    }
    func lift() {
        events += r.handle([], time: t)
        t += frame
    }

    var brightnessTotal: Float {
        events.reduce(0) { if case .brightness(let d) = $1 { return $0 + d }; return $0 }
    }
    var volumeTotal: Int {
        events.reduce(0) { if case .volume(let s) = $1 { return $0 + s }; return $0 }
    }
    var actions: [GestureEvent] {
        events.filter { if case .brightness = $0 { return false }; if case .volume = $0 { return false }; return true }
    }
}

// MARK: - Свайпи біля країв

print("Свайпи")

test("лівий край угору підвищує яскравість") {
    let f = Finger()
    f.drag(from: (0.05, 0.2), to: (0.05, 0.6))
    f.lift()
    expect(f.actions == [.began(.left), .ended], "\(f.actions)")
    // після активації (0.03) решта руху × чутливість
    let expected = (0.4 - Config.activationDistance) * Config.brightnessSensitivity
    expect(f.brightnessTotal > 0, "яскравість мала зрости")
    expect(near(f.brightnessTotal, expected, 0.03), "сума \(f.brightnessTotal), очікувалось ≈\(expected)")
}

test("повільніша швидкість дає менше яскравості за той самий свайп") {
    let fast = Finger(); fast.r.brightnessSensitivity = 1.3
    let slow = Finger(); slow.r.brightnessSensitivity = 0.4
    fast.drag(from: (0.05, 0.2), to: (0.05, 0.6))
    slow.drag(from: (0.05, 0.2), to: (0.05, 0.6))
    expect(near(slow.brightnessTotal / fast.brightnessTotal, 0.4 / 1.3, 0.01),
           "повільно \(slow.brightnessTotal), швидко \(fast.brightnessTotal)")
}

test("лівий край униз знижує яскравість") {
    let f = Finger()
    f.drag(from: (0.05, 0.7), to: (0.05, 0.3))
    expect(f.brightnessTotal < 0, "сума \(f.brightnessTotal)")
}

test("правий край угору додає гучність рівними кроками") {
    let f = Finger()
    f.drag(from: (0.95, 0.2), to: (0.95, 0.5), frames: 60)
    f.lift()
    expect(f.actions == [.began(.right), .ended], "\(f.actions)")
    // 0.3 руху мінус поріг активації, по кроку на кожні 0.015
    let expected = Int((0.3 - Config.activationDistance) / Config.volumeStep)
    expect(abs(f.volumeTotal - expected) <= 1, "кроків \(f.volumeTotal), очікувалось ≈\(expected)")
}

test("правий край униз зменшує гучність") {
    let f = Finger()
    f.drag(from: (0.95, 0.6), to: (0.95, 0.3))
    expect(f.volumeTotal < 0, "кроків \(f.volumeTotal)")
}

test("свайп у центрі нічого не робить") {
    let f = Finger()
    f.drag(from: (0.5, 0.2), to: (0.5, 0.8))
    f.lift()
    expect(f.events.isEmpty, "\(f.events)")
}

test("горизонтальний рух від краю — не жест") {
    let f = Finger()
    f.drag(from: (0.05, 0.4), to: (0.4, 0.45))
    f.drag(from: (0.4, 0.45), to: (0.4, 0.9))
    f.lift()
    expect(f.events.isEmpty, "\(f.events)")
}

test("діагональний рух біля краю не активує жест") {
    let f = Finger()
    f.drag(from: (0.02, 0.3), to: (0.12, 0.35))
    expect(f.events.isEmpty, "\(f.events)")
}

test("два пальці біля краю ігноруються") {
    let r = GestureRecognizer()
    var ev: [GestureEvent] = []
    for i in 0...30 {
        let y = 0.2 + Float(i) * 0.01
        ev += r.handle([Touch(id: 1, state: 4, x: 0.05, y: y),
                        Touch(id: 2, state: 4, x: 0.5, y: y)], time: Double(i) * frame)
    }
    expect(ev.isEmpty, "\(ev)")
}

test("вимкнений розпізнавач мовчить") {
    let r = GestureRecognizer()
    r.enabled = false
    let f = Finger(r)
    f.drag(from: (0.05, 0.2), to: (0.05, 0.8))
    f.touch(0.05, 0.95); f.lift()
    expect(f.events.isEmpty, "\(f.events)")
}

test("курсор тримається лише під час свайпу") {
    let f = Finger()
    f.touch(0.05, 0.3)
    expect(!f.r.isActive)
    f.drag(from: (0.05, 0.3), to: (0.05, 0.5))
    expect(f.r.isActive)
    f.lift()
    expect(!f.r.isActive)
}

test("тремтіння пальця не дає подій яскравості") {
    let f = Finger()
    f.drag(from: (0.05, 0.3), to: (0.05, 0.4))
    let before = f.events.count
    for i in 0..<60 { f.touch(0.05, 0.4 + (i % 2 == 0 ? 0.0002 : -0.0002)) }
    expect(f.events.count == before, "з'явилось \(f.events.count - before) подій від тремтіння")
}

// MARK: - Тапи в кутах

print("Тапи")

test("тап у лівому верхньому куті — Play/Pause") {
    let f = Finger()
    f.hold(0.05, 0.95, seconds: 0.1)
    f.lift()
    expect(f.events == [.playPause], "\(f.events)")
}

test("тап у правому верхньому куті — Mute") {
    let f = Finger()
    f.hold(0.95, 0.95, seconds: 0.1)
    f.lift()
    expect(f.events == [.mute], "\(f.events)")
}

test("довгий дотик у куті — не тап") {
    let f = Finger()
    f.hold(0.05, 0.95, seconds: 0.5)
    f.lift()
    expect(f.events.isEmpty, "\(f.events)")
}

test("рух пальця в куті — не тап") {
    let f = Finger()
    f.drag(from: (0.05, 0.97), to: (0.10, 0.90), frames: 10)
    f.lift()
    expect(!f.events.contains(.playPause), "\(f.events)")
}

test("тап у нижніх кутах нічого не робить") {
    let f = Finger()
    f.hold(0.05, 0.05, seconds: 0.1); f.lift()
    f.hold(0.95, 0.05, seconds: 0.1); f.lift()
    expect(f.events.isEmpty, "\(f.events)")
}

test("тап двома пальцями в куті — не тап") {
    let r = GestureRecognizer()
    var ev: [GestureEvent] = []
    for i in 0..<5 {
        ev += r.handle([Touch(id: 1, state: 4, x: 0.05, y: 0.95),
                        Touch(id: 2, state: 4, x: 0.5, y: 0.5)], time: Double(i) * frame)
    }
    ev += r.handle([Touch(id: 1, state: 4, x: 0.05, y: 0.95)], time: 0.05)  // другий палець піднявся
    ev += r.handle([], time: 0.06)
    expect(ev.isEmpty, "\(ev)")
}

test("клік від тапу в куті ковтається, а потім знову проходить") {
    var clock = 100.0
    let r = GestureRecognizer()
    r.now = { clock }
    let f = Finger(r)
    expect(!r.shouldSwallowClick(), "до дотику кліки мають проходити")
    f.touch(0.95, 0.95)
    expect(r.shouldSwallowClick(), "палець у куті — клік треба ковтати")
    f.hold(0.95, 0.95, seconds: 0.05)
    f.lift()
    expect(f.events == [.mute])
    expect(r.shouldSwallowClick(), "одразу після тапу клік ще ковтається")
    clock += 0.5
    expect(!r.shouldSwallowClick(), "через 0.5 с кліки знову проходять")
}

test("довгий дотик у куті перестає ковтати кліки") {
    let f = Finger()
    f.touch(0.05, 0.95)
    expect(f.r.shouldSwallowClick())
    f.hold(0.05, 0.95, seconds: 0.4)
    expect(!f.r.shouldSwallowClick(), "після 0.3 с це вже не тап")
}

// MARK: - Плавна яскравість

print("Плавність яскравості")

test("згладжування доходить до цілі без перельоту") {
    var s = Smoother(value: 0.2)
    s.add(0.5)
    var last: Float = 0.2
    var monotonic = true
    var ticks = 0
    while !s.settled && ticks < 1000 {
        let v = s.step(dt: 1.0 / 120)
        if v < last || v > 0.7 { monotonic = false }
        last = v; ticks += 1
    }
    expect(monotonic, "значення мають рости рівно, без перельоту")
    expect(s.settled && s.current == 0.7, "кінцеве \(s.current)")
    expect(Double(ticks) / 120 < 0.5, "встановлюється за \(Double(ticks) / 120) с — задовго")
}

test("великий ривок пальця розбивається на дрібні кроки") {
    var s = Smoother(value: 0.1)
    s.add(0.6)  // палець різко пролетів пів трекпада за один кадр
    var maxStep: Float = 0
    var prev = s.current
    while !s.settled {
        let v = s.step(dt: 1.0 / 120)
        maxStep = max(maxStep, abs(v - prev)); prev = v
    }
    expect(maxStep < 0.6 * 0.2, "найбільший крок \(maxStep) — це стрибок")
}

test("яскравість не виходить за 0…1") {
    var s = Smoother(value: 0.9)
    s.add(0.5)
    expect(s.target == 1)
    s.add(-3)
    expect(s.target == 0)
}

test("тремтіння руки згладжується") {
    var s = Smoother(value: 0.5)
    var maxDev: Float = 0
    for i in 0..<120 {
        s.add(i % 2 == 0 ? 0.01 : -0.01)  // ±1% кожен кадр
        let v = s.step(dt: 1.0 / 120)
        maxDev = max(maxDev, abs(v - 0.5))
    }
    expect(maxDev < 0.006, "екран тремтить на \(maxDev)")
}

test("повний свайп дає плавну криву яскравості") {
    // Свайп → події → згладжування, як у програмі: кадр трекпада = кадр анімації
    let f = Finger()
    var s = Smoother(value: 0.3)
    var values: [Float] = []
    var seen = 0
    for i in 0...40 {
        f.touch(0.05, 0.2 + Float(i) * 0.01)
        for e in f.events[seen...] { if case .brightness(let d) = e { s.add(d) } }
        seen = f.events.count
        values.append(s.step(dt: frame))
    }
    while !s.settled { values.append(s.step(dt: frame)) }
    let steps = zip(values, values.dropFirst()).map { $1 - $0 }
    expect(steps.allSatisfy { $0 >= 0 }, "яскравість мала лише рости")
    expect((steps.max() ?? 1) < 0.03, "найбільший крок \(steps.max() ?? 0)")
    expect(s.current > 0.5, "кінцева яскравість \(s.current)")
}

// MARK: - Відбір пристроїв

print("Пристрої")

test("вбудований трекпад слухаємо") {
    // Як на MacBook Air: миша + Touch Pad у DeviceUsagePairs, Family ID 110
    expect(DeviceFilter.isTrackpad(usagePairs: [(1, 2), (1, 1), (13, 5), (65280, 12)], familyID: 110,
                                   product: "Apple Internal Keyboard / Trackpad"))
}

test("Magic Trackpad слухаємо") {
    expect(DeviceFilter.isTrackpad(usagePairs: [(13, 5)], familyID: 129, product: "Magic Trackpad"))
}

test("Magic Mouse ігноруємо за Family ID") {
    expect(!DeviceFilter.isTrackpad(usagePairs: [(1, 2)], familyID: 112, product: nil))
    expect(!DeviceFilter.isTrackpad(usagePairs: nil, familyID: 113, product: nil))
}

test("Magic Mouse ігноруємо за назвою") {
    expect(!DeviceFilter.isTrackpad(usagePairs: [(1, 2)], familyID: 999, product: "Magic Mouse"))
}

test("невідомий пристрій без даних слухаємо") {
    expect(DeviceFilter.isTrackpad(usagePairs: nil, familyID: nil, product: nil))
}

// MARK: - Підсумок

print("")
if failures == 0 {
    print("Усі тести пройшли: \(passed)")
} else {
    print("Провалено перевірок: \(failures), пройшло тестів: \(passed)")
    exit(1)
}
