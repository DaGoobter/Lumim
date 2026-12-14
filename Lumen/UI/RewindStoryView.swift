import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Huefin Rewind as a story: full-screen slides, one idea each, every slide with its own colour.
/// iPhone/iPad: tap the right side for next, left side for back, swipe down or × to close.
/// Apple TV: left/right on the remote (or click/Play) to move, Menu to close.
struct RewindStoryView: View {
    let client: JellyfinClient?
    var onClose: () -> Void
    @State private var data: RewindData
    @State private var index = 0
    @State private var busy = false

    init(data: RewindData, client: JellyfinClient?, onClose: @escaping () -> Void) {
        _data = State(initialValue: data)
        self.client = client
        self.onClose = onClose
    }

    #if os(tvOS)
    static let big: CGFloat = 120, mid: CGFloat = 64, pad: CGFloat = 120, topInset: CGFloat = 110, maxWidth: CGFloat = 1500
    @FocusState private var focused: Bool
    #else
    static let big: CGFloat = 64, mid: CGFloat = 34, pad: CGFloat = 26, topInset: CGFloat = 76, maxWidth: CGFloat = 820
    #endif

    private var slides: [RewindSlide] { data.slides }
    private var slide: RewindSlide { slides[min(index, slides.count - 1)] }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                RewindGlow(hue: hue(slide), second: hue2(slide)).ignoresSafeArea()
                slideView(slide)
                    .id(slide)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94)), removal: .opacity))
                    .frame(maxWidth: Self.maxWidth, maxHeight: .infinity)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Self.pad)
                    .padding(.top, Self.topInset)
                    .padding(.bottom, Self.pad)
                    #if !os(tvOS)
                    .contentShape(Rectangle())
                    .onTapGesture { loc in loc.x < geo.size.width / 3 ? back() : next() }
                    .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                        if v.translation.height > 120 { onClose() }
                        else if v.translation.width < -60 { next() }
                        else if v.translation.width > 60 { back() }
                    })
                    #endif
                progress
            }
            .foregroundStyle(.white)
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: index)
        }
        .background(Theme.background.ignoresSafeArea())
        #if os(tvOS)
        .focusable()
        .focused($focused)
        .onAppear { focused = true }
        .onMoveCommand { d in
            switch d {
            case .left: back()
            case .right: next()
            default: break
            }
        }
        .onPlayPauseCommand { next() }
        .onTapGesture { next() }
        .onExitCommand { onClose() }
        #endif
        .statusBarHiddenIfAvailable()
    }

    private func next() { if index < slides.count - 1 { index += 1 } }
    private func back() { if index > 0 { index -= 1 } }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(slides.indices, id: \.self) { i in
                Capsule().fill(i <= index ? Color.white : Color.white.opacity(0.25)).frame(height: 4)
            }
            #if !os(tvOS)
            Button { onClose() } label: {
                Image(systemName: "xmark").font(.headline.weight(.bold)).padding(10).background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Close Rewind")
            #endif
        }
        .padding(.horizontal, Self.pad * 0.6)
        .padding(.top, 10)
    }

    // MARK: Colours

    private func hue(_ s: RewindSlide) -> Color {
        switch s {
        case .intro: Theme.red
        case .hours: Theme.orange
        case .months: Theme.yellow
        case .topShows: Theme.blue
        case .topMovies: Theme.violet
        case .genres: Theme.green
        case .bigDays: Theme.red
        case .littleThings: Theme.blue
        case .persona: Theme.violet
        case .together: Theme.green
        case .summary: Theme.orange
        }
    }

    private func hue2(_ s: RewindSlide) -> Color {
        switch s {
        case .intro: Theme.violet
        case .hours: Theme.red
        case .months: Theme.green
        case .topShows: Theme.violet
        case .topMovies: Theme.red
        case .genres: Theme.blue
        case .bigDays: Theme.orange
        case .littleThings: Theme.green
        case .persona: Theme.red
        case .together: Theme.yellow
        case .summary: Theme.violet
        }
    }

    // MARK: Slides

    @ViewBuilder private func slideView(_ s: RewindSlide) -> some View {
        switch s {
        case .intro: introSlide(data, s)
        case .hours: hoursSlide(data, s)
        case .months: monthsSlide(data, s)
        case .topShows: topShowsSlide(data, s)
        case .topMovies: topMoviesSlide(data, s)
        case .genres: genresSlide(data, s)
        case .bigDays: bigDaysSlide(data, s)
        case .littleThings: littleThingsSlide(data, s)
        case .persona: personaSlide(data, s)
        case .together: together(data, hue(.together))
        case .summary: summarySlide(data, s)
        }
    }

    @ViewBuilder private func introSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("Huefin Rewind").font(Theme.display(Self.mid * 0.6)).foregroundStyle(hue(s))
            Text("Your \(String(d.year))").font(Theme.display(Self.big * 1.2)).minimumScaleFactor(0.5)
            Text("A year of pressing play. Let's look back.").font(.sora(.title3))
            if let note = d.estimateNote {
                Text(note).font(.sora(.footnote)).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
            }
            Spacer()
            Text(hint).font(.sora(.footnote)).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func hoursSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("You watched").font(.sora(.title2))
            VStack(alignment: .leading, spacing: 0) {
                CountUp(target: d.hours, font: Theme.display(Self.big * 1.4)).foregroundStyle(hue(s))
                Text(d.hours == 1 ? "hour" : "hours").font(Theme.display(Self.mid))
            }
            Text("\(d.titles.formatted()) titles · \(d.movies.formatted()) movies · \(d.episodes.formatted()) episodes").font(.sora(.title3))
            if let p = d.percentile, p >= 10 {
                Text("That's more than \(p)% of the people on this server.").font(.sora(.title3).weight(.semibold))
                    .padding(.top, 6)
            } else if d.minutes >= 60 {
                Text(daysLine(d.minutes)).font(.sora(.title3)).padding(.top, 6)
            }
            if d.liveMinutes >= 60 {
                Text("Plus \(d.liveMinutes / 60) hours of Live TV.").font(.sora(.body)).foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func monthsSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)
            Text("Your year, month by month").font(.sora(.title3))
            if let m = d.busiestMonth {
                Text(RewindData.monthName(m)).font(Theme.display(Self.big)).foregroundStyle(hue(s)).minimumScaleFactor(0.5)
                Text(d.offline ? "was your busiest month: \(d.months[m]) titles." : "was your busiest month: \(d.months[m] / 60) hours.")
                    .font(.sora(.title3))
            }
            MonthBars(values: d.months, hue: hue(s), highlight: d.busiestMonth)
                .frame(height: Self.big * 3.6)
                .padding(.top, 12)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func topShowsSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            Text("Your #1 show").font(.sora(.title3))
            if let top = d.topShows.first {
                Artwork(client: client, id: top.id, type: "Backdrop")
                    .frame(maxWidth: .infinity).frame(height: Self.big * 2.4)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                Text(top.name).font(Theme.display(Self.mid)).minimumScaleFactor(0.5).lineLimit(2)
                Text("\(top.count) episode\(top.count == 1 ? "" : "s")\(top.minutes > 0 ? " · \(top.minutes / 60) hours" : "")")
                    .font(.sora(.headline)).foregroundStyle(hue(s))
            }
            ranked(d.topShows.dropFirst().map { ($0.name, "\($0.count) ep") }, start: 2, hue: hue(s))
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func topMoviesSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            Text("Your top movies").font(.sora(.title3))
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(d.topMovies.prefix(3).enumerated()), id: \.offset) { i, m in
                    VStack(alignment: .leading, spacing: 6) {
                        Artwork(client: client, id: m.id, type: "Primary")
                            .aspectRatio(2 / 3, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(alignment: .topLeading) {
                                Text("\(i + 1)").font(Theme.display(Self.mid * 0.7)).padding(8).shadow(radius: 6)
                            }
                        Text(m.name).font(.sora(.subheadline).weight(.semibold)).lineLimit(2)
                        if m.count > 1 { Text("Watched \(m.count)×").font(.sora(.caption)).foregroundStyle(hue(s)) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: Self.big * 9)
            ranked(d.topMovies.dropFirst(3).map { ($0.name, $0.count > 1 ? "\($0.count)×" : "") }, start: 4, hue: hue(s))
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func genresSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("You were mostly in the mood for").font(.sora(.title3))
            if let g = d.topGenres.first {
                Text(g.name).font(Theme.display(Self.big)).foregroundStyle(hue(s)).minimumScaleFactor(0.4).lineLimit(2)
            }
            GenreBars(genres: Array(d.topGenres.prefix(5)), hue: hue(s))
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func bigDaysSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            Spacer()
            if let b = d.binge {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Biggest binge").font(.sora(.headline)).foregroundStyle(hue(s))
                    Text("\(b.episodes) episodes of \(b.name)").font(Theme.display(Self.mid * 0.9)).minimumScaleFactor(0.5)
                    Text("in one day — \(pretty(b.date)).").font(.sora(.title3))
                }
            }
            if let day = d.busiestDay {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your biggest day").font(.sora(.headline)).foregroundStyle(hue2(s))
                    Text(pretty(day.date)).font(Theme.display(Self.mid * 0.9))
                    Text(day.minutes > 0 ? "\(hoursText(day.minutes)) of watching, \(day.titles) titles." : "\(day.titles) titles in one day.")
                        .font(.sora(.title3))
                }
            }
            if d.lateNightPercent >= 15 {
                Text("\(d.lateNightPercent)% of your plays started after 10 pm.").font(.sora(.title3).weight(.semibold))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func littleThingsSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            Spacer()
            if let f = d.first {
                fact("Where it started", f.name, f.date.map { "Your first watch of the year, \(pretty($0))." } ?? "Your first watch of the year.", hue(s))
            }
            if let dev = d.favoriteDevice {
                fact("Favourite screen", dev, "Where you spent most of your watching time.", hue2(s))
            }
            if d.rewatches > 0 {
                fact("On repeat", "\(d.rewatches) rewatch\(d.rewatches == 1 ? "" : "es")", "Titles you came back to more than once.", hue(s))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func personaSlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("Your watcher type").font(.sora(.title3))
            Text(d.persona.name).font(Theme.display(Self.big)).foregroundStyle(hue(s)).minimumScaleFactor(0.4).lineLimit(2)
            if !d.persona.blurb.isEmpty { Text(d.persona.blurb).font(.sora(.title3)) }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func summarySlide(_ d: RewindData, _ s: RewindSlide) -> some View {
        VStack(spacing: 18) {
            RewindSummaryCard(data: d)
                .frame(maxWidth: Self.big * 6.5)
                .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
            #if os(tvOS)
            Text("Open Huefin Rewind on your iPhone or iPad to share this card.").font(.sora(.headline)).foregroundStyle(.white.opacity(0.75))
            #else
            ShareSummaryButton(data: d)
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func together(_ d: RewindData, _ h: Color) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer(minLength: 0)
            Text("This server's year").font(.sora(.title3))
            Text("\(d.server.hours.formatted()) hours").font(Theme.display(Self.mid)).foregroundStyle(h)
            Text(serverLine(d)).font(.sora(.title3))
            if d.sharing {
                if let t = d.twin {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your watch twin").font(.sora(.headline)).foregroundStyle(hue2(.together))
                        Text(t.name).font(Theme.display(Self.mid * 0.9))
                        Text(twinLine(t)).font(.sora(.body))
                    }
                }
                if !d.awards.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Server awards").font(.sora(.headline)).foregroundStyle(hue2(.together))
                        ForEach(d.awards, id: \.self) { a in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Image(systemName: a.you ? "trophy.fill" : "trophy").foregroundStyle(a.you ? Theme.yellow : .white.opacity(0.7))
                                Text("\(a.title): ").font(.sora(.body).weight(.bold)) + Text(a.you ? "You! (\(a.detail))" : "\(a.name) (\(a.detail))").font(.sora(.body))
                            }
                        }
                    }
                } else {
                    Text("Awards show up once at least two people here share their Rewind.").font(.sora(.body)).foregroundStyle(.white.opacity(0.75))
                }
            } else {
                Text("Share your Rewind with the people on this server to find your watch twin and see who wins the server awards. Only people who share are named.")
                    .font(.sora(.body)).foregroundStyle(.white.opacity(0.85))
                #if os(tvOS)
                Text("Turn it on in Settings → Huefin Rewind.").font(.sora(.headline))
                #else
                Button {
                    Task { await toggleSharing(true) }
                } label: {
                    Text(busy ? "Sharing…" : "Share my Rewind").font(.sora(.headline)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 22).padding(.vertical, 12).background(h, in: Capsule())
                }
                .disabled(busy || client == nil)
                #endif
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func serverLine(_ d: RewindData) -> String {
        var line = "watched by \(d.server.people) people"
        if let show = d.server.topShow { line += ". The favourite show: \(show.name)" }
        if let movie = d.server.topMovie { line += "; the favourite movie: \(movie.name)" }
        return line + "."
    }

    private func twinLine(_ t: RewindData.Twin) -> String {
        var line = "You both watched " + t.titles.map(\.name).joined(separator: ", ")
        if t.shared > t.titles.count { line += " and \(t.shared - t.titles.count) more" }
        return line + "."
    }

    private func daysLine(_ minutes: Int) -> String {
        let days = max(1, minutes / 60 / 24)
        return "That's about \(days) full day\(days == 1 ? "" : "s") of screen time."
    }

    private func toggleSharing(_ on: Bool) async {
        guard let client else { return }
        busy = true
        if await client.setRewindSharing(on), let fresh = await client.rewindStory(year: data.year) {
            let at = slide
            data = fresh
            index = fresh.slides.firstIndex(of: at) ?? index
        }
        busy = false
    }

    // MARK: Bits

    private var hint: String {
        #if os(tvOS)
        "Press right on the remote to begin"
        #else
        "Tap to begin"
        #endif
    }

    @ViewBuilder private func ranked(_ rows: [(String, String)], start: Int, hue: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 12) {
                    Text("\(start + i)").font(Theme.display(Self.mid * 0.55)).foregroundStyle(hue).frame(width: Self.mid * 0.8, alignment: .leading)
                    Text(row.0).font(.sora(.headline)).lineLimit(1)
                    Spacer()
                    Text(row.1).font(.sora(.subheadline)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }

    private func fact(_ label: String, _ big: String, _ small: String, _ hue: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.sora(.headline)).foregroundStyle(hue)
            Text(big).font(Theme.display(Self.mid * 0.8)).lineLimit(2).minimumScaleFactor(0.5)
            Text(small).font(.sora(.body)).foregroundStyle(.white.opacity(0.8))
        }
    }

    private func pretty(_ s: String) -> String {
        RewindData.day(s).map { $0.formatted(.dateTime.weekday(.wide).month(.wide).day()) } ?? s
    }

    private func hoursText(_ minutes: Int) -> String {
        minutes >= 120 ? "\(minutes / 60) hours" : minutes >= 60 ? "1 hour \(minutes - 60) min" : "\(minutes) minutes"
    }
}

