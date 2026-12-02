import Foundation

/// Accent level of a single beat in the bar.
enum AccentLevel: Int, Codable, CaseIterable, Sendable {
    case mute = 0, soft, normal, accent

    /// Order used when the user taps a beat: accent → normal → soft → mute → accent.
    var next: AccentLevel {
        switch self {
        case .accent: .normal
        case .normal: .soft
        case .soft: .mute
        case .mute: .accent
        }
    }

    var gain: Float {
        switch self {
        case .mute: 0
        case .soft: 0.38
        case .normal: 0.72
        case .accent: 1
        }
    }

    var heightFraction: CGFloat {
        switch self {
        case .mute: 0.14
        case .soft: 0.4
        case .normal: 0.68
        case .accent: 1
        }
    }

    var label: String {
        switch self {
        case .mute: "Muet"
        case .soft: "Faible"
        case .normal: "Normal"
        case .accent: "Accent"
        }
    }
}

/// How each beat is divided.
enum Subdivision: String, Codable, CaseIterable, Identifiable, Sendable {
    case quarter, eighths, triplets, sixteenths, swing, gallop, reverseGallop, quintuplets, sextuplets

    var id: String { rawValue }

    /// Position of each pulse inside the beat, as a fraction of the beat (first is always 0).
    func pulseOffsets(swing: Double) -> [Double] {
        switch self {
        case .quarter: [0]
        case .eighths: [0, 0.5]
        case .triplets: [0, 1.0 / 3, 2.0 / 3]
        case .sixteenths: [0, 0.25, 0.5, 0.75]
        case .swing: [0, min(max(swing, 0.5), 0.8)]
        case .gallop: [0, 0.5, 0.75]
        case .reverseGallop: [0, 0.25, 0.5]
        case .quintuplets: (0..<5).map { Double($0) / 5 }
        case .sextuplets: (0..<6).map { Double($0) / 6 }
        }
    }

    /// The beat divided evenly in `count`: triplets for 3.
    init?(evenPulses count: Int) {
        switch count {
        case 1: self = .quarter
        case 2: self = .eighths
        case 3: self = .triplets
        case 4: self = .sixteenths
        case 5: self = .quintuplets
        case 6: self = .sextuplets
        default: return nil
        }
    }

    var glyph: String {
        switch self {
        case .quarter: "♩"
        case .eighths: "♫"
        case .triplets: "³"
        case .sixteenths: "♬"
        case .swing: "♪♪"
        case .gallop: "♪♬"
        case .reverseGallop: "♬♪"
        case .quintuplets: "⁵"
        case .sextuplets: "⁶"
        }
    }

    var label: String {
        switch self {
        case .quarter: "Aucune"
        case .eighths: "En 2"
        case .triplets: "En 3"
        case .sixteenths: "En 4"
        case .swing: "Swing"
        case .gallop: "Galop"
        case .reverseGallop: "Galop inv."
        case .quintuplets: "En 5"
        case .sextuplets: "En 6"
        }
    }
}

/// Synthesised sound kits.
enum SoundKit: String, Codable, CaseIterable, Identifiable, Sendable {
    case click, woodblock, clave, beep, cowbell, hihat, drums

    var id: String { rawValue }

    var label: String {
        switch self {
        case .click: "Clic"
        case .woodblock: "Wood-block"
        case .clave: "Claves"
        case .beep: "Bip"
        case .cowbell: "Cloche"
        case .hihat: "Charleston"
        case .drums: "Batterie"
        }
    }

    var symbol: String {
        switch self {
        case .click: "metronome.fill"
        case .woodblock: "rectangle.fill"
        case .clave: "line.diagonal"
        case .beep: "waveform"
        case .cowbell: "bell.fill"
        case .hihat: "circle.hexagongrid.fill"
        case .drums: "music.note"
        }
    }
}

struct TimeSignature: Hashable, Sendable {
    var beats: Int
    var unit: Int

    static let common: [TimeSignature] = [
        .init(beats: 2, unit: 4), .init(beats: 3, unit: 4), .init(beats: 4, unit: 4), .init(beats: 5, unit: 4),
        .init(beats: 6, unit: 8), .init(beats: 7, unit: 8), .init(beats: 9, unit: 8), .init(beats: 12, unit: 8),
    ]

    static let units = [2, 4, 8, 16]

    var label: String { "\(beats)/\(unit)" }

