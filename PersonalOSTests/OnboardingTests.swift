import Foundation
import Metal
import Testing
import UIKit
import XCTest
@testable import PersonalOS

/// A server in memory whose first synchronisation can fail or take its time.
@MainActor
private struct World {
    let server = MemoryServer()
    let backend: MemoryBackend
    let sync: SyncStore

    init(kind: DeviceValue.Kind = .iPhone, isSignedIn: Bool = false, failure: MemoryBackend.Failure? = nil, folder: URL? = nil) {
        backend = MemoryBackend(server: server, isSignedIn: isSignedIn, failure: failure)
        sync = SyncStore(backend: backend, folder: folder, deviceID: "own", name: kind.rawValue, kind: kind, delay: .seconds(60)) { _ in [] }
    }

    func register(_ kind: DeviceValue.Kind) throws {
        _ = server.write(try JSONEncoder().encode(DeviceValue(name: kind.rawValue, kind: kind, seenAt: .now)), to: "other", in: .devices, after: nil)
    }

    func flow() -> Onboarding {
        let flow = Onboarding(account: sync)
        flow.start()
        flow.email = " test@example.com "
        flow.password = MemoryBackend.password
        return flow
    }
}

@MainActor
struct OnboardingTests {
    // MARK: Whether there is one

    private func defaults() -> UserDefaults {
        let name = UUID().uuidString
        return UserDefaults(suiteName: name)!
    }

    @Test func aNewDeviceIsSetUpOnce() async {
        let defaults = defaults()
        let setup = Setup(defaults: defaults, hasData: false)
        #expect(setup.stage == .checking)
        await setup.decide { false }
        #expect(setup.stage == .running)
        setup.finish()
        #expect(setup.stage == .done)
        #expect(Setup(defaults: defaults, hasData: false).stage == .done)
    }

    @Test func aDeviceInUseSkipsItAtOnce() {
        let defaults = defaults()
        #expect(Setup(defaults: defaults, hasData: true).stage == .done)
        // Also after its data has been removed, or after signing out.
        #expect(Setup(defaults: defaults, hasData: false).stage == .done)
    }

    @Test func aStoredSessionSkipsIt() async {
        let setup = Setup(defaults: defaults(), hasData: false)
        await setup.decide { true }
        #expect(setup.stage == .done)
    }

    @Test func aSetupLeftHalfwayGoesOn() async {
        let defaults = defaults()
        await Setup(defaults: defaults, hasData: false).decide { false }
        // Meanwhile files and a session exist, but the synchronisation is missing.
        let again = Setup(defaults: defaults, hasData: true)
        #expect(again.stage == .checking)
        await again.decide { true }
        #expect(again.stage == .running)
    }

