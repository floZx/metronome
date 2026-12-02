import Foundation

struct TrainerSettings: Codable, Equatable, Sendable {
    var rampEnabled = false
    var rampStep: Double = 5
    var rampEveryBars = 4
    var rampTarget: Double = 160

    var gapEnabled = false
    var gapPlayBars = 3
    var gapMuteBars = 1
}

/// Everything that defines what the metronome plays. Saved in presets.
///
/// As on a Korg: the blocks are the beats the musician counts, the tempo counts them, and the subdivision divides
/// each one. The time signature is the written meter: a 6/8 is two beats in dotted quarters, divided in three.
struct MetronomeSettings: Codable, Equatable, Sendable {
    var bpm: Double = 120
    /// Written meter (6 and 8 for 6/8); the beats played follow from it and from `tempoUnit` (`blockCount`).
    var beatsPerBar = 4
    var beatUnit = 4
    /// The note a beat lasts, when chosen by hand; `nil` follows the meter (`TimeSignature.defaultTempoUnit`).
    var tempoUnitChoice: TempoUnit?
    /// One per beat played (`blockCount`).
    var accents: [AccentLevel] = [.accent, .normal, .normal, .normal]
    var subdivision: Subdivision = .quarter
    var swing: Double = 0.66
    var sound: SoundKit = .click
    var subdivisionVolume: Double = 0.6
    var trainer = TrainerSettings()

    var timeSignature: TimeSignature { TimeSignature(beats: beatsPerBar, unit: beatUnit) }

    /// The note a beat lasts, the one the tempo counts: ♩. in 6/8, so « 80 » there means 80 dotted quarters a minute.
    var tempoUnit: TempoUnit { tempoUnitChoice ?? timeSignature.defaultTempoUnit }

    /// Beats played per bar: 2 in 6/8 (♩.), 6 in 6/8 counted in eighths, 4 in 4/4.
    var blockCount: Int { timeSignature.beatCount(in: tempoUnit) ?? beatsPerBar }

    /// Written units in one beat: 3 eighths per dotted quarter in 6/8, 1 quarter per beat in 4/4.
    private var unitsPerBlock: Int { max(1, beatsPerBar / max(blockCount, 1)) }

    /// Accents for the beats played: the meter's groupings when every written unit is a beat (5/8, 7/8, 6/8 in
    /// eighths), else the downbeat alone.
    var defaultAccents: [AccentLevel] {
        if blockCount == beatsPerBar { return timeSignature.defaultAccents }
        return [.accent] + Array(repeating: .normal, count: max(blockCount - 1, 0))
    }

    /// Tempo of the meter's felt beat (♩. in 6/8), for its Italian marking: ♪ = 240 in 6/8 is an Andante.
    func beatTempo(_ bpm: Double) -> Double { bpm * tempoUnit.quarters / timeSignature.defaultTempoUnit.quarters }

    /// The same tempo counted in quarter notes, as scores (MusicXML, Guitar Pro) give it.
    var quarterNoteTempo: Double { bpm * tempoUnit.quarters }

    mutating func setQuarterNoteTempo(_ quarters: Double) {
        bpm = Tempo.clamp((quarters / tempoUnit.quarters).rounded())
    }

    /// Counts the beats in another note, keeping the speed and the written units heard: 6/8 at ♩. = 80 in triplets
    /// becomes six beats at ♪ = 240.
    mutating func setTempoUnit(_ unit: TempoUnit) {
        guard unit != tempoUnit, timeSignature.beatCount(in: unit) != nil else { return }
        bpm = Tempo.clamp((bpm * tempoUnit.quarters / unit.quarters).rounded())
        tempoUnitChoice = unit == timeSignature.defaultTempoUnit ? nil : unit
        subdivision = Subdivision(evenPulses: unitsPerBlock) ?? subdivision
        accents = defaultAccents
    }

    /// Changes the meter. The tempo number is kept and counts the new meter's beat (♩ in 4/4, ♩. in 6/8). A compound
    /// meter brings its triplets; going back to a simple meter drops them, any other subdivision stays.
    mutating func setTimeSignature(_ signature: TimeSignature) {
        let wasDivided = unitsPerBlock > 1
        beatsPerBar = signature.beats
        beatUnit = signature.unit
        tempoUnitChoice = nil
        if unitsPerBlock > 1 || wasDivided { subdivision = Subdivision(evenPulses: unitsPerBlock) ?? subdivision }
        accents = defaultAccents
    }

