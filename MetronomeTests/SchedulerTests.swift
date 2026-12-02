import XCTest
@testable import Metronome

final class SchedulerTests: XCTestCase {
    private func ticks(_ config: SchedulerConfig, seconds: Double, chunk: Int = 512, sampleRate: Double = 48_000) -> [TickEvent] {
        var scheduler = TickScheduler(sampleRate: sampleRate, config: config)
        var events: [TickEvent] = []
        var remaining = Int(seconds * sampleRate)
        while remaining > 0 {
            let n = min(chunk, remaining)
            scheduler.advance(by: n) { events.append($0) }
            remaining -= n
        }
        return events
    }

    func testQuartersAt120() {
        let events = ticks(SchedulerConfig(bpm: 120), seconds: 2.1)
        XCTAssertEqual(events.map(\.frame), [0, 24_000, 48_000, 72_000, 96_000])
        XCTAssertEqual(events.map(\.beat), [0, 1, 2, 3, 0])
        XCTAssertEqual(events.map(\.bar), [0, 0, 0, 0, 1])
        XCTAssertEqual(events.first?.level, .accent)
    }

    func testTriplets() {
        var config = SchedulerConfig(bpm: 120)
        config.pulseOffsets = Subdivision.triplets.pulseOffsets(swing: 0.66)
        let events = ticks(config, seconds: 0.6)
        XCTAssertEqual(events.map(\.frame), [0, 8_000, 16_000, 24_000])
        XCTAssertEqual(events.map(\.pulse), [0, 1, 2, 0])
    }

    func testSwing() {
        var config = SchedulerConfig(bpm: 60)
        config.pulseOffsets = Subdivision.swing.pulseOffsets(swing: 0.75)
        let events = ticks(config, seconds: 1.1)
        XCTAssertEqual(events.map(\.frame), [0, 36_000, 48_000])
    }

    func testChunkSizeDoesNotChangeTiming() {
        var config = SchedulerConfig(bpm: 137)
        config.pulseOffsets = Subdivision.quintuplets.pulseOffsets(swing: 0.66)
        XCTAssertEqual(ticks(config, seconds: 5, chunk: 1), ticks(config, seconds: 5, chunk: 4_096))
    }

    func testTempoRamp() {
        var config = SchedulerConfig(bpm: 120)
        config.rampEnabled = true
        config.rampStep = 10
        config.rampEveryBars = 1
        config.rampTarget = 140
        let downbeats = ticks(config, seconds: 10).filter { $0.beat == 0 }
        XCTAssertEqual(Array(downbeats.prefix(4).map(\.bpm)), [120, 130, 140, 140])
        // Bar 1 at 120 BPM is 2 s long, bar 2 at 130 BPM is 4 * 60/130 s long.
        XCTAssertEqual(downbeats[1].frame, 96_000)
        XCTAssertEqual(downbeats[2].frame, 96_000 + Int64((4 * 60.0 / 130 * 48_000).rounded(.up)))
    }

    func testGapTrainer() {
        var config = SchedulerConfig(bpm: 240)
        config.gapEnabled = true
        config.gapPlayBars = 1
        config.gapMuteBars = 1
        let downbeats = ticks(config, seconds: 3.1).filter { $0.beat == 0 }
        XCTAssertEqual(downbeats.map(\.isSilent), [false, true, false, true])
    }

    func testTempoChangeAppliesAtNextBeat() {
        var scheduler = TickScheduler(sampleRate: 1_000, config: SchedulerConfig(bpm: 60))
        var events: [TickEvent] = []
        scheduler.advance(by: 500) { events.append($0) }
        scheduler.config.bpm = 120
        scheduler.advance(by: 2_000) { events.append($0) }
        XCTAssertEqual(events.map(\.frame), [0, 1_000, 1_500, 2_000])
    }

    func testSixEightPlaysTwoBeatsInTriplets() {
        // 6/8 at ♩. = 60, like a Korg set to 2 beats with triplets: a bar lasts 2 s, six evenly spaced eighths.
        var settings = MetronomeSettings()
        settings.setTimeSignature(TimeSignature(beats: 6, unit: 8))
        settings.bpm = 60
        let events = ticks(settings.schedulerConfig, seconds: 2.1)
        XCTAssertEqual(events.map(\.frame), [0, 16_000, 32_000, 48_000, 64_000, 80_000, 96_000])
        XCTAssertEqual(events.map(\.beat), [0, 0, 0, 1, 1, 1, 0])
        XCTAssertEqual(events.map(\.pulse), [0, 1, 2, 0, 1, 2, 0])
    }
}

final class ModelTests: XCTestCase {
    func testTapTempo() {
        var tap = TapTempo()
        XCTAssertNil(tap.tap(at: 10))
        XCTAssertEqual(tap.tap(at: 10.5)!, 120, accuracy: 0.001)
        XCTAssertEqual(tap.tap(at: 11.0)!, 120, accuracy: 0.001)
        // Long pause restarts the measurement.
        XCTAssertNil(tap.tap(at: 20))
        XCTAssertEqual(tap.tap(at: 21)!, 60, accuracy: 0.001)
    }

    func testSetBeatsKeepsAccents() {
        var settings = MetronomeSettings()
        settings.accents[2] = .mute
        settings.setBeats(6)
        XCTAssertEqual(settings.accents, [.accent, .normal, .mute, .normal, .normal, .normal])
        settings.setBeats(3)
        XCTAssertEqual(settings.accents, [.accent, .normal, .mute])
    }

