import Foundation

/// The direction the hair runs in, turned into a streak pattern that follows it.
///
/// Highlights and balayage are painted along the strands, so the streaks must bend with waves and curls instead of running straight
/// down the picture. This finds the strand direction at every point from the structure tensor of the photo's lightness
/// (strands are where lightness changes least), then smears noise along that direction (line integral convolution).
/// The result is a set of soft streaks of varied width and spacing that follow the hair.
///
/// It is built once per photo on a fixed small grid and sampled in photo fractions, so a thumbnail, the live preview
/// and the saved full-size picture all get exactly the same streaks.
final class StrandField {
    /// Long side of the working grid.
    static let gridSide = 448

    let width: Int
    let height: Int
    /// Streak value per grid point, normalised to mean 0 and standard deviation 1. Higher is more likely a streak.
    let streak: [Float]
    /// Wide painted swaths for balayage, normalised like `streak`: fewer and broader, following the same strands.
    let swath: [Float]
    /// A slow value per grid point, 0...1, that is nearly constant along one streak: used to vary each streak's
    /// strength and where it starts below the roots.
    let tone: [Float]

    init(image: RGBAImage) {
        let small = image.resized(maxSide: StrandField.gridSide)
        let w = small.width, h = small.height
        width = w
        height = h
        let n = w * h
        // Grid sizes below are tuned for a 448 grid; scale them when the photo itself is smaller.
        let k = Float(max(w, h)) / Float(StrandField.gridSide)

        // 1. Log lightness: dark hair keeps its strand texture instead of looking flat next to bright edges.
        var lum = [Float](repeating: 0, count: n)
        small.pixels.withUnsafeBufferPointer { p in
            for i in 0..<n {
                let red: Float = Float(p[i * 4]), green: Float = Float(p[i * 4 + 1]), blue: Float = Float(p[i * 4 + 2])
                let y: Float = (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
                lum[i] = logf(y + 0.03)
            }
        }

        // 2. Structure tensor from Sobel gradients.
        var jxx = [Float](repeating: 0, count: n)
        var jyy = [Float](repeating: 0, count: n)
        var jxy = [Float](repeating: 0, count: n)
        lum.withUnsafeBufferPointer { l in
            for y in 0..<h {
                let ym = max(0, y - 1), yp = min(h - 1, y + 1)
                for x in 0..<w {
                    let xm = max(0, x - 1), xp = min(w - 1, x + 1)
                    let gxMid: Float = l[y * w + xp] - l[y * w + xm]
                    let gxTop: Float = l[ym * w + xp] - l[ym * w + xm]
                    let gxBot: Float = l[yp * w + xp] - l[yp * w + xm]
                    let gyMid: Float = l[yp * w + x] - l[ym * w + x]
                    let gyLeft: Float = l[yp * w + xm] - l[ym * w + xm]
                    let gyRight: Float = l[yp * w + xp] - l[ym * w + xp]
                    let gx: Float = 2 * gxMid + gxTop + gxBot
                    let gy: Float = 2 * gyMid + gyLeft + gyRight
                    let i = y * w + x
                    jxx[i] = gx * gx
                    jyy[i] = gy * gy
                    jxy[i] = gx * gy
                }
            }
        }
        let r = max(1, Int((Float(StrandField.gridSide) * 0.009 * k).rounded()))
        func blur2(_ a: [Float], _ radius: Int) -> [Float] {
            PlaneOps.boxBlur(PlaneOps.boxBlur(Plane(width: w, height: h, data: a), radius: radius), radius: radius).data
        }
        var axx = blur2(jxx, r), ayy = blur2(jyy, r), axy = blur2(jxy, r)
        // Keep only the orientation, so one strong edge (a collar, an arm) does not outweigh the fine strands next to it.
        var meanTrace: Float = 0
        for i in 0..<n { meanTrace += axx[i] + ayy[i] }
        meanTrace /= Float(max(1, n))
        let floorTrace = 0.02 * meanTrace + 1e-9
        for i in 0..<n {
            let t = axx[i] + ayy[i] + floorTrace
            axx[i] /= t; ayy[i] /= t; axy[i] /= t
        }
        // A wider view as well, so a stray edge cannot flip the flow.
        let R = r * 3
        let bxx = blur2(axx, R), byy = blur2(ayy, R), bxy = blur2(axy, R)
        var dirX = [Float](repeating: 0, count: n)
        var dirY = [Float](repeating: 1, count: n)
        for i in 0..<n {
            // A small pull towards "falls downwards" where the photo has no clear direction.
            let xx = 0.6 * axx[i] + 0.4 * bxx[i] + 0.06
            let yy = 0.6 * ayy[i] + 0.4 * byy[i]
            let xy = 0.6 * axy[i] + 0.4 * bxy[i]
            // Dominant gradient angle; the strands run across it.
            let a = 0.5 * atan2f(2 * xy, xx - yy)
            var dx = -sinf(a), dy = cosf(a)
            if dy < 0 { dx = -dx; dy = -dy }
            dirX[i] = dx
            dirY[i] = dy
        }

        // 3. Noise to smear: fine and medium cells for streaks of varied width, coarse cells for the per-streak tone.
        let c1 = 0.85 * k, c2 = 1.8 * k, c3 = 9 * k, c4 = 5 * k, c5 = 2.25 * k
        var fine = [Float](repeating: 0, count: n)
        var coarse = [Float](repeating: 0, count: n)
        var broad = [Float](repeating: 0, count: n)
        for y in 0..<h {
            for x in 0..<w {
                let fx = Float(x), fy = Float(y)
                fine[y * w + x] = 0.7 * HairPixel.noise(fx / c1, fy / c1, 31) + 0.3 * HairPixel.noise(fx / c2 + 7, fy / c2 + 3, 32)
                coarse[y * w + x] = HairPixel.noise(fx / c3, fy / c3, 33)
                broad[y * w + x] = 0.75 * HairPixel.noise(fx / c4, fy / c4, 34) + 0.25 * HairPixel.noise(fx / c5 + 5, fy / c5 + 9, 35)
            }
        }

        // 4. Line integral convolution: average the noise along the strand through each point, both ways.
        let steps = max(8, Int(Float(StrandField.gridSide) * 0.15 * k))
        var weights = [Float](repeating: 0, count: steps)
        for s in 0..<steps { weights[s] = 0.5 + 0.5 * cosf(Float.pi * Float(s) / Float(steps)) }
        var outF = [Float](repeating: 0, count: n)
        var outC = [Float](repeating: 0, count: n)
        var outW = [Float](repeating: 0, count: n)
        broad.withUnsafeBufferPointer { bp in
        outW.withUnsafeMutableBufferPointer { owb in
        let ow = owb.baseAddress!
        fine.withUnsafeBufferPointer { fp in
            coarse.withUnsafeBufferPointer { cp in
                dirX.withUnsafeBufferPointer { dxp in
                    dirY.withUnsafeBufferPointer { dyp in
                        weights.withUnsafeBufferPointer { wp in
                            outF.withUnsafeMutableBufferPointer { ofb in
                                outC.withUnsafeMutableBufferPointer { ocb in
                                    let of = ofb.baseAddress!, oc = ocb.baseAddress!
                                    let maxX = max(0, Float(w) - 1.001), maxY = max(0, Float(h) - 1.001)
                                    DispatchQueue.concurrentPerform(iterations: h) { y in
                                        for x in 0..<w {
                                            var sf: Float = 0, sc: Float = 0, sb: Float = 0, sw: Float = 0
                                            for pass in 0..<2 {
                                                let sign: Float = pass == 0 ? 1 : -1
                                                var px = Float(x), py = Float(y)
                                                let i0 = y * w + x
                                                var vx = dxp[i0] * sign, vy = dyp[i0] * sign
                                                for s in 0..<steps {
                                                    if s > 0 || sign > 0 {
                                                        // Bilinear sample of both noise planes.
                                                        let cx = min(max(px, 0), maxX), cy = min(max(py, 0), maxY)
                                                        let x0 = Int(cx), y0 = Int(cy)
                                                        let tx = cx - Float(x0), ty = cy - Float(y0)
                                                        let j00 = y0 * w + x0, j01 = y0 * w + min(w - 1, x0 + 1)
                                                        let j10 = min(h - 1, y0 + 1) * w + x0, j11 = min(h - 1, y0 + 1) * w + min(w - 1, x0 + 1)
                                                        let fTop: Float = fp[j00] + (fp[j01] - fp[j00]) * tx
                                                        let fBot: Float = fp[j10] + (fp[j11] - fp[j10]) * tx
                                                        let cTop: Float = cp[j00] + (cp[j01] - cp[j00]) * tx
                                                        let cBot: Float = cp[j10] + (cp[j11] - cp[j10]) * tx
                                                        let f: Float = fTop + (fBot - fTop) * ty
                                                        let c: Float = cTop + (cBot - cTop) * ty
                                                        let bTop: Float = bp[j00] + (bp[j01] - bp[j00]) * tx
                                                        let bBot: Float = bp[j10] + (bp[j11] - bp[j10]) * tx
                                                        let bv: Float = bTop + (bBot - bTop) * ty
                                                        let wt = wp[s]
                                                        sf += wt * f
                                                        sc += wt * c
                                                        sb += wt * bv
                                                        sw += wt
                                                    }
                                                    // Step along the strand, keeping the way we are going (the direction has no sign).
                                                    let ix = min(max(Int(px + 0.5), 0), w - 1), iy = min(max(Int(py + 0.5), 0), h - 1)
                                                    var nx = dxp[iy * w + ix], ny = dyp[iy * w + ix]
                                                    if nx * vx + ny * vy < 0 { nx = -nx; ny = -ny }
                                                    vx = nx; vy = ny
                                                    px += vx
                                                    py += vy
                                                }
                                            }
                                            of[y * w + x] = sf / max(sw, 1e-6)
                                            oc[y * w + x] = sc / max(sw, 1e-6)
                                            ow[y * w + x] = sb / max(sw, 1e-6)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        }
        }

        // 5. Normalise: streaks to mean 0 / deviation 1, tone to 0...1 around the middle.
        func meanStd(_ a: [Float]) -> (Float, Float) {
            var s: Double = 0, s2: Double = 0
            for v in a { s += Double(v); s2 += Double(v) * Double(v) }
            let m = s / Double(max(1, a.count))
            return (Float(m), Float(max(1e-12, s2 / Double(max(1, a.count)) - m * m).squareRoot()))
        }
        let (mf, sf) = meanStd(outF)
        let (mc, sc) = meanStd(outC)
        let (mw, sdw) = meanStd(outW)
        for i in 0..<n {
            outF[i] = (outF[i] - mf) / max(sf, 1e-6)
            outW[i] = (outW[i] - mw) / max(sdw, 1e-6)
            outC[i] = min(1, max(0, 0.5 + 0.28 * (outC[i] - mc) / max(sc, 1e-6)))
        }
        streak = outF
        swath = outW
        tone = outC
    }

    /// Bilinear sample at a point given in photo fractions (0...1).
    @inline(__always) func sample(nx: Float, ny: Float) -> (streak: Float, tone: Float, swath: Float) {
        let fx = min(max(nx * Float(width) - 0.5, 0), max(0, Float(width) - 1.001))
        let fy = min(max(ny * Float(height) - 0.5, 0), max(0, Float(height) - 1.001))
        let x0 = Int(fx), y0 = Int(fy)
        let tx = fx - Float(x0), ty = fy - Float(y0)
        let x1 = min(width - 1, x0 + 1), y1 = min(height - 1, y0 + 1)
        let a = y0 * width + x0, b = y0 * width + x1, c = y1 * width + x0, d = y1 * width + x1
        let sTop: Float = streak[a] + (streak[b] - streak[a]) * tx
        let sBot: Float = streak[c] + (streak[d] - streak[c]) * tx
        let tTop: Float = tone[a] + (tone[b] - tone[a]) * tx
        let tBot: Float = tone[c] + (tone[d] - tone[c]) * tx
        let wTop: Float = swath[a] + (swath[b] - swath[a]) * tx
        let wBot: Float = swath[c] + (swath[d] - swath[c]) * tx
        return (sTop + (sBot - sTop) * ty, tTop + (tBot - tTop) * ty, wTop + (wBot - wTop) * ty)
    }

    /// The streak value above which about `share` of the hair is covered (inverse of the normal distribution).
    static func threshold(forShare share: Float) -> Float {
        let p = min(max(1 - share, 1e-4), 1 - 1e-4)
        let q = p < 0.5 ? p : 1 - p
        let t = (-2 * logf(q)).squareRoot()
        let t2: Float = t * t
        let num: Float = 2.515517 + 0.802853 * t + 0.010328 * t2
        let den: Float = 1 + 1.432788 * t + 0.189269 * t2 + 0.001308 * t2 * t
        let z: Float = t - num / den
        return p < 0.5 ? -z : z
    }
}

/// Builds the strand field for one photo the first time a look needs it, then keeps it. Shared by every detail level
/// of that photo so previews and saved pictures match. Thread safe.
final class StrandFieldSource: @unchecked Sendable {
    private let image: RGBAImage
    private var field: StrandField?
    private let lock = NSLock()

    init(image: RGBAImage) { self.image = image }

    var value: StrandField {
        lock.lock()
        defer { lock.unlock() }
        if let f = field { return f }
        let f = StrandField(image: image)
        field = f
        return f
    }
}
