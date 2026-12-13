/// Settings → Appearance → Effects: how often the live backdrop draws (MAC-074, Windows WIN-129).
public enum LiveBackdropRate: String, Codable, CaseIterable, Sendable {
    case fps15
    case fps30
    case fps60
    /// Every refresh of the screen.
    case screen

    /// Frames a second; nil for the screen's own rate.
    public var framesPerSecond: Int? {
        switch self {
        case .fps15: 15
        case .fps30: 30
        case .fps60: 60
        case .screen: nil
        }
    }
}

/// Settings → Appearance → Effects: the song's text (and the cover) turned in perspective beside each other (MAC-074,
/// Windows WIN-130).
public enum LyricsPerspective: String, Codable, CaseIterable, Sendable {
    case off
    case text
    case textAndCover
}