    func testCompoundMeterDefaults() {
        XCTAssertEqual(TimeSignature(beats: 6, unit: 8).defaultAccents, [.accent, .soft, .soft, .normal, .soft, .soft])
        XCTAssertEqual(TimeSignature(beats: 7, unit: 8).defaultAccents, [.accent, .soft, .normal, .soft, .normal, .soft, .soft])
        XCTAssertEqual(TimeSignature(beats: 3, unit: 4).defaultAccents, [.accent, .normal, .normal])
    }

    func testDefaultTempoUnits() {
        XCTAssertEqual(TimeSignature(beats: 4, unit: 4).defaultTempoUnit, .quarter)
        XCTAssertEqual(TimeSignature(beats: 6, unit: 8).defaultTempoUnit, .dottedQuarter)
        XCTAssertEqual(TimeSignature(beats: 12, unit: 8).defaultTempoUnit, .dottedQuarter)
        XCTAssertEqual(TimeSignature(beats: 3, unit: 8).defaultTempoUnit, .eighth)
        XCTAssertEqual(TimeSignature(beats: 7, unit: 8).defaultTempoUnit, .eighth)
        XCTAssertEqual(TimeSignature(beats: 2, unit: 2).defaultTempoUnit, .half)
        XCTAssertEqual(TimeSignature(beats: 6, unit: 4).defaultTempoUnit, .dottedHalf)
    }

    func testCompoundMetersAreBeatsWithTriplets() {
        var settings = MetronomeSettings()
        settings.setTimeSignature(TimeSignature(beats: 6, unit: 8))
        XCTAssertEqual(settings.blockCount, 2)
        XCTAssertEqual(settings.subdivision, .triplets)
        XCTAssertEqual(settings.accents, [.accent, .normal])
        settings.setTimeSignature(TimeSignature(beats: 12, unit: 8))
        XCTAssertEqual(settings.blockCount, 4)
        XCTAssertEqual(settings.subdivision, .triplets)
        // Back to a simple meter: no more triplets.
        settings.setTimeSignature(TimeSignature(beats: 4, unit: 4))
        XCTAssertEqual(settings.blockCount, 4)
        XCTAssertEqual(settings.subdivision, .quarter)
    }

    func testSimpleMeterKeepsTheChosenSubdivision() {
        var settings = MetronomeSettings()
        settings.subdivision = .sixteenths
        settings.setTimeSignature(TimeSignature(beats: 3, unit: 4))
        XCTAssertEqual(settings.subdivision, .sixteenths)
    }

    func testEighthMetersCountEveryEighth() {
        var settings = MetronomeSettings()
        settings.setTimeSignature(TimeSignature(beats: 7, unit: 8))
        XCTAssertEqual(settings.blockCount, 7)
        XCTAssertEqual(settings.subdivision, .quarter)
        XCTAssertEqual(settings.accents, TimeSignature(beats: 7, unit: 8).defaultAccents)
        XCTAssertEqual(TimeSignature(beats: 7, unit: 8).tempoUnitChoices, [.eighth])
    }

    func testCountingSixEightInEighthsShowsSixBeats() {
        var settings = MetronomeSettings()
        settings.setTimeSignature(TimeSignature(beats: 6, unit: 8))
        settings.bpm = 80
        settings.setTempoUnit(.eighth)
        XCTAssertEqual(settings.bpm, 240)
        XCTAssertEqual(settings.blockCount, 6)
        XCTAssertEqual(settings.subdivision, .quarter)
        XCTAssertEqual(settings.accents, [.accent, .soft, .soft, .normal, .soft, .soft])
        XCTAssertEqual(settings.beatTempo(settings.bpm), 80)
        settings.setTempoUnit(.dottedQuarter)
        XCTAssertEqual(settings.bpm, 80)
        XCTAssertEqual(settings.blockCount, 2)
        XCTAssertEqual(settings.subdivision, .triplets)
    }

    func testBeatStepperAddsWholeBeats() {
        var settings = MetronomeSettings()
        settings.setTimeSignature(TimeSignature(beats: 6, unit: 8))
        settings.setBeats(3)
        XCTAssertEqual(settings.timeSignature, TimeSignature(beats: 9, unit: 8))
        XCTAssertEqual(settings.accents.count, 3)
        settings.setTimeSignature(TimeSignature(beats: 4, unit: 4))
        settings.setBeats(5)
        XCTAssertEqual(settings.timeSignature, TimeSignature(beats: 5, unit: 4))
    }

    func testQuarterNoteTempoConversion() {
        var settings = MetronomeSettings()
        settings.setTimeSignature(TimeSignature(beats: 6, unit: 8))
        settings.setQuarterNoteTempo(120)
        XCTAssertEqual(settings.bpm, 80)
        XCTAssertEqual(settings.quarterNoteTempo, 120, accuracy: 1e-9)
    }

    func testOldSixEightSettingsGetOneAccentPerBeat() throws {
        // Saved before beats followed the felt pulse: six accents, no tempo unit.
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(MetronomeSettings())) as! [String: Any]
        old.removeValue(forKey: "tempoUnitChoice")
        old["beatsPerBar"] = 6
        old["beatUnit"] = 8
        old["accents"] = [3, 1, 1, 2, 1, 1]
        let settings = try JSONDecoder().decode(MetronomeSettings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(settings.tempoUnit, .dottedQuarter)
        XCTAssertEqual(settings.accents, [.accent, .normal])
        XCTAssertEqual(settings.subdivision, .triplets)
    }

    func testTempoMarking() {
        XCTAssertEqual(Tempo.marking(for: 120), "Allegro")
        XCTAssertEqual(Tempo.marking(for: 60), "Larghetto")
        XCTAssertEqual(Tempo.clamp(1_000), 400)
    }
}
