import XCTest
import UIKit
@testable import Lustra

final class EngineRenderTests: XCTestCase {
    func testStatsFindTheHair() {
        let (ctx, _, matte) = Synthetic.context()
        XCTAssertTrue(ctx.stats.hasHair)
        XCTAssertGreaterThan(ctx.stats.coverage, 0.15)
        XCTAssertLessThan(ctx.stats.coverage, 0.6)
        XCTAssertLessThan(ctx.stats.top, 0.2)
        XCTAssertGreaterThan(ctx.stats.bottom, 0.5)
        XCTAssertGreaterThan(matte.sum, 1000)
    }

    func testPixelsOutsideTheMatteAreUntouched() {
        let (ctx, img, matte) = Synthetic.context()
        var look = HairLook.default
        look.primary = HairColor(hex: 0xC2307F)
        let out = ctx.render(look)
        var changedOutside = 0
        for i in 0..<(img.width * img.height) where matte.data[i] < 0.01 {
            if out.pixels[i * 4] != img.pixels[i * 4] || out.pixels[i * 4 + 1] != img.pixels[i * 4 + 1] || out.pixels[i * 4 + 2] != img.pixels[i * 4 + 2] {
                changedOutside += 1
            }
        }
        XCTAssertEqual(changedOutside, 0)
    }

    func testRecolourMovesHairTowardsTheTargetHue() {
        let (ctx, img, matte) = Synthetic.context()
        let before = Synthetic.meanLab(img, matte: matte)
        for hex in [UInt32(0x2B79E0), 0xC2307F, 0x1B7F52] {
            var look = HairLook.default
            look.primary = HairColor(hex: hex)
            look.intensity = 1
            let out = ctx.render(look)
            let after = Synthetic.meanLab(out, matte: matte)
            let target = look.primary.lab
            let hAfter = atan2f(after.b, after.a), hTarget = atan2f(target.b, target.a)
            var d = abs(hAfter - hTarget)
            if d > .pi { d = 2 * .pi - d }
            XCTAssertLessThan(d, 0.5, "hue off for \(String(hex, radix: 16)); before \(before) after \(after)")
        }
    }

    func testDarkToLightKeepsStrandDetail() {
        let (ctx, img, matte) = Synthetic.context()
        var look = HairLook.default
        look.primary = HairColor(hex: 0xDDBA6E)
        look.intensity = 1
        let out = ctx.render(look)
        let after = Synthetic.meanLab(out, matte: matte)
        XCTAssertGreaterThan(after.L, 55, "blonde should be light")
        func sd(_ im: RGBAImage) -> Float {
            var s: Double = 0, s2: Double = 0, n = 0
            for i in 0..<(im.width * im.height) where matte.data[i] > 0.9 {
                let L = Double(ColorMath.lab(r: im.pixels[i * 4], g: im.pixels[i * 4 + 1], b: im.pixels[i * 4 + 2]).L)
                s += L; s2 += L * L; n += 1
            }
            let m = s / Double(n)
            return Float((s2 / Double(n) - m * m).squareRoot())
        }
        XCTAssertGreaterThan(sd(out), sd(img) * 0.7)
    }

    func testIntensityZeroLeavesPhotoAlone() {
        let (ctx, img, _) = Synthetic.context()
        var look = HairLook.default
        look.intensity = 0
        let out = ctx.render(look)
        XCTAssertEqual(out.pixels, img.pixels)
    }

    func testOmbreIsDarkerAtTheRootsThanTheTips() {
        let (ctx, _, matte) = Synthetic.context()
        var look = HairLook.default
        look.style = .ombre
        look.primary = HairColor(hex: 0x2E1C14)
        look.secondary = HairColor(hex: 0xDDBA6E)
        look.intensity = 1
        look.gradientStart = 0.3
        let out = ctx.render(look)
        func meanL(rows: ClosedRange<Int>) -> Float {
            var s: Float = 0
            var n = 0
            for y in rows {
                for x in 0..<out.width where matte[x, y] > 0.9 {
                    let i = y * out.width + x
                    s += ColorMath.lab(r: out.pixels[i * 4], g: out.pixels[i * 4 + 1], b: out.pixels[i * 4 + 2]).L
                    n += 1
                }
            }
            return n > 0 ? s / Float(n) : 0
        }
        XCTAssertLessThan(meanL(rows: 40...80) + 8, meanL(rows: 250...300))
    }

