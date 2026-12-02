import Foundation
import Testing
@testable import AirTranslate

struct SoundWaveAnimationTests {
    @Test func bundledArtworkIsASeamlessThreeSecondLoop() throws {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = package.appendingPathComponent("Resources/Animations/SoundWaveRipples.json")
        let animation = try JSONDecoder().decode(SoundWaveAnimation.self, from: Data(contentsOf: source))

        #expect(animation.w == 512 && animation.h == 512)
        #expect(animation.fr == 60)
        #expect((animation.op - animation.ip) / animation.fr == 3)
        #expect(animation.loopingFrame(at: 3) == animation.ip)
        #expect(animation.loopingFrame(at: -0.5) == 150)

        let initial = animation.shapes(at: animation.ip)
        let changing = animation.shapes(at: 20)
        #expect(initial.count == 9)
        #expect(initial.filter { $0.strokeWidth != nil }.count == 3)
        #expect(initial == animation.shapes(at: animation.op))
        #expect(initial != changing)
        #expect(changing.allSatisfy { $0.rect.minX >= 0 && $0.rect.minY >= 0 &&
            $0.rect.maxX <= animation.w && $0.rect.maxY <= animation.h })
    }
}