    /// The note the tempo counts. Compound meters (6/8, 9/8, 12/8, 6/4…) are felt in dotted notes, three of the
    /// written unit to the beat; the others count their written unit (♪ in 3/8 or 7/8, ♩ in 4/4).
    var defaultTempoUnit: TempoUnit {
        let plain = 4 / Double(unit)
        let isCompound = beats > 3 && beats % 3 == 0
        return TempoUnit(quarters: isCompound ? plain * 3 : plain) ?? TempoUnit(quarters: plain) ?? .quarter
    }

    /// Length of the bar in quarter notes (3 in 6/8).
    var quarters: Double { Double(beats) * 4 / Double(max(unit, 1)) }

    /// Beats in a bar when each lasts `tempoUnit`: 2 for 6/8 in ♩., `nil` when they don't fill it (7/8 in ♩).
    func beatCount(in tempoUnit: TempoUnit) -> Int? {
        let count = quarters / tempoUnit.quarters
        guard count >= 1, abs(count - count.rounded()) < 1e-9 else { return nil }
        // A beat must hold a whole number of written units (no ♩. beat in 3/4).
        let units = tempoUnit.quarters / (4 / Double(max(unit, 1)))
        guard abs(units - units.rounded()) < 1e-9 else { return nil }
        return Int(count.rounded())
    }

    /// Notes a beat can last in this meter, the default first: ♩. or ♪ in 6/8, ♪ alone in 7/8.
    var tempoUnitChoices: [TempoUnit] {
        let plain = 4 / Double(unit)
        var choices = [defaultTempoUnit]
        for quarters in [plain, plain * 2, plain * 3] {
            if let choice = TempoUnit(quarters: quarters), !choices.contains(choice), beatCount(in: choice) != nil {
                choices.append(choice)
            }
        }
        return choices
    }

    /// Musically sensible default accents: downbeat accented, and in compound / odd
    /// eighth-note meters the group starts are normal and the others soft.
    var defaultAccents: [AccentLevel] {
        guard beats > 0 else { return [] }
        var accents = [AccentLevel](repeating: .normal, count: beats)
        var groupStarts: Set<Int>?
        if unit >= 8 {
            switch beats {
            case 5: groupStarts = [0, 3]           // 3+2
            case 7: groupStarts = [0, 2, 4]        // 2+2+3
            case let n where n % 3 == 0 && n > 3: groupStarts = Set(stride(from: 0, to: n, by: 3))
            default: break
            }
        }
        if let groupStarts {
            for i in 0..<beats where !groupStarts.contains(i) { accents[i] = .soft }
        }
        accents[0] = .accent
        return accents
    }
}

/// The note value a tempo counts, as in « ♩. = 80 ».
enum TempoUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case sixteenth, eighth, dottedEighth, quarter, dottedQuarter, half, dottedHalf

    var id: String { rawValue }

    /// Length in quarter notes.
    var quarters: Double {
        switch self {
        case .sixteenth: 0.25
        case .eighth: 0.5
        case .dottedEighth: 0.75
        case .quarter: 1
        case .dottedQuarter: 1.5
        case .half: 2
        case .dottedHalf: 3
        }
    }

    init?(quarters: Double) {
        guard let unit = Self.allCases.first(where: { abs($0.quarters - quarters) < 1e-9 }) else { return nil }
        self = unit
    }

    var glyph: String {
        switch self {
        case .sixteenth: "𝅘𝅥𝅯"
        case .eighth: "♪"
        case .dottedEighth: "♪."
        case .quarter: "♩"
        case .dottedQuarter: "♩."
        case .half: "𝅗𝅥"
        case .dottedHalf: "𝅗𝅥."
        }
    }

    var label: String {
        switch self {
        case .sixteenth: "Double croche"
        case .eighth: "Croche"
        case .dottedEighth: "Croche pointée"
        case .quarter: "Noire"
        case .dottedQuarter: "Noire pointée"
        case .half: "Blanche"
        case .dottedHalf: "Blanche pointée"
        }
    }
}

enum Tempo {
    static let range: ClosedRange<Double> = 20...400

    static func clamp(_ bpm: Double) -> Double { min(max(bpm, range.lowerBound), range.upperBound) }

    /// Traditional Italian tempo marking for a BPM value.
    static func marking(for bpm: Double) -> String {
        switch bpm {
        case ..<25: "Larghissimo"
        case ..<40: "Grave"
        case ..<55: "Largo"
        case ..<66: "Larghetto"
        case ..<76: "Adagio"
        case ..<92: "Andante"
        case ..<108: "Andantino"
        case ..<120: "Moderato"
        case ..<156: "Allegro"
        case ..<176: "Vivace"
        case ..<200: "Presto"
        default: "Prestissimo"
        }
    }
}
