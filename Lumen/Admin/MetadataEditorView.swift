import SwiftUI

// Admin-only "Edit metadata": change a title's details and IDs, fix a wrong match (Identify),
// and pick new posters and backdrops. iPhone and iPad only.

// MARK: - Models

struct MetaExternalId: Identifiable, Hashable {
    let key: String       // "Imdb", "Tmdb", "Tvdb" …
    let name: String      // "IMDb", "TheMovieDb" …
    var id: String { key }
}

struct MetaEditorInfo {
    var parentalRatings: [String] = []
    var externalIds: [MetaExternalId] = []
}

struct MetaIdentifyResult: Identifiable {
    let id = UUID()
    let name: String
    let year: Int?
    let imageURL: URL?
    let overview: String?
    let provider: String?
    let providerIds: [String: String]
    /// Sent back to the server exactly as received.
    let raw: [String: Any]

    init(raw: [String: Any]) {
        self.raw = raw
        name = raw["Name"] as? String ?? "Untitled"
        if let y = raw["ProductionYear"] as? Int {
            year = y
        } else if let d = (raw["PremiereDate"] as? String).flatMap(parseJellyfinDate) {
            year = Calendar(identifier: .gregorian).component(.year, from: d)
        } else {
            year = nil
        }
        imageURL = (raw["ImageUrl"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        overview = raw["Overview"] as? String
        provider = raw["SearchProviderName"] as? String
        var ids: [String: String] = [:]
        for (k, v) in raw["ProviderIds"] as? [String: Any] ?? [:] {
            let s = "\(v)"
            if !s.isEmpty, !(v is NSNull) { ids[k] = s }
        }
        providerIds = ids
    }
}

struct MetaImageInfo: Codable, Identifiable, Hashable {
    let imageType: String?
    let imageIndex: Int?
    let imageTag: String?
    let width: Int?
    let height: Int?
    var id: String { "\(imageType ?? "")-\(imageIndex ?? 0)-\(imageTag ?? "")" }
}

struct MetaOnlineImage: Codable, Identifiable, Hashable {
    let providerName: String?
    let url: String?
    let thumbnailUrl: String?
    let width: Int?
    let height: Int?
    let language: String?
    let communityRating: Double?
    let type: String?
    var id: String { url ?? UUID().uuidString }
}

struct MetaOnlineImagePage: Codable {
    let images: [MetaOnlineImage]?
    let totalRecordCount: Int?
}

/// The image kinds an admin can change, in the order they're shown.
enum MetaImageKind: String, CaseIterable, Identifiable {
    case primary = "Primary", backdrop = "Backdrop", logo = "Logo", thumb = "Thumb", banner = "Banner"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .primary: return "Poster"
        case .backdrop: return "Backdrops"
        case .logo: return "Logo"
        case .thumb: return "Thumb"
        case .banner: return "Banner"
        }
    }
    var aspect: CGFloat {
        switch self {
        case .primary: return 2.0 / 3.0
        case .backdrop, .thumb: return 16.0 / 9.0
        case .logo: return 2.5
        case .banner: return 5.4
        }
    }
}

// MARK: - API

extension JellyfinClient {
    static let identifiableTypes: Set<String> = ["Movie", "Series", "BoxSet", "MusicAlbum", "MusicArtist",
                                                 "Person", "Book", "MusicVideo", "Trailer"]

