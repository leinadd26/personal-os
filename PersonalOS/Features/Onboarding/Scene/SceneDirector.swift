import Foundation
import simd

/// A value with weight. It can be sent somewhere else at any moment without a jump.
struct SpringValue {
    private(set) var value: Double
    var velocity = 0.0
    var target: Double
    /// Swings per second and how quickly they fade: 1 stops without overshooting.
    var speed = 2.0
    var damping = 0.8

    init(_ value: Double = 0, speed: Double = 2, damping: Double = 0.8) {
        (self.value, target, self.speed, self.damping) = (value, value, speed, damping)
    }

    mutating func go(_ target: Double, _ speed: Double? = nil, _ damping: Double? = nil) {
        self.target = target
        if let speed { self.speed = speed }
        if let damping { self.damping = damping }
    }

    mutating func jump(_ value: Double) { (self.value, target, velocity) = (value, value, 0) }

    mutating func step(_ time: Double) {
        let pull = 2 * .pi * speed
        velocity += (pull * pull * (target - value) - 2 * damping * pull * velocity) * time
        value += velocity * time
    }

    var isResting: Bool { abs(velocity) < 0.002 && abs(value - target) < 0.0005 }
}

/// Position in units, turns in radians, half sizes, and what is drawn on the front.
enum Channel: Int, CaseIterable {
    case x, y, z, rx, ry, rz, scale, alpha, width, height, depth, corner, tick, light, label, weld, length

    static let place: [Channel] = [.x, .y, .z, .rx, .ry, .rz]
}

typealias Pose = [Channel: Double]

/// One solid of the scene.
struct Part {
    private var springs = [SpringValue](repeating: SpringValue(), count: Channel.allCases.count)
    /// The screen the part lies on, and in which row.
    var home: (screen: Screen, row: Int)?

    enum Screen { case pad, phone }

    init(_ pose: Pose = [:]) {
        jump([.scale: 1, .width: 1.06, .height: 0.33, .depth: 0.17, .corner: 0.2, .label: 1, .length: 1])
        jump(pose)
    }

    subscript(_ channel: Channel) -> SpringValue {
        get { springs[channel.rawValue] }
        set { springs[channel.rawValue] = newValue }
    }

    mutating func go(_ pose: Pose, _ speed: Double? = nil, _ damping: Double? = nil) {
        for (channel, target) in pose { self[channel].go(target, speed, damping) }
    }

    mutating func jump(_ pose: Pose) {
        for (channel, value) in pose { self[channel].jump(value) }
    }

    /// A copy at the same place, standing still.
    var still: Part {
        var copy = Part()
        for channel in Channel.allCases { copy[channel].jump(self[channel].value) }
        return copy
    }

    mutating func tunePlace(_ speed: Double, _ damping: Double) {
        for channel in Channel.place { (self[channel].speed, self[channel].damping) = (speed, damping) }
    }

    mutating func step(_ time: Double) { for index in springs.indices { springs[index].step(time) } }

    var isResting: Bool { springs.allSatisfy(\.isResting) }
    var position: SIMD3<Double> { [self[.x].value, self[.y].value, self[.z].value] }
    var turn: SIMD3<Double> { [self[.rx].value, self[.ry].value, self[.rz].value] }
}

/// The onboarding's one continuous scene: three blocks of a day become the dials of a lock, and the
/// lock becomes the devices that show the day. The bow of the lock closes to the ring of the seal.
///
/// A step only gives everything new targets, some of them a little later. Whatever happens in between,
/// an early tap or a turned device, everything goes on from where it is.
@MainActor
final class SceneDirector {
    enum Devices { case both, pad, phone }
    enum Act { case welcome, lock, devices, entering }

    /// A moment of contact, to be felt.
    enum Contact { case touch, snap, refusal, success }

    private(set) var act = Act.welcome
    private(set) var devices = Devices.both
    /// Calm states instead of movement.
    var isStill = false
    var onContact: (Contact) -> Void = { _ in }
    var onWake: () -> Void = {}

