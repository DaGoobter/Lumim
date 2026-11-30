import SwiftUI

/// Huefin Rewind — a bright, sticker-style recap of a year of watching.
struct RewindView: View {
    @Environment(AppState.self) private var app
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var rewind: Rewind?
    @State private var loading = true

    private var years: [Int] { let y = Calendar.current.component(.year, from: .now); return [y, y - 1, y - 2] }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Picker("Year", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Year to recap")
                if loading {
                    ProgressView("Rewinding your year…").padding(.top, 80)
                } else if let r = rewind, r.titles > 0 {
                    cards(r)
                } else {
                    ContentUnavailableView("Nothing yet for \(String(year))", systemImage: "sparkles.tv",
                                           description: Text("Finish a movie or an episode and it'll show up here."))
                        .padding(.top, 40)
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 40)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Huefin Rewind")
        .task(id: year) {
            loading = true
            rewind = await app.client?.rewind(year: year)
            loading = false
        }
    }

    @ViewBuilder private func cards(_ r: Rewind) -> some View {
        RewindCard(hue: Theme.red) {
            Text("Your \(String(r.year))").font(.sora(.headline))
            Text(r.persona).font(Theme.display(38)).minimumScaleFactor(0.6)
            Text("\(r.titles) titles · \(hoursText(r.hours))").font(.sora(.title3).weight(.semibold))
        }
        HStack(spacing: 14) {
            RewindCard(hue: Theme.yellow) {
                Text("\(r.movies)").font(Theme.display(44))
                Text(r.movies == 1 ? "movie" : "movies").font(.sora(.headline))
            }
            RewindCard(hue: Theme.green) {
                Text("\(r.episodes)").font(Theme.display(44))
                Text(r.episodes == 1 ? "episode" : "episodes").font(.sora(.headline))
            }
        }
        if !r.shows.isEmpty {
            RewindCard(hue: Theme.blue) {
                Text("Your top shows").font(.sora(.headline))
                ForEach(Array(r.shows.prefix(5).enumerated()), id: \.offset) { i, show in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(Theme.display(24)).frame(width: 28)
                        if let id = r.showIds[show.name] {
                            RemoteImage(url: app.client?.imageURL(id, maxWidth: 120))
                                .frame(width: 40, height: 60).clipShape(RoundedRectangle(cornerRadius: 8))
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading) {
                            Text(show.name).font(.sora(.headline)).lineLimit(1)
                            Text("\(show.count) episode\(show.count == 1 ? "" : "s")").font(.sora(.subheadline))
                        }
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        if !r.topMovies.isEmpty {
            RewindCard(hue: Theme.violet) {
                Text("Movies you loved").font(.sora(.headline))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(r.topMovies) { pick in
                            VStack(alignment: .leading, spacing: 4) {
                                RemoteImage(url: app.client?.posterURL(for: pick.item, width: 240))
                                    .frame(width: 100, height: 150).clipShape(RoundedRectangle(cornerRadius: 12))
                                Text(pick.item.displayTitle).font(.sora(.caption).weight(.bold)).lineLimit(1)
                                Text(pick.detail).font(.sora(.caption2))
                            }
                            .frame(width: 100)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        if !r.genres.isEmpty {
            RewindCard(hue: Theme.orange) {
                Text("Your genres").font(.sora(.headline))
                let top = r.genres.prefix(5), most = Double(top.first?.count ?? 1)
                ForEach(Array(top)) { g in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(g.name).font(.sora(.subheadline).weight(.semibold))
                        GeometryReader { geo in
                            Capsule().fill(Theme.ink.opacity(0.85))
                                .frame(width: max(12, geo.size.width * Double(g.count) / most))
                        }
                        .frame(height: 10)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(g.name), \(g.count) titles")
                }
            }
        }
        RewindCard(hue: Theme.paper) {
            Text("Month by month").font(.sora(.headline))
            let most = Double(max(1, r.months.max() ?? 1))
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<12, id: \.self) { m in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(m == r.busiestMonth ? Theme.red : Theme.ink.opacity(0.75))
                            .frame(height: max(4, 90 * Double(r.months[m]) / most))
                        Text(Calendar.current.veryShortMonthSymbols[m]).font(.sora(.caption2).weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Calendar.current.monthSymbols[m]), \(r.months[m]) titles")
                }
            }
            .frame(height: 112, alignment: .bottom)
            if let m = r.busiestMonth {
                Text("\(Calendar.current.monthSymbols[m]) was your biggest month.").font(.sora(.subheadline))
            }
        }
        if let day = r.longestDay {
            RewindCard(hue: Theme.green) {
                Text("Biggest day").font(.sora(.headline))
                Text(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(Theme.display(26))
                Text("\(day.count) titles in one sitting-ish.").font(.sora(.subheadline))
            }
        }
        if let first = r.firstOfYear {
            RewindCard(hue: Theme.yellow) {
                Text("You kicked off the year with").font(.sora(.headline))
                Text(first.type == "Episode" ? "\(first.displayTitle) — \(first.name ?? "")" : first.displayTitle)
                    .font(Theme.display(24)).lineLimit(3)
            }
        }
    }

    private func hoursText(_ h: Double) -> String {
        h >= 48 ? "\(Int(h.rounded())) hours (\(String(format: "%.1f", h / 24)) days)" : "\(Int(h.rounded())) hours"
    }
}

private struct RewindCard<Content: View>: View {
    let hue: Color
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(hue))
            .sticker(22, depth: 3)
    }
}
