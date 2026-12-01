/// A volume setting, used separately for sound effects and for music.
public enum AudioLevel: String, CaseIterable, Sendable {
    case off, soft, full
}

/// Every synthesized sound effect of the game (web/sounds.js).
public enum SoundEffect: Hashable, Sendable {
    /// Any button in the menus.
    case click
    /// The player taps a rope that can move.
    case activate
    /// A rope starts to slide.
    case slide
    /// A rope turns on a mirror; `turn` counts the turns of this move.
    case reflect(turn: Int)
    /// A rope bounces on a spring.
    case spring
    /// A rope leaves the board; `streak` counts the ropes cleared in a row.
    case pop(streak: Int)
    /// The ropes knotted: the level is lost.
    case bump
    /// A rope stops against another one.
    case thud
    /// The tapped rope cannot move.
    case blocked
    case undo
    case hint
    /// The level is solved with 0 to 3 stars (0 after an auto-solve).
    case win(stars: Int)
    case lose

    /// The same effect with its argument reduced to the variants that sound different,
    /// so equal clips share one cache entry.
    var canonical: SoundEffect {
        switch self {
        case .reflect(let turn): .reflect(turn: abs(turn) % 3)
        case .pop(let streak): .pop(streak: (max(1, streak) - 1) % 60 + 1)
        case .win(let stars): .win(stars: min(3, max(0, stars)))
        default: self
        }
    }

    /// Whether the effect is tuned to the music's current chord.
    var usesChord: Bool {
        switch self {
        case .reflect, .pop, .win: true
        default: false
        }
    }

    /// The minimum time between two plays of this effect (sounds.js GAPS).
    var minimumGap: Duration {
        let ms = switch self {
        case .click: 50
        case .activate: 25
        case .slide: 45
        case .reflect: 40
        case .spring: 80
        case .pop: 45
        case .bump: 110
        case .thud: 60
        case .blocked: 90
        case .undo: 80
        case .hint: 250
        case .win: 150
        case .lose: 1500
        }
        return .milliseconds(ms)
    }

    /// The rate-limiting group: all variants of an effect share one gap.
    var name: String { String(describing: self).prefix { $0 != "(" }.description }
}