    private var blocks = [Part](repeating: Part([.alpha: 0]), count: 3)
    /// The same day on the second device.
    private var copies = [Part](repeating: Part([.alpha: 0]), count: 3)
    private var pad = Part([.alpha: 0])
    private var phone = Part([.alpha: 0])
    private var bow = Part([.alpha: 0, .width: 0.47, .height: 0, .depth: 0.118, .corner: .pi / 2])
    private var seal = Part([.alpha: 0, .scale: 0, .width: 0.27, .height: 0.27, .depth: 0.07, .corner: 0.27])

    private var glow = SpringValue(0, speed: 0.8, damping: 1)
    private var mint = SpringValue(0, speed: 1, damping: 1)
    private var bowMint = SpringValue(0, speed: 2, damping: 1)
    private var hover = SpringValue(1, speed: 1, damping: 1)
    private var sway = SpringValue(0, speed: 1.2, damping: 1)
    private var check = SpringValue(0, speed: 1, damping: 1)
    private var visibility = SpringValue(1, speed: 2.4, damping: 1)
    /// What the finger does to the scene.
    private var yaw = SpringValue(0, speed: 1.3, damping: 0.55)
    private var pitch = SpringValue(0, speed: 1.3, damping: 0.55)
    private var lightX = SpringValue(0, speed: 1, damping: 1)
    private var lightY = SpringValue(0, speed: 1, damping: 1)

    private var time = 0.0
    private var clock = 0.0
    private var cues: [(time: Double, action: () -> Void)] = []

    // MARK: Steps

    init() { welcome() }

    private func begin(_ act: Act) {
        self.act = act
        time = 0
        cues = []
        fit()
        onWake()
    }

    private func at(_ time: Double, _ action: @escaping () -> Void) {
        let index = cues.firstIndex { $0.time > time } ?? cues.endIndex
        cues.insert((time, action), at: index)
    }

    /// Focus lands exactly, the pause gives way, sport is quick.
    private static let feel: [(speed: Double, damping: Double)] = [(1.75, 0.74), (1.45, 0.58), (2.15, 0.62)]

    func welcome() {
        begin(.welcome)
        glow.go(1)
        mint.go(0)
        hover.go(1)
        sway.go(0)
        let entrances: [Pose] = [
            [.x: 0.9, .y: 3.4, .z: 1.5, .rx: -0.5, .ry: -1.5, .rz: 0.55],
            [.x: -3.2, .y: 0.3, .z: 0.6, .rx: 0.5, .ry: 1.9, .rz: -0.3],
            [.x: 3.0, .y: -2.9, .z: 2.2, .rx: 1.5, .ry: -2.6, .rz: -0.9],
        ]
        for i in 0..<3 {
            if blocks[i][.alpha].value < 0.02 {
                blocks[i] = Part([.alpha: 0])
                blocks[i].jump(entrances[i])
            }
            let start = [0.10, 0.24, 0.38][i], feel = Self.feel[i]
            at(start) { [unowned self] in
                blocks[i].home = nil
                blocks[i].go([
                    .x: [0.30, 0, -0.30][i], .y: [0.80, 0, -0.80][i], .z: [-0.10, 0.10, 0.30][i], .rx: 0.46, .ry: -0.58, .rz: 0.20,
                    .width: 1.06, .height: 0.33, .depth: 0.17, .corner: [0.17, 0.26, 0.17][i],
                    .tick: 0, .light: 0, .label: 1, .weld: 0, .length: [0.88, 0.56, 0.72][i],
                ], feel.speed, feel.damping)
                blocks[i][.alpha].go(1, 3, 1)
            }
            at(start + [0.36, 0.44, 0.30][i]) { [unowned self] in onContact(i == 2 ? .snap : .touch) }
        }
        for i in 0..<3 { copies[i][.alpha].go(0, 4, 1) }
        for part in [\SceneDirector.pad, \.phone, \.bow, \.seal] { self[keyPath: part][.alpha].go(0, 4, 1) }
        settleIfStill()
    }

