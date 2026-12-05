import AppKit

enum ChimeTone: String, CaseIterable, Identifiable {
    case softDrop, tubeDrop

    var id: Self { self }

    var title: String {
        switch self {
        case .softDrop: return "轻水滴"
        case .tubeDrop: return "空灵水滴"
        }
    }

    static func volume(for selection: Double?) -> Double {
        guard let selection, selection.isFinite else { return 0.65 }
        return min(1, max(0, selection))
    }

    init(storedName: String?) {
        self = storedName.flatMap(ChimeTone.init(rawValue:)) ?? .softDrop
    }
}

enum Chimes {
    private static var playing: NSSound?

    static func stop() {
        playing?.stop()
        playing = nil
    }

    static func play(_ name: String?, volume: Double? = nil) {
        let tone = ChimeTone(storedName: name)
        stop()
        let level = ChimeTone.volume(for: volume)
        guard level > 0, let url = Bundle.main.url(forResource: "chime-" + tone.rawValue, withExtension: "wav"),
              let sound = NSSound(contentsOf: url, byReference: false) else { return }
        sound.volume = Float(level)
        playing = sound
        sound.play()
    }
}