    /// The full item as the server stores it, untouched, so saving keeps every field we don't edit.
    func metadataRawItem(_ itemId: String) async throws -> [String: Any] {
        let data = try await send("Items/\(itemId)", query: ["userId": userId], method: "GET")
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw JellyfinError.http(500) }
        return obj
    }

    /// Fetches the item fresh, lets `change` edit only the keys it needs, and posts the whole thing back.
    func metadataSave(itemId: String, _ change: (inout [String: Any]) -> Void) async throws {
        var raw = try await metadataRawItem(itemId)
        change(&raw)
        try await send("Items/\(itemId)", body: raw)
    }

    func metadataEditorInfo(itemId: String) async throws -> MetaEditorInfo {
        let data = try await send("Items/\(itemId)/MetadataEditor", method: "GET")
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return MetaEditorInfo() }
        var info = MetaEditorInfo()
        var seenRatings = Set<String>()
        for r in obj["ParentalRatingOptions"] as? [[String: Any]] ?? [] {
            if let n = r["Name"] as? String, !n.isEmpty, seenRatings.insert(n).inserted { info.parentalRatings.append(n) }
        }
        var seenKeys = Set<String>()
        for x in obj["ExternalIdInfos"] as? [[String: Any]] ?? [] {
            guard let key = x["Key"] as? String, !key.isEmpty, seenKeys.insert(key).inserted else { continue }
            info.externalIds.append(MetaExternalId(key: key, name: x["Name"] as? String ?? key))
        }
        return info
    }

    func metadataRemoteSearch(type: String, itemId: String, name: String, year: Int?,
                              providerIds: [String: String]) async throws -> [MetaIdentifyResult] {
        var search: [String: Any] = ["Name": name]
        if let year { search["Year"] = year }
        if !providerIds.isEmpty { search["ProviderIds"] = providerIds }
        let body: [String: Any] = ["ItemId": itemId, "IncludeDisabledProviders": true, "SearchInfo": search]
        let data = try await send("Items/RemoteSearch/\(type)", body: body)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.map(MetaIdentifyResult.init(raw:))
    }

    func metadataApplyMatch(itemId: String, result: MetaIdentifyResult, replaceImages: Bool) async throws {
        try await send("Items/RemoteSearch/Apply/\(itemId)",
                       query: ["replaceAllImages": replaceImages ? "true" : "false"], body: result.raw)
    }

    func metadataImages(itemId: String) async throws -> [MetaImageInfo] {
        try await get("Items/\(itemId)/Images")
    }

    func metadataOnlineImages(itemId: String, type: MetaImageKind) async throws -> [MetaOnlineImage] {
        let page: MetaOnlineImagePage = try await get("Items/\(itemId)/RemoteImages", query: [
            "type": type.rawValue, "includeAllLanguages": "true", "limit": "60",
        ])
        return (page.images ?? []).filter { $0.url != nil }
    }

    /// The image address goes in the query; it's encoded strictly so "&" or "+" in it survive the trip.
    func metadataDownloadImage(itemId: String, type: MetaImageKind, imageURL: String) async throws {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let enc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
        var comps = URLComponents(url: url("Items/\(itemId)/RemoteImages/Download"), resolvingAgainstBaseURL: false)!
        comps.percentEncodedQuery = "imageUrl=\(enc(imageURL))&type=\(enc(type.rawValue))"
        guard let target = comps.url else { throw JellyfinError.badURL }
        var req = URLRequest(url: target)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue(authorizationHeader, forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw JellyfinError.http(http.statusCode)
        }
    }

    func metadataDeleteImage(itemId: String, type: String, index: Int) async throws {
        try await send("Items/\(itemId)/Images/\(type)/\(index)", method: "DELETE")
    }

    /// An image of this item, with a cache-buster so a freshly picked one shows straight away.
    func metadataImageURL(itemId: String, type: String, index: Int, tag: String?, bust: Int, maxWidth: Int = 600) -> URL {
        url("Items/\(itemId)/Images/\(type)/\(index)",
            query: ["maxWidth": String(maxWidth), "quality": "90", "tag": tag, "v": String(bust)])
    }
}

// MARK: - Editable details

struct MetaDraft: Equatable {
    var name = ""
    var originalTitle = ""
    var sortTitle = ""
    var year = ""
    var hasDate = false
    var date = Date()
    var overview = ""
    var tagline = ""
    var rating = ""
    var community = ""
    var genres: [String] = []
    var tags: [String] = []
    var ids: [String: String] = [:]
    var locked = false

    init() {}

    init(raw: [String: Any]) {
        name = raw["Name"] as? String ?? ""
        originalTitle = raw["OriginalTitle"] as? String ?? ""
        sortTitle = raw["ForcedSortName"] as? String ?? ""
        year = (raw["ProductionYear"] as? Int).map(String.init) ?? ""
        if let d = (raw["PremiereDate"] as? String).flatMap(parseJellyfinDate) { hasDate = true; date = d }
        overview = raw["Overview"] as? String ?? ""
        tagline = (raw["Taglines"] as? [String])?.first ?? ""
        rating = raw["OfficialRating"] as? String ?? ""
        community = (raw["CommunityRating"] as? Double).map { String(format: "%g", $0) } ?? ""
        genres = raw["Genres"] as? [String] ?? []
        tags = raw["Tags"] as? [String] ?? []
        for (k, v) in raw["ProviderIds"] as? [String: Any] ?? [:] where !(v is NSNull) { ids[k] = "\(v)" }
        locked = raw["LockData"] as? Bool ?? false
    }