    func lock() {
        begin(.lock)
        hover.go(0, 1.5)
        glow.go(0.85)
        mint.go(0)
        bowMint.go(0)
        sway.go(0)
        (yaw.target, pitch.target) = (0, 0)
        for i in 0..<3 {
            // From the bottom to the top. Each one makes a full turn, like the dial of a lock.
            let start = Double(2 - i) * 0.075
            at(start) { [unowned self] in
                blocks[i].home = nil
                blocks[i].go([.x: 0, .z: 0, .rx: 0, .rz: 0, .weld: 0], 1.75, 0.80)
                blocks[i][.y].go(Double(1 - i) * 0.525 - 0.32, 1.75, 0.72)
                blocks[i][.ry].go(2 * .pi, 1.15, 0.80)
                blocks[i][.alpha].go(1, 3, 1)
                blocks[i].go([.width: 0.80, .height: 0.245, .depth: 0.33, .corner: 0.13], 1.7, 0.86)
                blocks[i][.label].go(0, 2.4, 1)
                blocks[i][.tick].go(1, 1.5, 0.9)
            }
            at(0.40 + Double(2 - i) * 0.09) { [unowned self] in onContact(.touch) }
        }
        // The bow comes out of the body, and clicks shut.
        bow = Part([.alpha: 0, .y: -0.35, .width: 0.47, .height: 0.25, .depth: 0.118, .corner: .pi / 2])
        at(0.60) { [unowned self] in
            bow[.alpha].jump(1)
            bow.go([.y: 0.92, .height: 0.62], 1.9, 0.70)
        }
        at(0.94) { [unowned self] in bow.go([.y: 0.70, .height: 0.55], 3.0, 0.62) }
        at(1.05) { [unowned self] in onContact(.snap) }
        settleIfStill()
    }

    /// How much of the form is filled in, from 0 to 3. One mark after the other lights up.
    func fill(_ count: Int) {
        guard act == .lock else { return }
        for i in 0..<3 { blocks[i][.light].go(count > i ? 1 : 0, 2.4, 1) }
        settleIfStill()
        onWake()
    }

    /// The dials search for the combination while the server is asked.
    func setBusy(_ isBusy: Bool) {
        guard act == .lock else { return }
        sway.go(isBusy && !isStill ? 1 : 0, isBusy ? 1.2 : 2.2, 1)
        onWake()
    }

    func refuse() {
        guard act == .lock else { return }
        setBusy(false)
        onContact(.refusal)
        guard !isStill else { return }
        for i in 0..<3 { blocks[i][.ry].velocity += [4, -5, 4][i] }
        bow[.y].velocity -= 1.2
    }