// MARK: - Pieces

/// Soft colour light on black: the Huefin look.
private struct RewindGlow: View {
    let hue: Color, second: Color
    var body: some View {
        ZStack {
            Theme.background
            RadialGradient(colors: [hue.opacity(0.85), .clear], center: .topTrailing, startRadius: 10, endRadius: 700)
            RadialGradient(colors: [second.opacity(0.55), .clear], center: .bottomLeading, startRadius: 10, endRadius: 650)
        }
        .animation(.easeInOut(duration: 0.6), value: hue)
    }
}

/// A big number that counts up when the slide appears.
private struct CountUp: View {
    let target: Int
    let font: Font
    @State private var value = 0
    var body: some View {
        Text(value.formatted())
            .font(font)
            .contentTransition(.numericText())
            .minimumScaleFactor(0.4)
            .onAppear {
                value = 0
                withAnimation(.easeOut(duration: 1.2)) { value = target }
            }
    }
}

private struct MonthBars: View {
    let values: [Int], hue: Color, highlight: Int?
    @State private var grown = false
    var body: some View {
        let top = max(1, values.max() ?? 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(values.indices, id: \.self) { i in
                VStack(spacing: 6) {
                    GeometryReader { g in
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 6)
                                .fill(i == highlight ? hue : Color.white.opacity(0.35))
                                .frame(height: grown ? max(4, g.size.height * CGFloat(values[i]) / CGFloat(top)) : 4)
                        }
                    }
                    Text(String(Calendar.current.veryShortMonthSymbols[i])).font(.sora(.caption)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 0.75).delay(0.15)) { grown = true } }
    }
}

