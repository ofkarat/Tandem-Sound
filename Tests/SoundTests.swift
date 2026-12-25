// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import CoreAudio
import Foundation
import TandemDSP

/// The sound path as Core Audio calls it, only that nobody hears it: a tone goes in, and what comes out is measured.
private final class Bench {
    let engine = ts_engine_create()
    static let rate = 48_000.0, block = 256
    private var position = 0
    /// What goes in.
    var hertz = 440.0, height: Float = 0.5
    private var input = [Float](repeating: 0, count: block * 2), output = [Float](repeating: 0, count: block * 2)

    init() {
        ts_engine_set_sample_rate(engine, Self.rate)
        ts_engine_set_input_count(engine, 1)
        ts_engine_set_limiter(engine, false)
    }

    deinit { ts_engine_destroy(engine) }

    static func tone(_ sample: Int, _ hertz: Double = 440, _ height: Float = 0.5) -> Float { height * Float(sin(2 * Double.pi * hertz * Double(sample) / rate)) }

    /// How much louder the tone comes out than it went in, in decibels.
    func gain() -> Double {
        _ = run(200)
        let all = run(80).map(Double.init), power = all.reduce(0) { $0 + $1 * $1 } / Double(all.count)
        return 10 * log10(power / (Double(height * height) / 2))
    }

    /// The left channel of so many blocks.
    func run(_ blocks: Int) -> [Float] {
        var all: [Float] = []
        for _ in 0..<blocks {
            for index in 0..<Self.block {
                input[index * 2] = Self.tone(position + index, hertz, height)
                input[index * 2 + 1] = input[index * 2]
            }
            var time = AudioTimeStamp()
            time.mSampleTime = Double(position)
            time.mFlags = .sampleTimeValid
            input.withUnsafeMutableBytes { source in
                output.withUnsafeMutableBytes { target in
                    var from = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(source.count), mData: source.baseAddress))
                    var to = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(target.count), mData: target.baseAddress))
                    _ = ts_engine_ioproc(0, &time, &from, &time, &to, &time, UnsafeMutableRawPointer(engine))
                }
            }
            position += Self.block
            for index in 0..<Self.block { all.append(output[index * 2]) }
        }
        return all
    }
}

/// The largest step from one sample to the next. A click is much steeper than the tone.
private func steepest(_ sound: [Float]) -> Float { zip(sound, sound.dropFirst()).map { abs($1 - $0) }.max() ?? 0 }
private let steepestTone: Float = 0.5 * Float(2 * Double.pi * 440 / Bench.rate)

/// The answer of ten peaking filters (RBJ cookbook, Q = √1.5) to a tone, in decibels.
private func cookbook(_ gains: [Double], _ hertz: Double) -> Double {
    let w = 2 * Double.pi * hertz / Bench.rate
    return zip(EQ.bands, gains).reduce(0) { sum, band in
        let a = pow(10, band.1 / 40), w0 = 2 * Double.pi * band.0 / Bench.rate, alpha = sin(w0) / (2 * 1.5.squareRoot())
        func power(_ first: Double, _ last: Double) -> Double {
            let real = first - 2 * cos(w0) * cos(w) + last * cos(2 * w), imaginary = -2 * cos(w0) * sin(w) + last * sin(2 * w)
            return real * real + imaginary * imaginary
        }
        return sum + 10 * log10(power(1 + alpha * a, 1 - alpha * a) / power(1 + alpha / a, 1 - alpha / a))
    }
}