    @Test func dataOfEarlierVersionsIsFound() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(!Setup.hasData(in: folder))
        try FileManager.default.createDirectory(at: folder.appending(path: "Plans"), withIntermediateDirectories: true)
        #expect(!Setup.hasData(in: folder))
        try Data("{}".utf8).write(to: folder.appending(path: "Plans/2026-12-28.json"))
        #expect(Setup.hasData(in: folder))
    }

    // MARK: Signing in

    @Test func theFirstDeviceIsReadyWithoutASecondOne() async {
        let world = World(kind: .iPad), flow = world.flow()
        await flow.connect()
        #expect(flow.step == .connected && flow.problem == nil && flow.password.isEmpty)
        #expect(flow.devices == .pad)
        #expect(flow.summary.contains("Dieses iPad ist abgeglichen"))
    }

    @Test func onlyKnownDevicesAreShown() async throws {
        let world = World()
        try world.register(.iPad)
        let flow = world.flow()
        await flow.connect()
        #expect(flow.devices == .both)
        // It is registered, but nobody reports it as connected.
        #expect(flow.summary == "Dieses iPhone ist abgeglichen. Dein iPad gehört zum selben Konto.")
    }

    @Test func wrongCredentialsStayInTheForm() async {
        let world = World(), flow = world.flow()
        var refusals = 0
        flow.onRefusal = { refusals += 1 }
        flow.password = "falsch"
        await flow.connect()
        #expect(flow.step == .signIn && flow.needsSignIn && refusals == 1)
        #expect(flow.problem == "E-Mail oder Passwort stimmt nicht.")
        flow.password = MemoryBackend.password
        await flow.connect()
        #expect(flow.step == .connected)
    }

    @Test func offlineStaysInTheForm() async {
        let world = World(failure: .offline), flow = world.flow()
        await flow.connect()
        #expect(flow.step == .signIn && flow.needsSignIn && flow.problem?.hasPrefix("Keine Verbindung") == true)
        #expect(!flow.password.isEmpty)
    }

    /// An earlier synchronisation doesn't count, only one for the present sign-in.
    @Test func successNeedsASynchronisation() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let account = folder.appending(path: MemoryBackend.account.id.uuidString)
        try FileManager.default.createDirectory(at: account, withIntermediateDirectories: true)
        try JSONEncoder().encode(Date.now).write(to: account.appending(path: "last-sync.json"))

        let world = World(isSignedIn: true, failure: .offline, folder: folder)
        #expect(await world.sync.restore())
        #expect(world.sync.lastSync != nil && !world.sync.isConfirmed)
        let flow = Onboarding(account: world.sync)
        #expect(flow.step == .signIn && !flow.needsSignIn && flow.canConnect)
        await flow.connect()
        #expect(flow.step == .signIn && flow.problem?.hasPrefix("Du bist angemeldet, aber gerade offline") == true)
        #expect(!flow.confirm())

        world.backend.failure = nil
        await flow.connect()
        #expect(flow.step == .connected && world.sync.isConfirmed)
    }

    /// The store repeats by itself. The onboarding goes on then, without another tap.
    @Test func aRepetitionInTheBackgroundIsEnough() async {
        let world = World(isSignedIn: true, failure: .offline)
        _ = await world.sync.restore()
        let flow = Onboarding(account: world.sync)
        await flow.connect()
        world.backend.failure = nil
        await world.sync.synchronize()
        #expect(flow.confirm() && flow.step == .connected)
    }

    @Test func anExpiredSessionAsksForTheFormAgain() async {
        let world = World(isSignedIn: true, failure: .expired)
        _ = await world.sync.restore()
        let flow = Onboarding(account: world.sync)
        await flow.connect()
        #expect(flow.step == .signIn && flow.needsSignIn && flow.problem?.contains("abgelaufen") == true)
    }

    @Test func thePreviewKnowsNoServer() async {
        let flow = Onboarding(account: PreviewAccount(deviceKind: .iPhone), isPreview: true)
        flow.start()
        #expect(flow.progress == 0)
        flow.email = PreviewAccount.email
        #expect(flow.progress == 1)
        flow.password = PreviewAccount.password
        #expect(flow.progress == 3)
        await flow.connect()
        #expect(flow.step == .connected && flow.devices == .both)
    }

    // MARK: The scene

    private func director(size: CGSize = CGSize(width: 390, height: 844)) -> SceneDirector {
        let director = SceneDirector()
        director.place(stage: CGRect(x: 0, y: 60, width: 390, height: 420), in: size)
        return director
    }

    /// The largest change of any number from one picture to the next.
    private func jump(_ director: SceneDirector, over seconds: Double) -> Float {
        var last = director.uniforms(width: 390, height: 844, scale: 1), largest: Float = 0
        for _ in 0..<Int(seconds * 120) {
            director.advance(1 / 120)
            let next = director.uniforms(width: 390, height: 844, scale: 1)
            // Position and axes of the three blocks
            for block in 0..<3 {
                for vector in 0..<4 {
                    let index = 3 + block * 8 + vector
                    let change: SIMD4<Float> = next[index] - last[index]
                    largest = max(largest, change.max(), -change.min())
                }
            }
            last = next
        }
        return largest
    }

    @Test func earlyTapsNeverMakeTheBlocksJump() {
        for wait in [0.05, 0.3, 0.7, 1.5] {
            let director = director()
            #expect(jump(director, over: wait) < 0.4)
            director.lock()
            #expect(jump(director, over: wait) < 0.4)
            director.setBusy(true)
            #expect(jump(director, over: wait) < 0.4)
            director.refuse()
            #expect(jump(director, over: wait) < 0.4)
            director.open(.both)
            #expect(jump(director, over: 3) < 0.4)
            #expect(director.uniforms(width: 1, height: 1, scale: 1).allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite })
        }
    }

    /// Nothing is drawn any more once everything lies still, for the battery and a calm form.
    @Test func theSceneComesToRest() {
        let director = director()
        director.advance(1)
        director.lock()
        director.fill(3)
        for _ in 0..<40 { director.advance(0.25) }
        #expect(director.isResting)
        director.open(.phone)
        #expect(!director.isResting)
        for _ in 0..<60 { director.advance(0.25) }
        #expect(director.isResting)
    }

    @Test func contactsAreFeltInOrder() {
        let director = director()
        var contacts: [SceneDirector.Contact] = []
        director.advance(2)
        director.onContact = { contacts.append($0) }
        director.lock()
        for _ in 0..<20 { director.advance(0.1) }
        #expect(contacts == [.touch, .touch, .touch, .snap])
        contacts = []
        director.open(.both)
        for _ in 0..<40 { director.advance(0.1) }
        #expect(contacts.first == .touch && contacts.last == .success)
        #expect(contacts.filter { $0 == .success }.count == 1 && contacts.count == 11)
    }

    @Test func reducedMotionGoesStraightToTheEnd() {
        let director = director()
        director.isStill = true
        director.lock()
        #expect(jump(director, over: 1) < 0.001)
        director.open(.both)
        #expect(jump(director, over: 1) < 0.001)
    }

    // MARK: Times on the iPad

    @Test(arguments: [
        (0, "0 s"), (50, "50 s"), (59, "59 s"), (59.995, "1 min"), (60, "1 min"), (61, "1 min 1 s"), (770, "12 min 50 s"),
        (3599, "59 min 59 s"), (3600, "1 h"), (3659, "1 h"), (4200, "1 h 10 min"), (7325, "2 h 2 min"),
    ] as [(TimeInterval, String)])
    func measuredDurations(seconds: TimeInterval, text: String) {
        #expect(RunReading.duration(seconds) == text)
    }
}