    func open(_ devices: Devices) {
        self.devices = devices
        begin(.devices)
        let hasBoth = devices == .both, hasPad = devices != .phone
        let main = hasPad ? \SceneDirector.pad : \.phone, screen = hasPad ? Part.Screen.pad : .phone
        glow.go(1)
        hover.go(0, 1.5)
        // The dials find their place, the bow springs open.
        sway.go(0, 2.6, 0.62)
        for i in 0..<3 {
            blocks[i][.light].go(1, 2.4, 1)
            at(0.02 + Double(i) * 0.07) { [unowned self] in
                blocks[i][.ry].velocity += 2.2
                onContact(.touch)
            }
        }
        at(0.24) { [unowned self] in
            bow[.y].go(1.12, 2.6, 0.52)
            onContact(.snap)
        }
        at(0.40) { [unowned self] in bow.go([.ry: -0.95, .x: -0.16, .z: 0.3], 1.7, 0.7) }

        // The screens
        pad = Part([.alpha: 0, .y: -3.6, .z: -2.4, .rx: 1.35, .ry: 0.5, .rz: -0.2, .width: 1.62, .height: 1.16, .depth: 0.065, .corner: 0.19])
        phone = hasPad
            ? Part([.alpha: 0, .x: 3.9, .y: -1.6, .z: 1.4, .rx: 0.5, .ry: -2.4, .rz: -0.5, .width: 0.53, .height: 1.10, .depth: 0.075, .corner: 0.20])
            : Part([.alpha: 0, .y: -3.4, .z: -1.6, .rx: 1.3, .ry: 0.4, .rz: -0.2, .width: 0.80, .height: 1.60, .depth: 0.09, .corner: 0.27])
        at(0.42) { [unowned self] in
            self[keyPath: main][.alpha].go(1, 3, 1)
            self[keyPath: main].go(hasBoth
                ? [.x: -0.36, .y: 0.16, .z: -0.35, .rx: -0.06, .ry: 0.30, .rz: 0.05]
                : [.x: 0, .y: 0, .z: 0, .rx: -0.06, .ry: 0.27, .rz: 0.035], 1.25, 0.74)
        }

        // Out of the lock, towards the eye, and down onto the screen
        for i in 0..<3 {
            at(0.44 + Double(i) * 0.06) { [unowned self] in
                blocks[i].go([.x: [-0.25, 0.1, 0.35][i], .y: [1.0, 0.12, -0.80][i], .z: 1.7, .rx: [-0.5, -0.35, 0.3][i], .rz: [0.16, -0.08, -0.18][i]], 1.5, 0.8)
                blocks[i][.ry].go(2 * .pi + [0.6, -0.3, 0.5][i], 1.4, 0.8)
                blocks[i][.tick].go(0, 1.9, 1)
                blocks[i].go([.width: 1.0, .height: 0.25, .depth: 0.12, .corner: 0.14], 1.6, 0.9)
            }
            at(0.80 + Double(i) * 0.11) { [unowned self] in
                blocks[i][.light].go(0, 2, 1)
                blocks[i][.label].go(1, 2, 1)
                blocks[i][.depth].go(0.05, 2.2, 0.9)
                blocks[i].go(hasPad ? [.width: hasBoth ? 1.06 : 1.32, .height: 0.245, .corner: 0.115] : [.width: 0.62, .height: 0.20, .corner: 0.10], 1.9, 0.85)
                blocks[i].home = (screen, i)
                blocks[i].tunePlace(2.3, 0.86)
                blocks[i][.weld].go(1, 1.5, 1)
            }
            // The screen gives way a little where a block lands.
            at(1.13 + Double(i) * 0.11) { [unowned self] in
                onContact(.touch)
                self[keyPath: main][.z].velocity -= 0.55
                self[keyPath: main][.rx].velocity += [-0.5, 0, 0.5][i]
            }
        }

        if hasBoth {
            at(0.86) { [unowned self] in
                phone[.alpha].go(1, 3, 1)
                phone.go([.x: 1.20, .y: -0.20, .z: 0.62, .rx: -0.05, .ry: -0.34, .rz: -0.05], 1.35, 0.76)
            }
            // Every block parts in two, and one of them moves over.
            for i in 0..<3 {
                let start = 1.40 + Double(i) * 0.10
                at(start) { [unowned self] in
                    let place = place(of: blocks[i])
                    copies[i] = blocks[i].still
                    copies[i].jump([
                        .x: place.position.x, .y: place.position.y, .z: place.position.z,
                        .rx: place.turn.x, .ry: place.turn.y, .rz: place.turn.z, .alpha: 1, .weld: 0, .label: 1,
                    ])
                    copies[i].go([.x: 0.55, .y: [1.05, 0.45, -0.15][i], .z: 2.0, .rx: -0.25, .ry: 2 * .pi + 0.3, .rz: -0.12], 1.7, 0.85)
                    copies[i].go([.width: 0.405, .height: 0.150, .depth: 0.045, .corner: 0.075], 1.7, 0.86)
                }
                at(start + 0.24) { [unowned self] in
                    copies[i].home = (.phone, i)
                    copies[i].tunePlace(1.9, 0.84)
                }
                at(start + 0.40) { [unowned self] in copies[i][.weld].go(1, 1.6, 1) }
                at(start + 0.52) { [unowned self] in
                    onContact(.touch)
                    phone[.z].velocity -= 0.5
                    phone[.rx].velocity += [-0.45, 0, 0.45][i]
                }
            }
        }

        // The bow closes to a ring, and the ring becomes the seal.
        let end = hasBoth ? 1.86 : 1.25
        let goal: Pose = hasBoth ? [.x: 0.62, .y: -1.02, .z: 1.05] : hasPad ? [.x: 1.36, .y: -1.0, .z: 0.5] : [.x: 0.70, .y: -1.36, .z: 0.5]
        at(0.72) { [unowned self] in
            bow[.height].go(0, 2.6, 1)
            bow.go([.ry: 0, .x: 0.2, .y: 1.62, .z: 0.6], 1.5, 0.85)
            bow.go([.width: 0.36, .depth: 0.07], 1.6, 0.9)
        }
        at(0.92) { [unowned self] in bow[.corner].go(.pi, 1.9, 1) }
        at(end - 0.42) { [unowned self] in
            bow.go(goal, 1.55, 0.80)
            bow[.ry].go(2 * .pi, 1.3, 0.9)
            bow.go([.width: 0.285, .depth: 0.036], 1.8, 0.9)
            bowMint.go(1, 1.6, 1)
        }
        at(end) { [unowned self] in
            seal.jump(goal)
            seal.jump([.scale: 0, .alpha: 1])
            seal[.scale].go(1, 2.4, 0.62)
            mint.go(0.55, 1.2, 1)
            check.jump(0)
            check.go(1, 1.15, 1)
        }
        at(end + 0.16) { [unowned self] in onContact(.success) }
        at(end + 0.50) { [unowned self] in mint.go(0.16, 0.6, 1) }
        settleIfStill()
    }

