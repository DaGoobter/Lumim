import SwiftUI

/// Settings → Open-source licences on Apple TV: the parts Huefin is built with, their licences, and the full texts.
struct TVLicensesView: View {
    var body: some View {
        List {
            Section {
                ForEach(OpenSourceLicenses.components) { c in
                    NavigationLink { TVLicenseText(component: c) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(c.name).bold()
                                Text(c.version).foregroundStyle(.secondary)
                                Spacer()
                                Text(c.license).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Text(c.copyright).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            } header: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(OpenSourceLicenses.header).font(.sora(.headline))
                    Text(OpenSourceLicenses.intro).font(.sora(.caption)).foregroundStyle(.secondary)
                }
                .textCase(nil)
                .padding(.bottom, 12)
            } footer: {
                Text(OpenSourceLicenses.trademarks).font(.sora(.caption)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 1300)
        .navigationTitle("Open-source licences")
    }
}

private struct TVLicenseText: View {
    let component: OpenSourceComponent

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                Text(component.name).font(.sora(.title2)).bold().padding(.horizontal, 16)
                ForEach(Array(component.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    TVLicenseParagraph(text: paragraph)
                }
            }
            .frame(maxWidth: 1400)
            .padding(.vertical, 40)
        }
    }
}

/// One paragraph; focusable so the remote can move down through a long licence.
private struct TVLicenseParagraph: View {
    let text: String
    @FocusState private var focused: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 24, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(focused ? 0.12 : 0)))
            .focusable()
            .focused($focused)
    }
}