func soundTests() {
    check("the sound comes through as it is, and later by exactly the delay") {
        let bench = Bench()
        _ = bench.run(200)
        let plain = bench.run(4)
        expect(zip(plain, 200 * Bench.block..<204 * Bench.block).allSatisfy { abs($0 - Bench.tone($1)) < 0.002 }, "unchanged")
        ts_engine_set_delay_ms(bench.engine, 118)
        _ = bench.run(1)
        let late = bench.run(4), shift = Int(0.118 * Bench.rate)
        expect(zip(late, 205 * Bench.block..<209 * Bench.block).allSatisfy { abs($0 - Bench.tone($1 - shift)) < 0.002 }, "118 ms later")
    }
    check("the headphones begin to wait for each other without a click") {
        let bench = Bench()
        var sound = Array(bench.run(200).suffix(4 * Bench.block))
        for delay: Float in [118, 140, 0, 900, 37] {
            ts_engine_set_delay_ms(bench.engine, delay)
            sound += bench.run(6)
        }
        // Between two places of the tone there is at most the whole height of it, spread over one block.
        expect(steepest(sound) < steepestTone * 1.5, "\(steepest(sound)) against \(steepestTone)")
        expect((sound.map(abs).max() ?? 0) <= 0.505, "never louder")
    }
    check("a talk and falling asleep are smooth, and at the end there is silence") {
        let bench = Bench()
        var sound = Array(bench.run(200).suffix(4 * Bench.block))
        for step in 1...8 {
            ts_engine_set_gain(bench.engine, Float(1 - 0.85 * Double(step) / 8))
            sound += bench.run(7)
        }
        expect(steepest(sound) < steepestTone * 1.2)
        let quiet = bench.run(40).suffix(1024).map(abs).max() ?? 1
        expect(abs(quiet - 0.075) < 0.004, "15 % of the sound is left: \(quiet)")
        ts_engine_set_gain(bench.engine, 0)
        expect((bench.run(60).suffix(1024).map(abs).max() ?? 1) < 0.0005, "not a sound")
    }
    check("the equalizer does to every tone what ten peaking filters do in any player") {
        let bench = Bench()
        bench.height = 0.05
        for preset in EQ.builtIn + [EQPreset(id: "", name: "", gains: (0..<10).map { $0 % 2 == 0 ? 12 : -12 })] {
            ts_engine_set_eq(bench.engine, preset.gains.map(Float.init))
            for hertz in [32.0, 90, 250, 1000, 3000, 8000, 16000] {
                bench.hertz = hertz
                let heard = bench.gain(), wanted = cookbook(preset.gains, hertz)
                expect(abs(heard - wanted) < 0.12, "\(preset.name), \(hertz) Hz: \(heard) instead of \(wanted)")
            }
        }
    }
    check("without an equalizer the sound is not touched at all, however loud it is") {
        let bench = Bench()
        ts_engine_set_limiter(bench.engine, true)
        ts_engine_set_eq(bench.engine, EQ.builtIn("rock")!.gains.map(Float.init))
        _ = bench.run(100)
        ts_engine_set_eq(bench.engine, EQ.flat.map(Float.init))
        bench.height = 0.96
        _ = bench.run(1200)
        equal(bench.run(8), (1300 * Bench.block..<1308 * Bench.block).map { Bench.tone($0, 440, 0.96) })
    }
    check("overload: whatever the equalizer adds, nothing gets over full scale, and quiet sound is as loud as the preset has it") {
        let bench = Bench(), gains = EQ.builtIn("rnb")!.gains, added = cookbook(gains, 64)
        ts_engine_set_limiter(bench.engine, true)
        ts_engine_set_eq(bench.engine, gains.map(Float.init))
        (bench.hertz, bench.height) = (64, 0.1)
        expect(abs(bench.gain() - added) < 0.12, "quiet")
        bench.height = 1
        let loud = bench.run(400)
        expect((loud.map(abs).max() ?? 9) <= 0.9661, "loud"); expect((loud.suffix(4000).map(abs).max() ?? 0) > 0.95, "and not quieter than it has to be")
        // Quiet again: for four seconds nothing moves, then it comes back so slowly that nobody notices.
        bench.height = 0.1
        let after = bench.gain(), level = after - added
        expect(level < -5 && level > -added - 0.2, "\(level) dB")
        _ = bench.run(200)
        expect(abs(bench.gain() - after) < 0.1, "it waits")
        _ = bench.run(560)
        let later = bench.gain() - after
        expect(later > 1.8 && later < 2.5, "half a decibel in a second: \(later)")
        _ = bench.run(2600)
        let last = bench.gain() - added
        expect(abs(last) < 0.12, "as before: \(last)")
    }
    check("from one preset to the next without a click") {
        let bench = Bench()
        var sound = Array(bench.run(200).suffix(4 * Bench.block))
        for id in ["pop", "loudness", "off", "spokenWord", "bassReducer", "off"] {
            ts_engine_set_eq(bench.engine, EQ.builtIn(id)!.gains.map(Float.init))
            sound += bench.run(20)
        }
        expect(steepest(sound) < steepestTone * 1.8, "\(steepest(sound)) against \(steepestTone)")
    }
}