private struct GenreBars: View {
    let genres: [RewindData.Genre], hue: Color
    @State private var grown = false
    var body: some View {
        let top = max(1, genres.first?.count ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(genres.enumerated()), id: \.offset) { i, g in
                VStack(alignment: .leading, spacing: 4) {
                    Text(g.name).font(.sora(.subheadline).weight(.semibold))
                    GeometryReader { geo in
                        Capsule().fill(i == 0 ? hue : Color.white.opacity(0.4))
                            .frame(width: grown ? max(8, geo.size.width * CGFloat(g.count) / CGFloat(top)) : 8)
                    }
                    .frame(height: 10)
                }
            }
        }
        .onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 0.8).delay(0.1)) { grown = true } }
    }
}

/// Artwork from the server, or a soft placeholder when the title is gone.
private struct Artwork: View {
    let client: JellyfinClient?
    let id: String
    let type: String
    var body: some View {
        if let client, !id.isEmpty {
            AsyncImage(url: client.imageURL(id, type: type, maxWidth: type == "Backdrop" ? 1280 : 500)) { phase in
                if let img = phase.image { img.resizable().aspectRatio(contentMode: .fill) } else { placeholder }
            }
        } else {
            placeholder
        }
    }
    private var placeholder: some View {
        Rectangle().fill(Color.white.opacity(0.08)).overlay(Image(systemName: "sparkles.tv").font(.largeTitle).foregroundStyle(.white.opacity(0.4)))
    }
}