    /// Through this device's screen into the app.
    func enter(on own: Devices) {
        guard act == .devices else { return }
        begin(.entering)
        let isPad = own == .pad
        let ownScreen = isPad ? \SceneDirector.pad : \.phone, other = isPad ? \SceneDirector.phone : \.pad
        self[keyPath: ownScreen].go([.x: 0, .y: 0, .rx: 0, .ry: 0, .rz: 0], 1.5, 1)
        self[keyPath: ownScreen][.z].go(9.2, 0.95, 1)
        for part in [other, \.seal, \.bow] { self[keyPath: part][.alpha].go(0, 4, 1) }
        for i in 0..<3 {
            if isPad { copies[i][.alpha].go(0, 4, 1) } else if devices == .both { blocks[i][.alpha].go(0, 4, 1) }
        }
        (yaw.target, pitch.target) = (0, 0)
    }

    // MARK: Around the scene

    private var stage = CGRect.zero
    private var size = CGSize.zero
    private var centerX = SpringValue(0, speed: 1.8, damping: 0.95)
    private var centerY = SpringValue(0, speed: 1.8, damping: 0.95)
    private var unit = SpringValue(0, speed: 1.8, damping: 0.95)

    /// Where the interface leaves room, within the whole window. Both may change at any time.
    func place(stage: CGRect, in size: CGSize) {
        guard stage != self.stage || size != self.size else { return }
        (self.stage, self.size) = (stage, size)
        fit()
        onWake()
    }

    /// Width and height that are needed, and the height of the middle.
    private var extent: (width: Double, height: Double, middle: Double) {
        switch act {
        case .welcome: (3.5, 3.1, 0)
        case .lock: (2.4, 2.75, 0.12)
        case .devices, .entering:
            switch devices {
            case .both: (4.35, 2.95, -0.03)
            case .pad: (4.0, 2.75, 0)
            case .phone: (2.5, 3.7, 0)
            }
        }
    }

    private func fit() {
        guard size.width > 0 else { return }
        let isFirst = unit.value == 0
        if act == .entering {
            centerX.go(size.width / 2)
            centerY.go(size.height / 2)
        } else {
            let scale = max(min(stage.width / extent.width, stage.height / extent.height, 190), 12)
            unit.go(scale)
            centerX.go(stage.midX)
            centerY.go(stage.midY + extent.middle * scale)
            // No room left, for example with very large type above the keyboard.
            visibility.go(stage.height < 84 ? 0 : 1)
        }
        guard isFirst || isStill else { return }
        centerX.jump(centerX.target)
        centerY.jump(centerY.target)
        unit.jump(unit.target)
        if isFirst { visibility.jump(visibility.target) }
    }