    func testGrayCoverOnlyColoursLightNeutralStrands() {
        var (img, matte) = Synthetic.portrait()
        for y in 0..<img.height {
            for x in 0..<200 where matte[x, y] > 0.9 {
                let i = (y * img.width + x) * 4
                let v = UInt8(150 + (x % 7) * 3)
                img.pixels[i] = v; img.pixels[i + 1] = v; img.pixels[i + 2] = v
            }
        }
        let ctx = HairContext(planes: PhotoPlanes(image: img), matte: matte)
        var look = HairLook.default
        look.primary = HairColor(hex: 0x6C42C2)
        look.intensity = 1
        look.grayCoverOnly = true
        let out = ctx.render(look)
        var leftChange = 0, rightChange = 0
        for y in 0..<img.height {
            for x in 0..<img.width where matte[x, y] > 0.9 {
                let i = (y * img.width + x) * 4
                let d = abs(Int(out.pixels[i]) - Int(img.pixels[i])) + abs(Int(out.pixels[i + 2]) - Int(img.pixels[i + 2]))
                if d > 30 { if x < 200 { leftChange += 1 } else { rightChange += 1 } }
            }
        }
        XCTAssertGreaterThan(leftChange, rightChange * 5)
        matte.clamp01()
    }

    func testRenderIsDeterministic() {
        let (ctx, _, _) = Synthetic.context()
        var look = HairLook.default
        look.style = .balayage
        look.secondary = HairColor(hex: 0xF0E0B0)
        XCTAssertEqual(ctx.render(look).pixels, ctx.render(look).pixels)
    }

    func testSanitizedLookNeverProducesNaN() {
        var look = HairLook.default
        look.intensity = .nan
        look.shine = 40
        look.brightness = -9
        let s = look.sanitized()
        XCTAssertEqual(s.intensity, 0)
        XCTAssertEqual(s.shine, 1)
        XCTAssertEqual(s.brightness, -1)
    }

    func testGuidedFilterKeepsFlatRegions() {
        let guide = Plane(width: 64, height: 64, fill: 0.5)
        let input = Plane(width: 64, height: 64, fill: 1)
        let q = PlaneOps.guidedFilter(guide: guide, input: input, radius: 4, eps: 1e-3)
        XCTAssertEqual(q.mean, 1, accuracy: 0.01)
    }

    func testBrushAddsAndRemovesHair() {
        var base = Plane(width: 100, height: 100)
        let add = BrushStroke(points: [CGPoint(x: 0.5, y: 0.5)], radius: 0.1, addsHair: true, hardness: 1)
        base = MatteRefiner.apply([add], to: base)
        XCTAssertEqual(base[50, 50], 1, accuracy: 0.01)
        XCTAssertEqual(base[5, 5], 0, accuracy: 0.001)
        let remove = BrushStroke(points: [CGPoint(x: 0.5, y: 0.5)], radius: 0.05, addsHair: false, hardness: 1)
        let after = MatteRefiner.apply([remove], to: base)
        XCTAssertEqual(after[50, 50], 0, accuracy: 0.01)
        XCTAssertGreaterThan(after[56, 50], 0.5)
    }

    func testEditHistoryUndoRedoAndLiveDrags() {
        var h = EditHistory(initial: 1)
        h.live(2)
        h.live(3)
        h.endLive()
        XCTAssertEqual(h.present, 3)
        h.commit(4)
        XCTAssertTrue(h.canUndo)
        h.undo()
        XCTAssertEqual(h.present, 3)
        h.undo()
        XCTAssertEqual(h.present, 1)
        XCTAssertFalse(h.canUndo)
        h.redo()
        XCTAssertEqual(h.present, 3)
        h.commit(9)
        XCTAssertFalse(h.canRedo)
    }