/// The one card that sums the year up, made to be saved or sent (text only, so it renders without the network).
struct RewindSummaryCard: View {
    let data: RewindData
    var body: some View {
        // Spread over the whole card (no empty bottom half), sized to read well when shared as a picture.
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Huefin Rewind").font(.system(size: 18, weight: .heavy, design: .rounded))
                Spacer()
                Text(String(data.year)).font(.system(size: 18, weight: .heavy, design: .rounded))
            }
            Spacer(minLength: 10)
            Text(data.persona.name).font(.system(size: 36, weight: .black, design: .rounded)).foregroundStyle(Theme.yellow)
                .minimumScaleFactor(0.5).lineLimit(2)
            if !data.persona.blurb.isEmpty {
                Text(data.persona.blurb).font(.system(size: 14, weight: .semibold, design: .rounded)).opacity(0.85).lineLimit(3).padding(.top, 4)
            }
            Spacer(minLength: 10)
            HStack(spacing: 18) {
                stat(data.hours.formatted(), "hours")
                stat(data.movies.formatted(), "movies")
                stat(data.episodes.formatted(), "episodes")
            }
            Spacer(minLength: 10)
            if !data.topShows.isEmpty {
                section("Top shows", data.topShows.prefix(5).map(\.name), Theme.blue)
                Spacer(minLength: 10)
            }
            if !data.topMovies.isEmpty {
                section("Top movies", data.topMovies.prefix(3).map(\.name), Theme.red)
                Spacer(minLength: 10)
            }
            HStack(alignment: .firstTextBaseline) {
                if let g = data.topGenres.first?.name {
                    Text("Top genre: \(g)").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Theme.green)
                }
                Spacer(minLength: 8)
                Text("Made with Huefin").font(.system(size: 12, weight: .bold, design: .rounded)).opacity(0.6)
            }
        }
        .foregroundStyle(.white)
        .padding(26)
        .aspectRatio(9 / 16, contentMode: .fit)
        .background {
            ZStack {
                Theme.background
                RadialGradient(colors: [Theme.violet.opacity(0.9), .clear], center: .topTrailing, startRadius: 5, endRadius: 420)
                RadialGradient(colors: [Theme.red.opacity(0.7), .clear], center: .bottomLeading, startRadius: 5, endRadius: 380)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private func stat(_ n: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n).font(.system(size: 32, weight: .black, design: .rounded))
            Text(label).font(.system(size: 13, weight: .semibold, design: .rounded)).opacity(0.8)
        }
    }

    private func section(_ title: String, _ names: [String], _ hue: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(hue)
            ForEach(Array(names.enumerated()), id: \.offset) { i, n in
                Text("\(i + 1). \(n)").font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1)
            }
        }
    }
}

