// Rimshot — логіка жестів без звернень до системи. Її покривають тести (Tests/main.swift).
// Координати трекпада нормовані (0…1), тож від роздільності екрана нічого не залежить.

import Foundation

// MARK: - Налаштування

enum Config {
    static let edgeWidth: Float = 0.15            // ширина зони біля краю (частка ширини трекпада)
    static let activationDistance: Float = 0.03   // скільки провести пальцем, щоб жест «зачепився»
    static let volumeStep: Float = 0.015          // рух пальця на один крок гучності
    static let brightnessSensitivity: Float = 0.7 // за замовчуванням; 1.0 = весь трекпад знизу догори = 0→100%
    static let brightnessSmoothing: Double = 0.05 // час згладжування яскравості, с (менше — різкіше)
    static let fineSteps = true                   // дрібні кроки гучності (як Shift+Option+F12)
    static let cornerSize: Float = 0.15           // розмір кутової зони для тапів
    static let tapMaxTime: Double = 0.3           // тап — коротше за 0.3 с
    static let tapMaxMove: Float = 0.03           // і майже без руху
}

// MARK: - Типи

enum Zone: Equatable { case left, right }
enum Corner: Equatable { case topLeft, topRight }

struct Touch {
    let id: Int32
    let state: Int32  // 3 = дотик почався, 4 = палець на трекпаді
    let x: Float      // 0 = лівий край, 1 = правий
    let y: Float      // 0 = низ, 1 = верх
}

/// Що треба зробити у відповідь на кадр дотиків.
enum GestureEvent: Equatable {
    case began(Zone)        // свайп біля краю «зачепився»: тримаємо курсор на місці
    case brightness(Float)  // змінити яскравість на стільки (частка від 0…1)
    case volume(Int)        // скільки кроків гучності: + вгору, − вниз
    case playPause
    case mute
    case ended              // свайп закінчився: відпускаємо курсор
}

// MARK: - Розпізнавання жестів

final class GestureRecognizer {
    var enabled = true
    /// Скільки яскравості дає повний свайп знизу догори (1.0 = 0→100%). Міняється з меню.
    var brightnessSensitivity: Float = Config.brightnessSensitivity
    /// Годинник для приглушення кліків; у тестах його підміняють.
    var now: () -> Double = { CFAbsoluteTimeGetCurrent() }

    /// Палець у куті й може стати тапом: клік від «Tap to click» треба проковтнути.
    private(set) var cornerCandidate = false
    /// До цього моменту ковтаємо кліки після спрацьованого тапу.
    private(set) var suppressUntil: Double = 0

    private struct Track {
        var id: Int32
        var zone: Zone?
        var startX: Float
        var startY: Float
        var lastY: Float
        var active: Bool
        var corner: Corner?
        var startTime: Double
        var maxMove: Float
    }

    private var track: Track?
    private var multiFinger = false

    var isActive: Bool { track?.active == true }

    func shouldSwallowClick() -> Bool {
        cornerCandidate || now() < suppressUntil
    }