    func testLabRoundTrip() {
        for rgb in [(10, 20, 30), (255, 255, 255), (0, 0, 0), (200, 120, 40), (90, 200, 60)] {
            let lab = ColorMath.lab(r: UInt8(rgb.0), g: UInt8(rgb.1), b: UInt8(rgb.2))
            let back = ColorMath.srgb(L: lab.L, a: lab.a, b: lab.b)
            XCTAssertEqual(Int(back.r), rgb.0, accuracy: 2)
            XCTAssertEqual(Int(back.g), rgb.1, accuracy: 2)
            XCTAssertEqual(Int(back.b), rgb.2, accuracy: 2)
        }
    }

    // MARK: Highlights

    /// Strands drawn at an angle: the highlight streaks must run along them, not straight down the picture.
    func testHighlightStreaksFollowTheStrandDirection() {
        let w = 300, h = 400
        let angle: Float = 0.5 // strands lean this far (radians) from vertical
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let across = Float(x) * cosf(angle) - Float(y) * sinf(angle)
                let v = 110 + 60 * sinf(across * 1.3) + 20 * sinf(across * 0.37)
                let i = (y * w + x) * 4
                px[i] = UInt8(v); px[i + 1] = UInt8(v * 0.8); px[i + 2] = UInt8(v * 0.6)
            }
        }
        let field = StrandField(image: RGBAImage(width: w, height: h, pixels: px))
        let along = (dx: sinf(angle), dy: cosf(angle))
        let across = (dx: cosf(angle), dy: -sinf(angle))
        var dAlong: Float = 0, dAcross: Float = 0, dDown: Float = 0
        var wAlong: Float = 0, wAcross: Float = 0
        let step: Float = 6
        for gy in stride(from: 60, to: 340, by: 7) {
            for gx in stride(from: 60, to: 240, by: 7) {
                func at(_ x: Float, _ y: Float) -> Float { field.sample(nx: x / Float(w), ny: y / Float(h)).streak }
                let x = Float(gx), y = Float(gy)
                let c = at(x, y)
                dAlong += abs(at(x + along.dx * step, y + along.dy * step) - c)
                dAcross += abs(at(x + across.dx * step, y + across.dy * step) - c)
                dDown += abs(at(x, y + step) - c)
                // Balayage swaths are wider: compare over a longer step.
                func sw(_ x: Float, _ y: Float) -> Float { field.sample(nx: x / Float(w), ny: y / Float(h)).swath }
                let cw = sw(x, y)
                wAlong += abs(sw(x + along.dx * 12, y + along.dy * 12) - cw)
                wAcross += abs(sw(x + across.dx * 12, y + across.dy * 12) - cw)
            }
        }
        XCTAssertLessThan(dAlong * 2, dAcross, "streaks should change little along the strands")
        XCTAssertLessThan(dAlong * 1.3, dDown, "streaks should follow the strands, not run straight down")
        XCTAssertLessThan(wAlong * 2, wAcross, "balayage swaths should change little along the strands")
    }

    /// Thumbnails, the live preview and the saved picture share one strand field, so the highlights land in the same places.
    func testHighlightsMatchAcrossDetailLevels() {
        let (img, matte) = Synthetic.portrait()
        let source = StrandFieldSource(image: img)
        let small = img.resized(maxSide: 250)
        let big = HairContext(planes: PhotoPlanes(image: img, strands: source), matte: matte)
        let little = HairContext(planes: PhotoPlanes(image: small, strands: source),
                                 matte: PlaneOps.resize(matte, width: small.width, height: small.height))
        func blockDiff(_ look: HairLook) -> (Float, Int) {
            let a = big.render(look), b = little.render(look)
            // Compare 10x10 blocks of the big render with the matching 5x5 blocks of the small one, inside the hair.
            var diff: Float = 0, n = 0
            let block = 10
            let sb = small.width * block / img.width
            for by in stride(from: 0, to: img.height - block, by: block) {
                for bx in stride(from: 0, to: img.width - block, by: block) {
                    var inHair = true
                    var la: Float = 0, lb: Float = 0
                    for y in by..<(by + block) {
                        for x in bx..<(bx + block) {
                            if matte[x, y] < 0.95 { inHair = false }
                            let i = (y * a.width + x) * 4
                            la += ColorMath.lab(r: a.pixels[i], g: a.pixels[i + 1], b: a.pixels[i + 2]).L
                        }
                    }
                    guard inHair else { continue }
                    let x0 = bx * small.width / img.width, y0 = by * small.height / img.height
                    for y in y0..<min(b.height, y0 + sb) {
                        for x in x0..<min(b.width, x0 + sb) {
                            let i = (y * b.width + x) * 4
                            lb += ColorMath.lab(r: b.pixels[i], g: b.pixels[i + 1], b: b.pixels[i + 2]).L
                        }
                    }
                    diff += abs(la / Float(block * block) - lb / Float(sb * sb))
                    n += 1
                }
            }
            return (diff / Float(max(1, n)), n)
        }
        var look = HairLook.default
        look.primary = HairColor(hex: 0x42291B)
        look.secondary = HairColor(hex: 0xE3CFA6)
        look.intensity = 1
        let solid = blockDiff(look)
        for style in [HairStyleKind.highlights, .balayage] {
            look.style = style
            let styled = blockDiff(look)
            XCTAssertGreaterThan(styled.1, 100)
            // Resizing alone moves the blocks a little (solid colour); the streaks may add only a little on top.
            XCTAssertLessThan(styled.0, solid.0 + 2.5, "\(style) moved between detail levels")
        }
    }

    /// More highlight amount lightens more of the hair, and the streaks fade in below the roots.
    func testHighlightAmountAndSoftStart() {
        let (ctx, img, matte) = Synthetic.context()
        var look = HairLook.default
        look.style = .highlights
        look.primary = HairColor(hex: 0x2E1C14)
        look.secondary = HairColor(hex: 0xEDE4D3)
        look.intensity = 1
        func lightShare(_ amount: Double, rows: Range<Int>) -> Float {
            look.streakAmount = amount
            let out = ctx.render(look)
            var light = 0, n = 0
            for y in rows {
                for x in 0..<img.width where matte[x, y] > 0.95 {
                    let i = (y * img.width + x) * 4
                    if ColorMath.lab(r: out.pixels[i], g: out.pixels[i + 1], b: out.pixels[i + 2]).L > 45 { light += 1 }
                    n += 1
                }
            }
            return Float(light) / Float(max(1, n))
        }
        let top = Int(ctx.stats.top * Float(img.height))
        let mid = 200..<330
        XCTAssertGreaterThan(lightShare(0.9, rows: mid), lightShare(0.2, rows: mid) + 0.05)
        XCTAssertGreaterThan(lightShare(0.6, rows: mid), 0.05)
        XCTAssertLessThan(lightShare(0.6, rows: top..<(top + 6)), lightShare(0.6, rows: mid))
    }

    /// Balayage is lighter towards the ends than near the roots, and a larger amount paints more of the hair.
    func testBalayageIsLighterTowardsTheEnds() {
        let (ctx, img, matte) = Synthetic.context()
        var look = HairLook.default
        look.style = .balayage
        look.primary = HairColor(hex: 0x2E1C14)
        look.secondary = HairColor(hex: 0xEDE4D3)
        look.intensity = 1
        look.gradientStart = 0.3
        func lightShare(_ amount: Double, rows: Range<Int>) -> Float {
            look.streakAmount = amount
            let out = ctx.render(look)
            var light = 0, n = 0
            for y in rows {
                for x in 0..<img.width where matte[x, y] > 0.95 {
                    let i = (y * img.width + x) * 4
                    if ColorMath.lab(r: out.pixels[i], g: out.pixels[i + 1], b: out.pixels[i + 2]).L > 45 { light += 1 }
                    n += 1
                }
            }
            return Float(light) / Float(max(1, n))
        }
        let roots = 15..<45, ends = 290..<340
        XCTAssertGreaterThan(lightShare(0.5, rows: ends), lightShare(0.5, rows: roots) + 0.1)
        XCTAssertGreaterThan(lightShare(0.9, rows: ends), lightShare(0.2, rows: ends) + 0.05)
    }
}