#if !os(tvOS)
/// Saves or sends the summary card as a picture.
private struct ShareSummaryButton: View {
    let data: RewindData
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, preview: SharePreview("My Huefin Rewind \(String(data.year))", image: image)) {
                    Label("Share my Rewind", systemImage: "square.and.arrow.up")
                        .font(.sora(.headline)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 22).padding(.vertical, 12).background(Theme.paper, in: Capsule())
                }
            } else {
                ProgressView()
            }
        }
        .task { render() }
    }

    @MainActor private func render() {
        let r = ImageRenderer(content: RewindSummaryCard(data: data).frame(width: 360, height: 640))
        r.scale = 3
        if let ui = r.uiImage { image = Image(uiImage: ui) }
    }
}
#endif

private extension View {
    @ViewBuilder func statusBarHiddenIfAvailable() -> some View {
        #if os(tvOS)
        self
        #else
        self.statusBarHidden()
        #endif
    }
}

// MARK: - Opening Rewind

private struct StoryItem: Identifiable { let id = UUID(); let data: RewindData }

/// A button that loads a year's Rewind and opens it as a full-screen story.
struct RewindOpenButton<Label: View>: View {
    @Environment(AppState.self) private var app
    let year: Int
    @ViewBuilder var label: () -> Label
    @State private var story: StoryItem?
    @State private var loading = false
    @State private var empty = false

