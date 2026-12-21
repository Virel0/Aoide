import MeleteKit
import SwiftUI

/// A name's reading in Latin letters and its English, in a quieter line under
/// it: "Ao no Sumika · Where Our Blue Is". Nothing for a name without one.
struct NameReadingText: View {
    let line: String?
    var font: Font = .caption

    init(_ reading: NameReading?, font: Font = .caption) {
        self.line = reading?.line
        self.font = font
    }

    init(line: String?, font: Font = .caption) {
        self.line = line
        self.font = font
    }

    var body: some View {
        if let line {
            Text(line)
                .font(font)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

extension MusicItem {
    /// The subtitle with its artist's reading beside it, for a row that shows
    /// the artist: "キタニタツヤ · Kitani Tatsuya".
    var subtitleWithReading: String {
        guard let reading = readings?.artist.line, !subtitle.isEmpty else { return subtitle }
        return "\(subtitle) · \(reading)"
    }
}
