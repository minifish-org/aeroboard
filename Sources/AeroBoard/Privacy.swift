import SwiftUI

/// The same text can be hosted on the support site. Bundle it for offline use.
struct PrivacyButton: View {
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Text("Privacy policy").font(.label(15)).frame(minHeight: 44)
        }
        .buttonStyle(Press()).foregroundStyle(Color.pine)
        .accessibilityIdentifier("Privacy policy")
        .sheet(isPresented: $showing) {
            Policy()
        }
    }
}

private struct Policy: View {
    @Environment(\.dismiss) private var dismiss
    @State private var paragraphs: [String] = []

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Privacy policy").font(.display(25)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Done").font(.label(17)).frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(Press()).foregroundStyle(Color.pine).keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("Close privacy")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    ForEach(paragraphs, id: \.self) { paragraph in
                        let lines = paragraph.split(separator: "\n", maxSplits: 1)
                        if let title = lines.first {
                            Text(title).font(.label(18)).foregroundStyle(Color.pine).accessibilityAddTraits(.isHeader)
                        }
                        if lines.count == 2 {
                            Text(lines[1]).font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        #if os(macOS)
            .frame(width: 445, height: 505)
        #endif
        .task { paragraphs = await Self.load() }
    }

    private nonisolated static func load() async -> [String] {
        let resource = Bundle.main.preferredLocalizations.first == "zh-Hans" ? "Privacy-zh-Hans" : "Privacy"
        guard let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [String(localized: "See App Support on AeroBoard’s App Store page.")] }
        return text.components(separatedBy: "\n\n")
    }
}