    /// Changes the number of beats, keeping the accents already set: 6/8 with 3 beats becomes 9/8.
    mutating func setBeats(_ count: Int) {
        let count = min(max(count, 1), 16)
        beatsPerBar = count * unitsPerBlock
        if accents.count > count {
            accents.removeLast(accents.count - count)
        } else {
            accents.append(contentsOf: Array(repeating: .normal, count: count - accents.count))
        }
        if accents.count == 1 { accents[0] = .accent }
    }

    var schedulerConfig: SchedulerConfig {
        SchedulerConfig(
            bpm: bpm,
            accents: accents,
            pulseOffsets: subdivision.pulseOffsets(swing: swing),
            subdivisionGain: Float(subdivisionVolume),
            rampEnabled: trainer.rampEnabled,
            rampStep: trainer.rampStep,
            rampEveryBars: trainer.rampEveryBars,
            rampTarget: trainer.rampTarget,
            gapEnabled: trainer.gapEnabled,
            gapPlayBars: trainer.gapPlayBars,
            gapMuteBars: trainer.gapMuteBars
        )
    }

    var summary: String {
        "\(tempoUnit.glyph) = \(Int(bpm.rounded())) · \(timeSignature.label) · \(subdivision.label) · \(sound.label)"
    }
}

extension MetronomeSettings {
    /// Reads saved settings, missing keys taking their default. Settings saved when every written unit was a beat
    /// (six accents in 6/8) get one accent per beat played and the subdivision that keeps the written units heard.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MetronomeSettings()
        self.init()
        bpm = try c.decodeIfPresent(Double.self, forKey: .bpm) ?? d.bpm
        beatsPerBar = try c.decodeIfPresent(Int.self, forKey: .beatsPerBar) ?? d.beatsPerBar
        beatUnit = try c.decodeIfPresent(Int.self, forKey: .beatUnit) ?? d.beatUnit
        tempoUnitChoice = try c.decodeIfPresent(TempoUnit.self, forKey: .tempoUnitChoice)
        accents = try c.decodeIfPresent([AccentLevel].self, forKey: .accents) ?? d.accents
        subdivision = try c.decodeIfPresent(Subdivision.self, forKey: .subdivision) ?? d.subdivision
        swing = try c.decodeIfPresent(Double.self, forKey: .swing) ?? d.swing
        sound = try c.decodeIfPresent(SoundKit.self, forKey: .sound) ?? d.sound
        subdivisionVolume = try c.decodeIfPresent(Double.self, forKey: .subdivisionVolume) ?? d.subdivisionVolume
        trainer = try c.decodeIfPresent(TrainerSettings.self, forKey: .trainer) ?? d.trainer
        if timeSignature.beatCount(in: tempoUnit) == nil { tempoUnitChoice = nil }
        if accents.count != blockCount {
            accents = defaultAccents
            subdivision = Subdivision(evenPulses: unitsPerBlock) ?? subdivision
        }
    }
}

struct Preset: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var settings: MetronomeSettings
}

enum ThemeColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case amber, coral, rose, violet, sky, mint

    var id: String { rawValue }
}

/// App-wide preferences, not stored in presets.
struct AppPreferences: Codable, Equatable, Sendable {
    var theme: ThemeColor = .amber
    var masterVolume: Double = 0.9
    var flashOnDownbeat = false
    var haptics = true
    var showPulseDots = true
    var timerMinutes = 0
}

/// Averages the last few taps to estimate a tempo.
struct TapTempo {
    private(set) var taps: [TimeInterval] = []
    var maxTaps = 6
    var resetInterval: TimeInterval = 2

    /// Registers a tap and returns the estimated BPM once two taps are known.
    mutating func tap(at time: TimeInterval) -> Double? {
        if let last = taps.last, time - last > resetInterval || time <= last {
            taps.removeAll()
        }
        taps.append(time)
        if taps.count > maxTaps { taps.removeFirst(taps.count - maxTaps) }
        guard taps.count >= 2, let first = taps.first, let last = taps.last else { return nil }
        let interval = (last - first) / Double(taps.count - 1)
        guard interval > 0 else { return nil }
        return Tempo.clamp(60 / interval)
    }
}