    /// Follows the finger, in points. `nil` lets go.
    func tilt(_ drag: CGSize?) {
        guard !isStill, act == .welcome || act == .devices else { return }
        yaw.go(drag.map { 0.75 * tanh($0.width / 160) } ?? 0)
        pitch.go(drag.map { 0.55 * tanh($0.height / 160) } ?? 0)
        onWake()
    }

    /// The light moves when the device is moved, but never while someone types.
    func lean(x: Double, y: Double) {
        guard !isStill, act != .lock else { return }
        let new = (max(-0.5, min(0.5, x)), max(-0.35, min(0.35, y)))
        guard abs(new.0 - lightX.target) + abs(new.1 - lightY.target) > 0.012 else { return }
        lightX.go(new.0)
        lightY.go(new.1)
        onWake()
    }

    // MARK: Time

    var isResting: Bool {
        cues.isEmpty && hover.isResting && hover.value < 0.001 && sway.isResting && sway.value < 0.001
            && [glow, mint, bowMint, check, visibility, yaw, pitch, lightX, lightY, centerX, centerY, unit].allSatisfy(\.isResting)
            && (blocks + copies + [pad, phone, bow, seal]).allSatisfy(\.isResting)
    }

    func advance(_ interval: Double) {
        let count = max(1, Int((interval * 240).rounded())), step = interval / Double(count)
        for _ in 0..<count {
            time += step
            clock += step
            while let cue = cues.first, cue.time <= time {
                cues.removeFirst()
                cue.action()
            }
            for i in 0..<3 {
                follow(&blocks[i])
                follow(&copies[i])
                blocks[i].step(step)
                copies[i].step(step)
            }
            pad.step(step)
            phone.step(step)
            bow.step(step)
            seal.step(step)
            glow.step(step)
            mint.step(step)
            bowMint.step(step)
            hover.step(step)
            sway.step(step)
            check.step(step)
            visibility.step(step)
            yaw.step(step)
            pitch.step(step)
            lightX.step(step)
            lightY.step(step)
            centerX.step(step)
            centerY.step(step)
            unit.step(step)
        }
    }

    /// With reduced motion everything is simply where it belongs, and fades in there.
    private func settleIfStill() {
        guard isStill else { return }
        let contact = onContact, shown = visibility.target, place = (centerX, centerY, unit)
        onContact = { _ in }
        hover.jump(0)
        for _ in 0..<20 { advance(0.25) }
        onContact = contact
        (centerX, centerY, unit) = place
        visibility.jump(0)
        visibility.go(shown)
    }

    // MARK: Lying on a screen

    /// The row on the screen, in the scene.
    private func row(of part: Part) -> (position: SIMD3<Double>, turn: SIMD3<Double>)? {
        guard let home = part.home else { return nil }
        let isPad = home.screen == .pad, screen = isPad ? pad : phone
        let gap = isPad ? 0.62 : screen[.width].value > 0.6 ? 0.52 : 0.375
        let local = SIMD3(isPad && devices == .both ? -0.27 : 0, Double(1 - home.row) * gap - (isPad ? 0 : 0.06), screen[.depth].value + part[.depth].value - 0.012)
        // Whole turns that were made on the way stay.
        let turns = 2 * .pi * (part[.ry].value / (2 * .pi)).rounded()
        return (screen.position + Self.rotation(screen.turn) * local, screen.turn + [0, turns, 0])
    }

    private func follow(_ part: inout Part) {
        guard let row = row(of: part) else { return }
        for (channel, target) in zip(Channel.place, [row.position.x, row.position.y, row.position.z, row.turn.x, row.turn.y, row.turn.z]) {
            part[channel].target = target
        }
    }

    private func place(of part: Part) -> (position: SIMD3<Double>, turn: SIMD3<Double>) {
        guard let row = row(of: part) else { return (part.position, part.turn) }
        let hold = min(1, max(0, part[.weld].value))
        return (simd_mix(part.position, row.position, .init(repeating: hold)), simd_mix(part.turn, row.turn, .init(repeating: hold)))
    }