    /// Writes the edited fields into the server's item, leaving everything else as it was.
    func apply(to raw: inout [String: Any], idKeys: [String]) {
        func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        func setOrRemove(_ key: String, _ value: Any?) {
            if let value { raw[key] = value } else { raw.removeValue(forKey: key) }
        }
        let n = trimmed(name)
        if !n.isEmpty { raw["Name"] = n }
        setOrRemove("OriginalTitle", trimmed(originalTitle).isEmpty ? nil : trimmed(originalTitle))
        setOrRemove("ForcedSortName", trimmed(sortTitle).isEmpty ? nil : trimmed(sortTitle))
        setOrRemove("ProductionYear", Int(trimmed(year)))
        if hasDate {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            raw["PremiereDate"] = f.string(from: date)
        } else {
            raw.removeValue(forKey: "PremiereDate")
        }
        setOrRemove("Overview", trimmed(overview).isEmpty ? nil : overview)
        var taglines = raw["Taglines"] as? [String] ?? []
        let t = trimmed(tagline)
        if t.isEmpty { if !taglines.isEmpty { taglines.removeFirst() } }
        else if taglines.isEmpty { taglines = [t] } else { taglines[0] = t }
        raw["Taglines"] = taglines
        setOrRemove("OfficialRating", rating.isEmpty ? nil : rating)
        setOrRemove("CommunityRating", Double(trimmed(community).replacingOccurrences(of: ",", with: ".")))
        raw["Genres"] = genres
        raw["Tags"] = tags
        var providers: [String: Any] = raw["ProviderIds"] as? [String: Any] ?? [:]
        for key in idKeys {
            let v = trimmed(ids[key] ?? "")
            if v.isEmpty { providers.removeValue(forKey: key) } else { providers[key] = v }
        }
        raw["ProviderIds"] = providers
        raw["LockData"] = locked
    }
}

// MARK: - Sheet

struct MetadataEditorSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case details = "Details", identify = "Identify", images = "Images"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    let client: JellyfinClient
    let itemId: String
    let itemType: String?
    let title: String
    /// Called after anything changes on the server, so the detail screen can reload.
    let onChanged: () -> Void

    @State private var tab: Tab = .details
    @State private var info = MetaEditorInfo()

    private var tabs: [Tab] {
        JellyfinClient.identifiableTypes.contains(itemType ?? "") ? Tab.allCases : [.details, .images]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $tab) {
                    ForEach(tabs) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 10)

                switch tab {
                case .details:
                    MetaDetailsTab(client: client, itemId: itemId, info: info, onChanged: onChanged)
                case .identify:
                    MetaIdentifyTab(client: client, itemId: itemId, itemType: itemType ?? "Movie",
                                    info: info, onChanged: onChanged)
                case .images:
                    MetaImagesTab(client: client, itemId: itemId, onChanged: onChanged)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .task {
            if let i = try? await client.metadataEditorInfo(itemId: itemId) { info = i }
        }
    }
}

// MARK: - Details

private struct MetaDetailsTab: View {
    let client: JellyfinClient
    let itemId: String
    let info: MetaEditorInfo
    let onChanged: () -> Void

