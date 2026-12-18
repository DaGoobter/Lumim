import SwiftUI

/// Settings → Open-source licences: the parts Huefin is built with, their licences, and the full licence texts.
struct OpenSourceLicensesView: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(OpenSourceLicenses.header).font(.sora(.headline))
                    Text(OpenSourceLicenses.intro).font(.sora(.caption)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section {
                ForEach(OpenSourceLicenses.components) { c in
                    NavigationLink { OpenSourceLicenseText(component: c) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(c.name).font(.sora(.headline))
                                Spacer()
                                Text(c.version).font(.sora(.caption)).foregroundStyle(.secondary)
                            }
                            Text(c.license).font(.sora(.subheadline)).foregroundStyle(.secondary)
                            Text(c.copyright).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } footer: {
                Text("Tap a part for its source address and full licence text.\n\n" + OpenSourceLicenses.trademarks)
            }
        }
        .scrollContentBackground(.hidden)
        .background(TintedBackdrop(color: nil))
        .navigationTitle("Open-source licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct OpenSourceLicenseText: View {
    let component: OpenSourceComponent

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let link = URL(string: component.url) {
                    Link(component.url, destination: link).font(.sora(.subheadline))
                }
                ForEach(Array(component.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .background(TintedBackdrop(color: nil))
        .navigationTitle(component.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