    private static func rotation(_ turn: SIMD3<Double>) -> simd_double3x3 {
        let (a, b, c, d, e, f) = (cos(turn.x), sin(turn.x), cos(turn.y), sin(turn.y), cos(turn.z), sin(turn.z))
        return simd_double3x3([c * e + d * b * f, a * f, -d * e + c * b * f], [-c * f + d * b * e, a * e, d * f + c * b * e], [d * a, -b, c * a])
    }

    // MARK: For the drawing

    private static let colors: [(top: SIMD3<Double>, bottom: SIMD3<Double>)] = [
        ([0.87, 0.79, 1], [0.61, 0.46, 1]), ([0.55, 0.46, 1], [0.33, 0.23, 0.93]), ([0.34, 0.24, 0.94], [0.165, 0.095, 0.60]),
    ]
    private static let metal = (top: SIMD3(0.74, 0.70, 0.92), bottom: SIMD3(0.36, 0.32, 0.60))
    private static let mint = (top: SIMD3(0.72, 1, 0.88), bottom: SIMD3(0.36, 0.86, 0.68))

    private enum Kind: Double { case block, bow, device, seal }

    /// Three vectors about the picture, then eight for each of the ten solids. See OnboardingScene.metal.
    /// - Parameter scale: pixels per point.
    func uniforms(width: Int, height: Int, scale: Double) -> [SIMD4<Float>] {
        var result = [SIMD4<Double>]()
        result.reserveCapacity(83)
        result.append([Double(width), Double(height), centerX.value * scale, centerY.value * scale])
        result.append([max(unit.value * scale, 1), lightX.value, lightY.value, 0])
        result.append([glow.value, mint.value, min(1, max(0, visibility.value)), 0])

        let scene = Self.rotation([pitch.value, yaw.value, 0])
        func add(_ part: Part, _ kind: Kind, _ colors: (top: SIMD3<Double>, bottom: SIMD3<Double>), symbol: Int = 0, length: Double? = nil, hovers: Bool = false) {
            var (position, turn) = place(of: part)
            if hovers {
                let i = Double(symbol)
                position.y += sin(clock * [1.1, 0.85, 1.35][symbol] + i * 1.7) * 0.055 * hover.value
                turn.x += sin(clock * 0.9 + i) * 0.025 * hover.value
                turn.z += sin(clock * 0.7 + i * 2) * 0.02 * hover.value
                turn.y += sin(clock * [2.6, 3.1, 3.7][symbol] + [0, 2.1, 4.2][symbol]) * 0.34 * sway.value
            }
            let axes = scene * Self.rotation(turn), scale = part[.scale].value, depth = part[.depth].value, height = max(0, part[.height].value)
            let edge = switch kind {
            case .device: min(0.045, depth * 0.7)
            case .seal: 0.05
            case .block, .bow: min(0.075, depth * 0.62, height * 0.5)
            }
            func unit(_ channel: Channel) -> Double { min(1, max(0, part[channel].value)) }
            result.append(SIMD4(scene * position, max(scale, 0.001)))
            result.append(SIMD4(axes.columns.0, part[.width].value))
            result.append(SIMD4(axes.columns.1, height))
            result.append(SIMD4(axes.columns.2, depth))
            result.append([part[.corner].value, edge, kind.rawValue, scale < 0.01 ? 0 : unit(.alpha)])
            result.append(SIMD4(colors.top, unit(.tick)))
            result.append(SIMD4(colors.bottom, unit(.light)))
            result.append([Double(symbol), unit(.label), length ?? part[.length].value, 1])
        }

        for i in 0..<3 { add(blocks[i], .block, Self.colors[i], symbol: i, hovers: true) }
        for i in 0..<3 { add(copies[i], .block, Self.colors[i], symbol: i) }
        add(pad, .device, Self.metal)
        add(phone, .device, Self.metal, symbol: 1)
        let share = SIMD3(repeating: min(1, max(0, bowMint.value)))
        add(bow, .bow, (simd_mix([0.93, 0.90, 1], Self.mint.top, share), simd_mix([0.56, 0.48, 0.86], Self.mint.bottom, share)))
        add(seal, .seal, Self.mint, length: min(1, max(0, check.value)))
        return result.map { SIMD4<Float>($0) }
    }
}
