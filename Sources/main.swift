// Rimshot — «удар по ободу» трекпада: свайп біля лівого краю = яскравість, біля правого = гучність,
// тап у верхніх кутах = Play/Pause і Mute. Логіка жестів — у Core.swift.
// Збірка: ./build.sh  (потрібні Xcode Command Line Tools: xcode-select --install)

import Cocoa
import CoreGraphics
import ApplicationServices
import IOKit

// MARK: - Медіаклавіші

let NX_SOUND_UP: Int32 = 0
let NX_SOUND_DOWN: Int32 = 1
let NX_BRIGHTNESS_UP: Int32 = 2
let NX_BRIGHTNESS_DOWN: Int32 = 3
let NX_MUTE: Int32 = 7
let NX_PLAY: Int32 = 16

enum Keys {
    static func post(_ key: Int32, fine: Bool = Config.fineSteps) {
        for down in [true, false] {
            var flags: UInt = down ? 0xa00 : 0xb00
            if fine {
                flags |= NSEvent.ModifierFlags.shift.rawValue | NSEvent.ModifierFlags.option.rawValue
            }
            let data1 = (Int(key) << 16) | ((down ? 0xa : 0xb) << 8)
            let ev = NSEvent.otherEvent(with: .systemDefined,
                                        location: .zero,
                                        modifierFlags: NSEvent.ModifierFlags(rawValue: flags),
                                        timestamp: 0, windowNumber: 0, context: nil,
                                        subtype: 8, data1: data1, data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Яскравість (DisplayServices, плавна анімація для вбудованого екрана)

enum Brightness {
    typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias SetFn = @convention(c) (UInt32, Float) -> Int32

    static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    static let getFn: GetFn? = {
        guard let h = handle, let s = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(s, to: GetFn.self)
    }()
    static let setFn: SetFn? = {
        guard let h = handle, let s = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(s, to: SetFn.self)
    }()

    static var fallbackAcc: Float = 0
    static var smoother: Smoother?
    static var display: CGDirectDisplayID = 0
    static var timer: Timer?
    static var lastTick: Double = 0

    static var builtInDisplay: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static func change(by delta: Float) {
        guard let get = getFn, setFn != nil else {
            // Запасний варіант — клавіші яскравості (кроками по 1/16)
            fallbackAcc += delta
            while fallbackAcc >= 0.0625 { Keys.post(NX_BRIGHTNESS_UP, fine: false); fallbackAcc -= 0.0625 }
            while fallbackAcc <= -0.0625 { Keys.post(NX_BRIGHTNESS_DOWN, fine: false); fallbackAcc += 0.0625 }
            return
        }
        if smoother == nil {
            // Починаємо від поточної яскравості: її могли змінити клавішами чи автояскравістю
            display = builtInDisplay
            var cur: Float = 0
            _ = get(display, &cur)
            smoother = Smoother(value: cur)
        }
        smoother?.add(delta)
        if timer == nil {
            lastTick = ProcessInfo.processInfo.systemUptime
            let t = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    static func tick() {
        guard var s = smoother, let set = setFn else { stop(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let v = s.step(dt: now - lastTick)
        lastTick = now
        smoother = s
        _ = set(display, v)
        HUD.shared.show(symbol: "sun.max.fill", value: Double(v))
        if s.settled { stop() }
    }

    static func stop() {
        timer?.invalidate()
        timer = nil
        smoother = nil
    }
}

// MARK: - HUD для яскравості

final class HUD {
    static let shared = HUD()
    let panel: NSPanel
    let bar = NSProgressIndicator()
    let icon = NSImageView()
    var hideWork: DispatchWorkItem?

    init() {
        let rect = NSRect(x: 0, y: 0, width: 220, height: 44)
        panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let fx = NSVisualEffectView(frame: rect)
        fx.material = .hudWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 12
        fx.layer?.masksToBounds = true

        icon.frame = NSRect(x: 12, y: 11, width: 22, height: 22)
        bar.frame = NSRect(x: 44, y: 14, width: 162, height: 16)
        bar.style = .bar
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1

        fx.addSubview(icon)
        fx.addSubview(bar)
        panel.contentView = fx
    }

    func show(symbol: String, value: Double) {
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        bar.doubleValue = value
        if let f = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: f.midX - 110, y: f.minY + 80))
        }
        panel.orderFrontRegardless()
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
    }
}

// MARK: - Виконання подій жестів

let recognizer = GestureRecognizer()

enum Actions {
    static var cursorLock: CGPoint?

    static func perform(_ events: [GestureEvent], active: Bool) {
        for e in events {
            switch e {
            case .began:
                cursorLock = CGEvent(source: nil)?.location
            case .brightness(let d):
                Brightness.change(by: d)
            case .volume(let steps):
                let key = steps > 0 ? NX_SOUND_UP : NX_SOUND_DOWN
                for _ in 0..<abs(steps) { Keys.post(key) }
            case .playPause:
                Keys.post(NX_PLAY, fine: false)
            case .mute:
                Keys.post(NX_MUTE, fine: false)
            case .ended:
                cursorLock = nil
            }
        }
        // Курсор не повинен «їхати», поки крутимо яскравість/гучність
        if active, let p = cursorLock { CGWarpMouseCursorPosition(p) }
    }
}

// MARK: - Перехоплення кліку від тапу в куті

enum ClickFilter {
    static var tap: CFMachPort?
    static var swallowedDown = false

    static func install() {
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue) | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if let t = ClickFilter.tap { CGEvent.tapEnable(tap: t, enable: true) }
            case .leftMouseDown:
                if recognizer.shouldSwallowClick() {
                    ClickFilter.swallowedDown = true
                    return nil
                }
            case .leftMouseUp:
                if ClickFilter.swallowedDown {
                    ClickFilter.swallowedDown = false
                    return nil
                }
            default: break
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return }
        tap = t
        let src = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }
}

// MARK: - MultitouchSupport (сирі дотики трекпада)

enum MT {
    typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    typealias Register = @convention(c) (UnsafeMutableRawPointer?, Callback) -> Void
    typealias Start = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
    typealias Stop = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias GetFamily = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<Int32>) -> Int32
    typealias GetService = @convention(c) (UnsafeMutableRawPointer?) -> io_service_t

    static let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    static var devices: [UnsafeMutableRawPointer] = []
    static var list: CFArray?

    static func sym<T>(_ name: String, _ type: T.Type) -> T? {
        guard let h = handle, let s = dlsym(h, name) else { return nil }
        return unsafeBitCast(s, to: type)
    }

    // Структура одного дотику — 96 байт
    static let callback: Callback = { _, data, count, timestamp, _ in
        var touches: [Touch] = []
        if let data = data, count > 0 {
            for i in 0..<Int(count) {
                let p = data + i * 96
                touches.append(Touch(id: p.load(fromByteOffset: 16, as: Int32.self),
                                     state: p.load(fromByteOffset: 20, as: Int32.self),
                                     x: p.load(fromByteOffset: 32, as: Float.self),
                                     y: p.load(fromByteOffset: 36, as: Float.self)))
            }
        }
        let events = recognizer.handle(touches, time: timestamp)
        let active = recognizer.isActive
        if !events.isEmpty || active {
            DispatchQueue.main.async { Actions.perform(events, active: active) }
        }
        return 0
    }

    /// Підключається до всіх трекпадів. false — якщо MultitouchSupport недоступний узагалі.
    /// Трекпадів може й не бути (Mac mini без Magic Trackpad): тоді чекаємо, поки під'єднають.
    @discardableResult
    static func start() -> Bool {
        guard let create = sym("MTDeviceCreateList", CreateList.self),
              let reg = sym("MTRegisterContactFrameCallback", Register.self),
              let st = sym("MTDeviceStart", Start.self) else { return false }
        stop()
        guard let arr = create()?.takeRetainedValue() else { return true }
        list = arr
        for i in 0..<CFArrayGetCount(arr) {
            guard let d = CFArrayGetValueAtIndex(arr, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: d)
            guard isTrackpad(dev) else { continue }   // Magic Mouse та інші не-трекпади
            reg(dev, callback)
            st(dev, 0)
            devices.append(dev)
        }
        return true
    }

    static func isTrackpad(_ dev: UnsafeMutableRawPointer) -> Bool {
        var family: Int32 = 0
        let familyID: Int32? = sym("MTDeviceGetFamilyID", GetFamily.self).flatMap { $0(dev, &family) == 0 ? family : nil }
        var pairs: [(page: Int, usage: Int)]? = nil
        var product: String? = nil
        if let getService = sym("MTDeviceGetService", GetService.self) {
            let service = getService(dev)
            if service != 0 {
                if let raw = IORegistryEntryCreateCFProperty(service, "DeviceUsagePairs" as CFString,
                                                             kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]] {
                    pairs = raw.compactMap { d in
                        guard let p = d["DeviceUsagePage"] as? Int, let u = d["DeviceUsage"] as? Int else { return nil }
                        return (page: p, usage: u)
                    }
                }
                product = IORegistryEntryCreateCFProperty(service, "Product" as CFString,
                                                          kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            }
        }
        return DeviceFilter.isTrackpad(usagePairs: pairs, familyID: familyID, product: product)
    }

    static func stop() {
        let unreg = sym("MTUnregisterContactFrameCallback", Register.self)
        let st = sym("MTDeviceStop", Stop.self)
        for d in devices { unreg?(d, callback); st?(d) }
        devices = []
        list = nil
    }
}

// MARK: - Підключення трекпадів на ходу (Magic Trackpad по Bluetooth чи USB)

enum DeviceWatcher {
    static var port: IONotificationPortRef?
    static var iterators: [io_iterator_t] = []
    static var pending: DispatchWorkItem?

    static func install() {
        guard port == nil, let p = IONotificationPortCreate(0) else { return }  // 0 = головний порт IOKit
        port = p
        IONotificationPortSetDispatchQueue(p, .main)
        let callback: IOServiceMatchingCallback = { _, iterator in
            DeviceWatcher.drain(iterator)
            DeviceWatcher.scheduleRestart()
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var it: io_iterator_t = 0
            if IOServiceAddMatchingNotification(p, type, IOServiceMatching("AppleMultitouchDevice"),
                                                callback, nil, &it) == KERN_SUCCESS {
                drain(it)  // вичитати наявні пристрої, щоб сповіщення почали надходити
                iterators.append(it)
            }
        }
    }

    static func drain(_ it: io_iterator_t) {
        var obj = IOIteratorNext(it)
        while obj != 0 {
            IOObjectRelease(obj)
            obj = IOIteratorNext(it)
        }
    }

    /// Пристрій з'являється не одразу повністю, тож перепідключаємося із затримкою й одним разом.
    static func scheduleRestart() {
        pending?.cancel()
        let w = DispatchWorkItem { MT.start() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }
}

// MARK: - Застосунок у рядку меню

final class AppDelegate: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!
    var accessItem: NSMenuItem!
    var accessSeparator: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Доступ «Універсальний доступ» потрібен, щоб надсилати клавіші гучності
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "Rimshot")

        let menu = NSMenu()
        // Попередження, коли macOS не дає доступу (після перевстановлення чи перезбирання)
        accessItem = NSMenuItem(title: "⚠️ Немає доступу: гучність і тапи не працюють…",
                                action: #selector(openAccessibility), keyEquivalent: "")
        accessItem.target = self
        accessItem.toolTip = "Відкрити Конфіденційність і безпека → Універсальний доступ"
        accessSeparator = .separator()
        menu.addItem(accessItem)
        menu.addItem(accessSeparator)

        let toggleItem = NSMenuItem(title: "Увімкнено", action: #selector(toggleEnabled(_:)), keyEquivalent: "")
        toggleItem.target = self
        toggleItem.state = .on
        menu.addItem(toggleItem)

        // Швидкість яскравості: зберігається між запусками
        let saved = UserDefaults.standard.float(forKey: "brightnessSensitivity")
        if saved > 0 { recognizer.brightnessSensitivity = saved }
        let speedItem = NSMenuItem(title: "Швидкість яскравості", action: nil, keyEquivalent: "")
        let speedMenu = NSMenu()
        for (title, value) in AppDelegate.speeds {
            let it = NSMenuItem(title: title, action: #selector(setSpeed(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = value
            it.state = value == recognizer.brightnessSensitivity ? .on : .off
            speedMenu.addItem(it)
        }
        speedItem.submenu = speedMenu
        menu.addItem(speedItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Вийти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu

        ClickFilter.install()
        refreshAccess()
        // Стежимо за доступом: показуємо попередження і ставимо фільтр кліків, щойно доступ з'явиться
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            if AXIsProcessTrusted() && ClickFilter.tap == nil { ClickFilter.install() }
            self?.refreshAccess()
        }

        if !MT.start() {
            let a = NSAlert()
            a.messageText = "Не вдалося підключитися до трекпада"
            a.informativeText = "Ця версія macOS не дає доступу до MultitouchSupport."
            a.runModal()
        }
        DeviceWatcher.install()

        // Після сну трекпад треба підключити заново
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MT.start() }
        }
    }

    func refreshAccess() {
        let ok = AXIsProcessTrusted()
        accessItem.isHidden = ok
        accessSeparator.isHidden = ok
        item.button?.image = NSImage(systemSymbolName: ok ? "hand.draw" : "exclamationmark.triangle",
                                     accessibilityDescription: "Rimshot")
    }

    @objc func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static let speeds: [(String, Float)] = [("Дуже повільно", 0.25), ("Повільно", 0.4),
                                            ("Середньо", 0.7), ("Швидко", 1.3)]

    @objc func setSpeed(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? Float else { return }
        recognizer.brightnessSensitivity = v
        UserDefaults.standard.set(v, forKey: "brightnessSensitivity")
        sender.menu?.items.forEach { $0.state = $0 === sender ? .on : .off }
    }

    @objc func toggleEnabled(_ sender: NSMenuItem) {
        recognizer.enabled.toggle()
        sender.state = recognizer.enabled ? .on : .off
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