/// Pictures of the movement, one contact sheet per act, to look at the scene frame by frame.
final class OnboardingFrames: XCTestCase {
    @MainActor
    func testFrames() throws {
        let renderer = try XCTUnwrap(SceneRenderer(), "The shader doesn't load")
        let cell = CGSize(width: 200, height: 190)

        func director() -> SceneDirector {
            let director = SceneDirector()
            director.place(stage: CGRect(origin: .zero, size: cell), in: cell)
            return director
        }
        func sheet(_ name: String, _ director: SceneDirector, step: Double, count: Int = 30) throws {
            var images: [CGImage] = []
            for _ in 0..<count {
                images.append(try picture(renderer, director, cell, scale: 2))
                director.advance(step)
            }
            let columns = 6, rows = (count + columns - 1) / columns
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.5
            let size = CGSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows))
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                for (i, image) in images.enumerated() {
                    UIImage(cgImage: image).draw(in: CGRect(x: CGFloat(i % columns) * cell.width, y: CGFloat(i / columns) * cell.height, width: cell.width - 1, height: cell.height - 1))
                }
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "onboarding-frames-\(name)-portrait-"
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        let scene = director()
        try sheet("1", scene, step: 0.05)
        scene.lock()
        try sheet("2", scene, step: 0.05)
        scene.fill(3)
        scene.setBusy(true)
        scene.advance(1.2)
        scene.open(.both)
        try sheet("3", scene, step: 0.08)
        for (name, devices) in [("4-pad", SceneDirector.Devices.pad), ("4-phone", .phone)] {
            let scene = director()
            scene.lock()
            scene.advance(2)
            scene.open(devices)
            try sheet(name, scene, step: 0.1, count: 24)
        }
        scene.enter(on: .phone)
        try sheet("5", scene, step: 0.05, count: 12)
    }

    @MainActor
    private func picture(_ renderer: SceneRenderer, _ director: SceneDirector, _ size: CGSize, scale: Double) throws -> CGImage {
        let width = Int(size.width * scale), height = Int(size.height * scale)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SceneRenderer.format, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let buffer = try XCTUnwrap(renderer.queue.makeCommandBuffer())
        renderer.draw(director.uniforms(width: width, height: height, scale: scale), pass: pass, in: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        XCTAssertNil(buffer.error)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ))
        return try XCTUnwrap(context.makeImage())
    }
}