    @State private var draft = MetaDraft()
    @State private var original = MetaDraft()
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        Form {
            if !loaded {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            } else {
                if let error {
                    Section { Text(error).font(.sora(.footnote)).foregroundStyle(Theme.red) }
                }
                titlesSection
                datesSection
                textSection
                ratingsSection
                Section("Genres") { MetaChipsEditor(items: $draft.genres, placeholder: "Add a genre") }
                Section("Tags") { MetaChipsEditor(items: $draft.tags, placeholder: "Add a tag") }
                idsSection
                Section {
                    Toggle(isOn: $draft.locked) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lock these details").font(.sora(.body))
                            Text("Stops a later refresh from overwriting your changes.")
                                .font(.sora(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .tint(AdminPalette.violet)
                }
                Section {
                    Button { Task { await save() } } label: {
                        HStack {
                            Spacer()
                            if saving { ProgressView().padding(.trailing, 6) }
                            Text(saving ? "Saving…" : saved && draft == original ? "Saved" : "Save changes")
                                .font(.sora(.headline))
                            Spacer()
                        }
                    }
                    .disabled(saving || draft == original)
                }
            }
        }
        .font(.sora(.body))
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() } else {
                    Button("Save") { Task { await save() } }.disabled(!loaded || draft == original)
                }
            }
        }
        .task { await load() }
    }

    private var titlesSection: some View {
        Section("Titles") {
            labeled("Title") { TextField("Title", text: $draft.name) }
            labeled("Original title") { TextField("Original title", text: $draft.originalTitle) }
            labeled("Sort title") { TextField("Sort title", text: $draft.sortTitle) }
        }
    }

    private var datesSection: some View {
        Section("Dates") {
            labeled("Year") { TextField("Year", text: $draft.year).keyboardType(.numberPad) }
            if draft.hasDate {
                HStack {
                    DatePicker("Release date", selection: $draft.date, displayedComponents: .date)
                        .environment(\.timeZone, TimeZone(identifier: "UTC") ?? .current)
                    Button { draft.hasDate = false } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear release date")
                }
            } else {
                Button { draft.hasDate = true } label: { Label("Add release date", systemImage: "calendar.badge.plus") }
            }
        }
    }

    private var textSection: some View {
        Section("Description") {
            labeled("Tagline") { TextField("Tagline", text: $draft.tagline) }
            VStack(alignment: .leading, spacing: 4) {
                Text("Overview").font(.sora(.caption)).foregroundStyle(.secondary)
                TextField("Overview", text: $draft.overview, axis: .vertical).lineLimit(3...12)
            }
        }
    }

    private var ratingsSection: some View {
        Section("Ratings") {
            Picker("Parental rating", selection: $draft.rating) {
                Text("None").tag("")
                ForEach(ratingOptions, id: \.self) { Text($0).tag($0) }
            }
            labeled("Community rating") {
                TextField("0–10", text: $draft.community).keyboardType(.decimalPad)
            }
        }
    }

    private var ratingOptions: [String] {
        var opts = info.parentalRatings
        if !draft.rating.isEmpty, !opts.contains(draft.rating) { opts.insert(draft.rating, at: 0) }
        return opts
    }

    @ViewBuilder
    private var idsSection: some View {
        if !info.externalIds.isEmpty {
            Section {
                ForEach(info.externalIds) { ext in
                    labeled(ext.name) {
                        TextField(ext.name, text: Binding(get: { draft.ids[ext.key] ?? "" },
                                                          set: { draft.ids[ext.key] = $0 }))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
            } header: { Text("External IDs") } footer: {
                Text("Leave a box empty to remove that ID.").font(.sora(.caption2))
            }
        }
    }

    private func labeled<C: View>(_ label: String, @ViewBuilder _ field: () -> C) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.sora(.subheadline)).foregroundStyle(.secondary)
                .frame(width: 118, alignment: .leading)
            field().font(.sora(.body))
        }
    }

    private func load() async {
        do {
            let raw = try await client.metadataRawItem(itemId)
            draft = MetaDraft(raw: raw)
            original = draft
            loaded = true
            error = nil
        } catch {
            self.error = "Couldn't load this title's details: \(error.localizedDescription)"
            loaded = true
        }
    }

    private func save() async {
        saving = true
        error = nil
        let d = draft
        let keys = info.externalIds.map(\.key)
        do {
            try await client.metadataSave(itemId: itemId) { d.apply(to: &$0, idKeys: keys) }
            saved = true
            onChanged()
            await load()
        } catch {
            self.error = "Couldn't save: \(error.localizedDescription)"
        }
        saving = false
    }
}

