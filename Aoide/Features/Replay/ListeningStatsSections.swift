import Charts
import MeleteKit
import SwiftUI

/// The parts of Replay that Melete works out: a listening age, when music was
/// played, its genres, and the artists heard for the first time. Each is left out
/// when there's nothing to say.
struct ListeningStatsSections: View {
    let stats: ListeningStats
    let period: ReplayView.Period

    var body: some View {
        if let age = stats.age { listeningAge(age) }
        if stats.minutes > 0 {
            hours
            if spans.count > 1 { overTime }
        }
        if !genres.isEmpty { genreList }
        if showsNewArtists { newArtists }
    }

    // MARK: - Listening age

    private func listeningAge(_ age: ListeningStats.Age) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Listening Age".uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            Text(age.years.formatted())
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .foregroundStyle(.tint)
            Text("""
                The music you play most came out from \(String(age.from)) to \(String(age.to)). Someone who was 18 \
                then would be \(age.years) now.
                """)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !age.topSongs.isEmpty {
                Text(age.topSongs.map(\.name).formatted(.list(type: .and)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: Design.Radius.thumbnail + 4, style: .continuous))
        .accessibilityElement(children: .combine)
        .pageMargin()
    }

    // MARK: - When

    private var hours: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlainShelfHeader(title: "Time of Day")
            Chart(Array(stats.hours.enumerated()), id: \.offset) { hour, minutes in
                hourBar(hour, minutes)
            }
            .chartXScale(domain: -0.5...23.5)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18]) { value in
                    AxisValueLabel { if let hour = value.as(Int.self) { Text(Self.hourName(hour)) } }
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)
        }
        .pageMargin()
    }

    /// One hour's bar, by its edges: a width in proportion draws nothing on a scale
    /// of plain numbers.
    private func hourBar(_ hour: Int, _ minutes: Int) -> some ChartContent {
        let middle = Double(hour)
        return RectangleMark(
            xStart: .value("Hour", middle - 0.35), xEnd: .value("Hour", middle + 0.35),
            yStart: .value("Minutes", 0), yEnd: .value("Minutes", minutes)
        )
        .foregroundStyle(.tint)
        .cornerRadius(2)
        .accessibilityLabel(Self.hourName(hour))
        .accessibilityValue(Self.time(minutes))
    }

    /// Days for a month, months for longer.
    private var spans: [(start: Date, minutes: Int)] {
        let (named, format) = period == .month ? (stats.days, "yyyy-MM-dd") : (stats.months, "yyyy-MM")
        return named.compactMap { span in Self.date(span.name, format).map { ($0, span.minutes) } }
    }

    private var overTime: some View {
        let unit: Calendar.Component = period == .month ? .day : .month
        let style: Date.FormatStyle = period == .month
            ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).year(.twoDigits)
        return VStack(alignment: .leading, spacing: 8) {
            PlainShelfHeader(title: period == .month ? "Day by Day" : "Month by Month")
            Chart(spans, id: \.start) { span in
                BarMark(x: .value("When", span.start, unit: unit), y: .value("Minutes", span.minutes), width: .ratio(0.7))
                    .foregroundStyle(.tint)
                    .cornerRadius(2)
                    .accessibilityLabel(span.start.formatted(style))
                    .accessibilityValue(Self.time(span.minutes))
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: style) } }
            .chartYAxis(.hidden)
            .frame(height: 120)
        }
        .pageMargin()
    }

    // MARK: - What and who

    private var genres: [ListeningStats.Share] { stats.genres.filter { $0.minutes > 0 } }

    private var genreList: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlainShelfHeader(title: "Top Genres")
            ForEach(genres, id: \.name) { genre in
                HStack {
                    Text(genre.name).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(Self.time(genre.minutes))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .combine)
            }
        }
        .pageMargin()
    }

    /// Only when there was listening before the period: else every artist is new.
    private var showsNewArtists: Bool {
        guard period != .all, !stats.topNewArtists.isEmpty, let since = stats.since,
              let first = Self.date(since, "yyyy-MM-dd")
        else { return false }
        return first.timeIntervalSince1970 * 1000 < Double(period.from)
    }

    private var newArtists: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlainShelfHeader(title: "New to You", subtitle: "\(stats.newArtists) artist\(stats.newArtists == 1 ? "" : "s")")
            ForEach(stats.topNewArtists, id: \.artist.id) { new in
                NavigationLink {
                    ArtistDetailView(artist: new.artist)
                } label: {
                    HStack {
                        Text(new.artist.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(new.plays) play\(new.plays == 1 ? "" : "s")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .pageMargin()
    }
}

private extension ListeningStatsSections {
    /// "3 hr, 20 min".
    static func time(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// An hour of the day on the listener's kind of clock: "6 PM" or "18".
    static func hourName(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(.dateTime.hour())
    }

    static func date(_ day: String, _ format: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.date(from: day)
    }
}