    func handle(_ touches: [Touch], time: Double) -> [GestureEvent] {
        var out: [GestureEvent] = []
        let down = touches.filter { $0.state == 3 || $0.state == 4 }
        if down.count > 1 { multiFinger = true }
        guard enabled, down.count == 1 else {
            if down.isEmpty {
                if let tap = tapEvent(time: time) { out.append(tap) }
                multiFinger = false
            }
            finish(&out)
            return out
        }
        let t = down[0]

        guard var tr = track, tr.id == t.id else {
            var zone: Zone? = nil
            if t.x < Config.edgeWidth { zone = .left }
            else if t.x > 1 - Config.edgeWidth { zone = .right }
            var corner: Corner? = nil
            if !multiFinger && t.y > 1 - Config.cornerSize {
                if t.x < Config.cornerSize { corner = .topLeft }
                else if t.x > 1 - Config.cornerSize { corner = .topRight }
            }
            cornerCandidate = corner != nil
            track = Track(id: t.id, zone: zone, startX: t.x, startY: t.y, lastY: t.y, active: false,
                          corner: corner, startTime: time, maxMove: 0)
            return out
        }

        tr.maxMove = max(tr.maxMove, abs(t.x - tr.startX), abs(t.y - tr.startY))
        if tr.corner != nil && (tr.maxMove > Config.tapMaxMove || time - tr.startTime > Config.tapMaxTime) {
            tr.corner = nil
            cornerCandidate = false
        }
        guard let zone = tr.zone else { track = tr; return out }

        if !tr.active {
            let dx = abs(t.x - tr.startX), dy = abs(t.y - tr.startY)
            if dx > Config.activationDistance && dx > dy {
                tr.zone = nil; track = tr; return out      // горизонтальний рух — не наш жест
            }
            guard dy >= Config.activationDistance && dy > dx * 2 else { track = tr; return out }
            tr.active = true
            tr.lastY = t.y
            out.append(.began(zone))
        }

        switch zone {
        case .left:
            let delta = t.y - tr.lastY
            if abs(delta) > 0.0005 {
                tr.lastY = t.y
                out.append(.brightness(delta * brightnessSensitivity))
            }
        case .right:
            var steps = 0
            while t.y - tr.lastY >= Config.volumeStep { tr.lastY += Config.volumeStep; steps += 1 }
            while t.y - tr.lastY <= -Config.volumeStep { tr.lastY -= Config.volumeStep; steps -= 1 }
            if steps != 0 { out.append(.volume(steps)) }
        }
        track = tr
        return out
    }

    private func tapEvent(time: Double) -> GestureEvent? {
        guard let tr = track, let corner = tr.corner, !tr.active,
              tr.maxMove <= Config.tapMaxMove, time - tr.startTime <= Config.tapMaxTime else { return nil }
        suppressUntil = now() + 0.4
        switch corner {
        case .topLeft:  return .playPause
        case .topRight: return .mute
        }
    }

    private func finish(_ out: inout [GestureEvent]) {
        if track?.active == true { out.append(.ended) }
        track = nil
        cornerCandidate = false
    }
}

// MARK: - Плавна яскравість

/// Плавно веде значення до цілі (експоненційне згладжування), щоб яскравість
/// не стрибала за кожним кадром трекпада й не тремтіла від руки.
struct Smoother {
    private(set) var current: Float
    private(set) var target: Float
    var timeConstant: Double = Config.brightnessSmoothing

    init(value: Float) {
        current = value
        target = value
    }

    var settled: Bool { current == target }

    mutating func add(_ delta: Float) {
        target = min(1, max(0, target + delta))
    }

    /// Крок анімації на dt секунд; повертає нове значення.
    mutating func step(dt: Double) -> Float {
        let k = Float(1 - exp(-max(0, dt) / timeConstant))
        current += (target - current) * k
        if abs(target - current) < 0.0005 { current = target }
        return current
    }
}

// MARK: - Які сенсорні пристрої слухати

/// MultitouchSupport віддає всі сенсорні пристрої Apple, зокрема Magic Mouse.
/// Жести потрібні лише з трекпадів, тож мишу відсіюємо.
enum DeviceFilter {
    /// Family ID, які має Magic Mouse (перша й друга версії).
    static let magicMouseFamilies: Set<Int32> = [112, 113]

    /// - usagePairs: пари HID (сторінка, призначення) з IORegistry; трекпад має (13, 5) — Digitizer/Touch Pad
    /// - familyID: з MTDeviceGetFamilyID
    /// - product: назва пристрою з IORegistry
    static func isTrackpad(usagePairs: [(page: Int, usage: Int)]?, familyID: Int32?, product: String?) -> Bool {
        if let pairs = usagePairs, pairs.contains(where: { $0.page == 13 && $0.usage == 5 }) { return true }
        if let f = familyID, magicMouseFamilies.contains(f) { return false }
        if let name = product, name.range(of: "mouse", options: .caseInsensitive) != nil { return false }
        return true  // невідомий пристрій: краще слухати, ніж загубити трекпад
    }
}