/// Add/remove chips for genres and tags.
private struct MetaChipsEditor: View {
    @Binding var items: [String]
    let placeholder: String
    @State private var newValue = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !items.isEmpty {
                MetaFlowLayout(spacing: 8) {
                    ForEach(items, id: \.self) { item in
                        HStack(spacing: 4) {
                            Text(item).font(.sora(.caption).weight(.semibold))
                            Button { items.removeAll { $0 == item } } label: {
                                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(item)")
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(.primary)
                        .background(Capsule().fill(AdminPalette.violet.opacity(0.22)))
                    }
                }
            }
            HStack {
                TextField(placeholder, text: $newValue).onSubmit(add)
                Button(action: add) { Image(systemName: "plus.circle.fill").font(.title3) }
                    .buttonStyle(.borderless)
                    .disabled(newValue.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel(placeholder)
            }
        }
        .padding(.vertical, 4)
    }

    private func add() {
        let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        if !items.contains(where: { $0.caseInsensitiveCompare(v) == .orderedSame }) { items.append(v) }
        newValue = ""
    }
}

/// Lays children out left to right, wrapping onto new lines.
private struct MetaFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxWidth { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += s.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

// MARK: - Identify

private struct MetaIdentifyTab: View {
    let client: JellyfinClient
    let itemId: String
    let itemType: String
    let info: MetaEditorInfo
    let onChanged: () -> Void

    @State private var name = ""
    @State private var year = ""
    @State private var ids: [String: String] = [:]
    @State private var results: [MetaIdentifyResult]?
    @State private var searching = false
    @State private var error: String?
    @State private var status: String?
    @State private var pending: MetaIdentifyResult?
    @State private var prefilled = false

