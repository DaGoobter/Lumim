import SwiftUI

/// Huefin Rewind on Apple TV: big sticker cards you move through with the remote.
struct TVRewindView: View {
    @Environment(AppState.self) private var app
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var rewind: Rewind?
    @State private var loading = true

    private var years: [Int] { let y = Calendar.current.component(.year, from: .now); return [y, y - 1, y - 2] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                HStack(spacing: 20) {
                    Text("Huefin Rewind").font(Theme.display(60))
                    Spacer()
                    ForEach(years, id: \.self) { y in
                        Button { year = y } label: {
                            Text(String(y)).font(.sora(.headline)).padding(.horizontal, 10)
                                .foregroundStyle(y == year ? Theme.ink : .primary)
                        }
                        .tint(y == year ? Theme.yellow : nil)
                    }
                }
                if loading {
                    HStack { Spacer(); ProgressView("Rewinding your year…"); Spacer() }.padding(.top, 120)
                } else if let r = rewind, r.titles > 0 {
                    cards(r)
                } else {
                    Text("Nothing yet for \(String(year)). Finish a movie or an episode and it'll show up here.")
                        .font(.sora(.title3)).foregroundStyle(.secondary).padding(.top, 80)
                }
            }
            .padding(.horizontal, 80).padding(.vertical, 50)
        }
        .background(Theme.background.ignoresSafeArea())
        .task(id: year) {
            loading = true
            rewind = await app.client?.rewind(year: year)
            loading = false
        }
    }

    @ViewBuilder private func cards(_ r: Rewind) -> some View {
        HStack(alignment: .top, spacing: 36) {
            TVRewindCard(hue: Theme.red) {
                Text("Your \(String(r.year))").font(.sora(.title3).bold())
                Text(r.persona).font(Theme.display(76)).minimumScaleFactor(0.5).lineLimit(1)
                Text("\(r.titles) titles · \(hoursText(r.hours))").font(.sora(.title2).weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            TVRewindCard(hue: Theme.yellow) {
                Text("\(r.movies)").font(Theme.display(90))
                Text(r.movies == 1 ? "movie" : "movies").font(.sora(.title3).bold())
            }
            .frame(width: 300)
            TVRewindCard(hue: Theme.green) {
                Text("\(r.episodes)").font(Theme.display(90))
                Text(r.episodes == 1 ? "episode" : "episodes").font(.sora(.title3).bold())
            }
            .frame(width: 300)
        }
        HStack(alignment: .top, spacing: 36) {
            if !r.shows.isEmpty {
                TVRewindCard(hue: Theme.blue) {
                    Text("Your top shows").font(.sora(.title3).bold())
                    ForEach(Array(r.shows.prefix(5).enumerated()), id: \.offset) { i, show in
                        HStack(spacing: 20) {
                            Text("\(i + 1)").font(Theme.display(40)).frame(width: 50)
                            if let id = r.showIds[show.name] {
                                TVImage(url: app.client?.imageURL(id, maxWidth: 200))
                                    .frame(width: 60, height: 90).clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            VStack(alignment: .leading) {
                                Text(show.name).font(.sora(.headline)).lineLimit(1)
                                Text("\(show.count) episode\(show.count == 1 ? "" : "s")").font(.sora(.callout))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if !r.genres.isEmpty {
                TVRewindCard(hue: Theme.orange) {
                    Text("Your genres").font(.sora(.title3).bold())
                    let top = r.genres.prefix(5), most = Double(top.first?.count ?? 1)
                    ForEach(Array(top)) { g in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(g.name).font(.sora(.headline))
                            GeometryReader { geo in
                                Capsule().fill(Theme.ink.opacity(0.85))
                                    .frame(width: max(16, geo.size.width * Double(g.count) / most))
                            }
                            .frame(height: 16)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        if !r.topMovies.isEmpty {
            TVRewindCard(hue: Theme.violet) {
                Text("Movies you loved").font(.sora(.title3).bold())
                HStack(alignment: .top, spacing: 30) {
                    ForEach(r.topMovies) { pick in
                        VStack(alignment: .leading, spacing: 8) {
                            TVImage(url: app.client?.posterURL(for: pick.item, width: 400))
                                .frame(width: 200, height: 300).clipShape(RoundedRectangle(cornerRadius: 16))
                            Text(pick.item.displayTitle).font(.sora(.callout).bold()).lineLimit(1)
                            Text(pick.detail).font(.sora(.caption))
                        }
                        .frame(width: 200)
                    }
                }
            }
        }
        HStack(alignment: .top, spacing: 36) {
            TVRewindCard(hue: Theme.paper) {
                Text("Month by month").font(.sora(.title3).bold())
                let most = Double(max(1, r.months.max() ?? 1))
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(0..<12, id: \.self) { m in
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(m == r.busiestMonth ? Theme.red : Theme.ink.opacity(0.75))
                                .frame(height: max(6, 180 * Double(r.months[m]) / most))
                            Text(Calendar.current.shortMonthSymbols[m]).font(.sora(.caption).bold())
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 220, alignment: .bottom)
                if let m = r.busiestMonth {
                    Text("\(Calendar.current.monthSymbols[m]) was your biggest month.").font(.sora(.headline))
                }
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 36) {
                if let day = r.longestDay {
                    TVRewindCard(hue: Theme.green) {
                        Text("Biggest day").font(.sora(.title3).bold())
                        Text(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(Theme.display(40))
                        Text("\(day.count) titles in one sitting-ish.").font(.sora(.callout))
                    }
                }
                if let first = r.firstOfYear {
                    TVRewindCard(hue: Theme.yellow) {
                        Text("You kicked off the year with").font(.sora(.title3).bold())
                        Text(first.type == "Episode" ? "\(first.displayTitle) — \(first.name ?? "")" : first.displayTitle)
                            .font(Theme.display(36)).lineLimit(2)
                    }
                }
            }
            .frame(width: 640)
        }
    }

    private func hoursText(_ h: Double) -> String {
        h >= 48 ? "\(Int(h.rounded())) hours (\(String(format: "%.1f", h / 24)) days)" : "\(Int(h.rounded())) hours"
    }
}

/// A focusable card, so the remote can move down the page; it lifts a little when focused.
private struct TVRewindCard<Content: View>: View {
    let hue: Color
    @ViewBuilder var content: Content
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(36)
            .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(hue))
            .sticker(34, depth: 6)
            .scaleEffect(focused ? 1.03 : 1)
            .shadow(color: .black.opacity(focused ? 0.35 : 0), radius: 24, y: 12)
            .animation(.easeOut(duration: 0.18), value: focused)
            .focusable()
            .focused($focused)
            .accessibilityElement(children: .combine)
    }
}