    var body: some View {
        Button {
            Task {
                loading = true
                let r = await app.client?.rewindStory(year: year)
                loading = false
                if let r, r.titles > 0 { story = StoryItem(data: r) } else { empty = true }
            }
        } label: {
            label().overlay { if loading { ProgressView() } }
        }
        .disabled(loading)
        .fullScreenCover(item: $story) { s in
            RewindStoryView(data: s.data, client: app.client) { story = nil }
        }
        .alert("Nothing yet for \(String(year))", isPresented: $empty) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Finish a movie or an episode and it'll show up in your Rewind.")
        }
    }
}

/// The Home banner while Rewind is out (December and January).
struct RewindBanner: View {
    let year: Int
    #if os(tvOS)
    private let size: CGFloat = 52
    #else
    private let size: CGFloat = 28
    #endif

    var body: some View {
        RewindOpenButton(year: year) {
            HStack(spacing: 16) {
                Image(systemName: "sparkles.tv").font(.system(size: size * 1.1, weight: .bold))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your \(String(year)) Rewind is here").font(Theme.display(size))
                    Text("Your year of watching: top shows, big binges, your watcher type and more.").font(.sora(.subheadline))
                        .opacity(0.85)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.headline.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(size * 0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    LinearGradient(colors: [Theme.violet, Theme.red, Theme.orange], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.black.opacity(0.25), .clear], startPoint: .bottom, endPoint: .top)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: size * 0.8))
        }
        #if os(tvOS)
        .buttonStyle(.card)
        #else
        .buttonStyle(.plain)
        #endif
        .accessibilityLabel("Open your \(String(year)) Huefin Rewind")
    }
}

/// Settings → Huefin Rewind: this year's Rewind (in December and January), past years, and the sharing switch.
struct RewindHub: View {
    @Environment(AppState.self) private var app
    @State private var sharing = false
    @State private var serverRewind = false
    @State private var loaded = false

    private var years: [Int] { RewindSeason.years() }

    var body: some View {
        List {
            if years.isEmpty {
                Section {
                    Text("Your first Rewind arrives in December. Huefin is keeping track of what you watch until then.")
                }
            } else {
                Section {
                    ForEach(years, id: \.self) { y in
                        RewindOpenButton(year: y) {
                            HStack {
                                Label(y == RewindSeason.featuredYear() ? "Your \(String(y)) Rewind" : "Rewind \(String(y))", systemImage: "sparkles.tv")
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                    }
                } footer: {
                    Text("Rewind comes out every December and stays here afterwards.")
                }
            }
            if serverRewind {
                Section {
                    Toggle("Share my Rewind on this server", isOn: Binding(get: { sharing }, set: { on in
                        sharing = on
                        Task { if await app.client?.setRewindSharing(on) != true { sharing = !on } }
                    }))
                } footer: {
                    Text("People who share see each other in Rewind: your watch twin (who watched the most of the same things) and the server awards. Nobody who doesn't share is ever named.")
                }
            } else if loaded {
                Section {
                    Text("For the full Rewind (accurate hours, binges, sharing with others), the server needs the Huefin DJ plugin.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Huefin Rewind")
        .task {
            let y = years.first ?? Calendar.current.component(.year, from: .now)
            if let r = await app.client?.rewindStory(year: y), !r.offline {
                serverRewind = true
                sharing = r.sharing
            }
            loaded = true
        }
    }
}