    var body: some View {
        List {
            Section {
                TextField("Name", text: $name).onSubmit { Task { await search() } }
                TextField("Year", text: $year).keyboardType(.numberPad)
                ForEach(info.externalIds) { ext in
                    TextField("\(ext.name) ID", text: Binding(get: { ids[ext.key] ?? "" }, set: { ids[ext.key] = $0 }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Button { Task { await search() } } label: {
                    HStack {
                        if searching { ProgressView().padding(.trailing, 6) }
                        Label(searching ? "Searching…" : "Search", systemImage: "magnifyingglass")
                            .font(.sora(.headline))
                    }
                }
                .disabled(searching || !canSearch)
            } header: { Text("Find the right match") } footer: {
                Text("Search by name and year, or paste an ID to find an exact match.").font(.sora(.caption2))
            }

            if let status {
                Section { Label(status, systemImage: "checkmark.circle.fill").foregroundStyle(AdminPalette.green) }
            }
            if let error {
                Section { Text(error).font(.sora(.footnote)).foregroundStyle(Theme.red) }
            }
            if let results {
                Section(results.isEmpty ? "No matches found" : "Results") {
                    ForEach(results) { r in
                        Button { pending = r } label: { MetaIdentifyRow(result: r) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .font(.sora(.body))
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .task {
            guard !prefilled else { return }
            prefilled = true
            if let raw = try? await client.metadataRawItem(itemId) {
                name = raw["Name"] as? String ?? ""
                year = (raw["ProductionYear"] as? Int).map(String.init) ?? ""
            }
        }
        .sheet(item: $pending) { r in
            MetaIdentifyConfirm(result: r) { replaceImages in
                await apply(r, replaceImages: replaceImages)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var canSearch: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            || ids.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private func search() async {
        guard canSearch else { return }
        searching = true
        error = nil
        status = nil
        let cleanIds = ids.compactMapValues { v -> String? in
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        do {
            results = try await client.metadataRemoteSearch(
                type: itemType, itemId: itemId, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                year: Int(year.trimmingCharacters(in: .whitespaces)), providerIds: cleanIds)
        } catch {
            self.error = "Search failed: \(error.localizedDescription)"
        }
        searching = false
    }

    /// Returns an error message, or nil when it worked.
    private func apply(_ r: MetaIdentifyResult, replaceImages: Bool) async -> String? {
        // The server can take a long time fetching the new details (big shows, slow providers), longer than a request
        // may wait. So the match is sent and the app moves on: a quick refusal still shows here, anything slower
        // carries on in the background and the page reloads when it's done.
        let client = client, itemId = itemId
        let work = Task { try await client.metadataApplyMatch(itemId: itemId, result: r, replaceImages: replaceImages) }
        let quick: Result<Void, Error>? = await withTaskGroup(of: Result<Void, Error>?.self) { group in
            group.addTask { do { try await work.value; return .success(()) } catch { return .failure(error) } }
            group.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if case .failure(let error) = quick, (error as? URLError)?.code != .timedOut {
            return "Couldn't apply this match: \(error.localizedDescription)"
        }
        status = "Matched to \(r.name). Updating in the background: the new details and artwork appear here when the server has them."
        results = nil
        onChanged()
        Task {
            _ = try? await work.value
            onChanged()
            try? await Task.sleep(for: .seconds(4))
            onChanged()
        }
        return nil
    }
}

private struct MetaIdentifyRow: View {
    let result: MetaIdentifyResult

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Color.clear
                .frame(width: 60, height: 90)
                .overlay { RemoteImage(url: result.imageURL) }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(result.name + (result.year.map { " (\($0))" } ?? ""))
                    .font(.sora(.subheadline).weight(.semibold))
                if let p = result.provider, !p.isEmpty { Pill(text: p, color: AdminPalette.cyan) }
                if let o = result.overview, !o.isEmpty {
                    Text(o).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct MetaIdentifyConfirm: View {
    @Environment(\.dismiss) private var dismiss
    let result: MetaIdentifyResult
    let onApply: (Bool) async -> String?

    @State private var replaceImages = true
    @State private var applying = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    MetaIdentifyRow(result: result)
                    Text("Replace this title's details and artwork with this match?")
                        .font(.sora(.headline))
                    Toggle("Replace existing images", isOn: $replaceImages)
                        .font(.sora(.body))
                        .tint(AdminPalette.violet)
                    if let error { Text(error).font(.sora(.footnote)).foregroundStyle(Theme.red) }
                    HStack(spacing: 12) {
                        Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                        Button {
                            Task {
                                applying = true
                                error = await onApply(replaceImages)
                                applying = false
                                if error == nil { dismiss() }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if applying { ProgressView().tint(Theme.ink) }
                                Text(applying ? "Replacing…" : "Replace")
                            }
                        }
                        .buttonStyle(PlayButtonStyle())
                        .disabled(applying)
                    }
                }
                .padding()
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Use this match")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(applying)
    }
}

// MARK: - Images

private struct MetaImagesTab: View {
    let client: JellyfinClient
    let itemId: String
    let onChanged: () -> Void

    @State private var images: [MetaImageInfo] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var bust = Int(Date().timeIntervalSince1970)
    @State private var browsing: MetaImageKind?
    @State private var confirmDelete: MetaImageInfo?
    @State private var working = false

    var body: some View {
        List {
            if let error {
                Section { Text(error).font(.sora(.footnote)).foregroundStyle(Theme.red) }
            }
            if !loaded {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            }
            ForEach(MetaImageKind.allCases) { kind in
                Section {
                    current(kind)
                    Button { browsing = kind } label: {
                        Label("Choose \(kind == .backdrop ? "a backdrop" : kind.label.lowercased()) online",
                              systemImage: "photo.on.rectangle.angled")
                    }
                } header: {
                    Text(kind.label)
                }
            }
        }
        .font(.sora(.body))
        .scrollContentBackground(.hidden)
        .overlay { if working { ProgressView().padding(20).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14)) } }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $browsing) { kind in
            MetaImagePicker(client: client, itemId: itemId, kind: kind) {
                bust += 1
                onChanged()
                Task { await load() }
            }
        }
        .confirmationDialog("Delete this \(kindLabel(confirmDelete).lowercased())?",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let img = confirmDelete { Task { await delete(img) } }
            }
        } message: { Text("It's removed from the server. You can pick a new one online afterwards.") }
    }

    private func kindLabel(_ img: MetaImageInfo?) -> String {
        guard let t = img?.imageType, let k = MetaImageKind(rawValue: t) else { return "image" }
        return k == .backdrop ? "backdrop" : k.label
    }

    @ViewBuilder
    private func current(_ kind: MetaImageKind) -> some View {
        let list = images.filter { $0.imageType == kind.rawValue }
            .sorted { ($0.imageIndex ?? 0) < ($1.imageIndex ?? 0) }
        if list.isEmpty {
            Text(loaded ? "None yet" : "…").font(.sora(.subheadline)).foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(list) { img in tile(kind, img) }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func tile(_ kind: MetaImageKind, _ img: MetaImageInfo) -> some View {
        let height: CGFloat = kind == .primary ? 165 : kind == .banner ? 50 : 100
        let index = img.imageIndex ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            Color.clear
                .frame(width: height * kind.aspect, height: height)
                .overlay {
                    FitImage(url: client.metadataImageURL(itemId: itemId, type: kind.rawValue, index: index,
                                                          tag: img.imageTag, bust: bust))
                }
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button { confirmDelete = img } label: {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(Circle().fill(Theme.red.opacity(0.9)))
                    }
                    .buttonStyle(.borderless)
                    .padding(6)
                    .accessibilityLabel("Delete")
                }
            if let w = img.width, let h = img.height {
                Text("\(w) × \(h)").font(.sora(.caption2)).foregroundStyle(.secondary)
            }
        }
    }

    private func load() async {
        do {
            images = try await client.metadataImages(itemId: itemId)
            error = nil
        } catch {
            self.error = "Couldn't load the images: \(error.localizedDescription)"
        }
        loaded = true
    }

    private func delete(_ img: MetaImageInfo) async {
        guard let type = img.imageType else { return }
        working = true
        do {
            try await client.metadataDeleteImage(itemId: itemId, type: type, index: img.imageIndex ?? 0)
            bust += 1
            onChanged()
        } catch {
            self.error = "Couldn't delete: \(error.localizedDescription)"
        }
        await load()
        working = false
    }
}

private struct MetaImagePicker: View {
    @Environment(\.dismiss) private var dismiss
    let client: JellyfinClient
    let itemId: String
    let kind: MetaImageKind
    let onPicked: () -> Void

    @State private var choices: [MetaOnlineImage]?
    @State private var error: String?
    @State private var downloading: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let error {
                    Text(error).font(.sora(.footnote)).foregroundStyle(Theme.red).padding()
                }
                if let choices {
                    if choices.isEmpty {
                        Text("No \(kind.label.lowercased()) found online for this title.")
                            .font(.sora(.subheadline)).foregroundStyle(.secondary).padding(.top, 60)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: kind == .primary ? 120 : 220), spacing: 14)],
                                  spacing: 18) {
                            ForEach(choices) { c in
                                Button { Task { await pick(c) } } label: { cell(c) }
                                    .buttonStyle(CardPressStyle())
                                    .disabled(downloading != nil)
                            }
                        }
                        .padding()
                    }
                } else if error == nil {
                    ProgressView("Searching online…").font(.sora(.subheadline)).padding(.top, 80)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Choose \(kind == .backdrop ? "a backdrop" : kind.label.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .interactiveDismissDisabled(downloading != nil)
        .task {
            do { choices = try await client.metadataOnlineImages(itemId: itemId, type: kind) }
            catch { self.error = "Couldn't search online: \(error.localizedDescription)" }
        }
    }

    private func cell(_ c: MetaOnlineImage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Color.clear
                .aspectRatio(kind.aspect, contentMode: .fit)
                .overlay { FitImage(url: (c.thumbnailUrl ?? c.url).flatMap { URL(string: $0) }) }
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    if downloading == c.url {
                        ZStack { Color.black.opacity(0.5); ProgressView().tint(.white) }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            Text(c.providerName ?? "Unknown source").font(.sora(.caption).weight(.semibold)).lineLimit(1)
            Text(details(c)).font(.sora(.caption2)).foregroundStyle(.secondary).lineLimit(1)
        }
        .foregroundStyle(.primary)
    }

    private func details(_ c: MetaOnlineImage) -> String {
        var parts: [String] = []
        if let w = c.width, let h = c.height, w > 0, h > 0 { parts.append("\(w) × \(h)") }
        if let l = c.language, !l.isEmpty {
            parts.append(Locale.current.localizedString(forLanguageCode: l) ?? l)
        } else {
            parts.append("No language")
        }
        if let r = c.communityRating, r > 0 { parts.append(String(format: "★ %.1f", r)) }
        return parts.joined(separator: " · ")
    }

    private func pick(_ c: MetaOnlineImage) async {
        guard let url = c.url else { return }
        downloading = url
        error = nil
        do {
            try await client.metadataDownloadImage(itemId: itemId, type: kind, imageURL: url)
            onPicked()
            dismiss()
        } catch {
            self.error = "Couldn't use this image: \(error.localizedDescription)"
        }
        downloading = nil
    }
}
