import JGDesign
import SwiftUI

/// The card at the bottom of the window while files convert: the file, "3 of 12 · 45 % · 0:42 left · 5 more
/// waiting", the bar and Stop Converting (WIN-091).
struct ConvertProgressCard: View {
    let converter: ConvertModel

    var body: some View {
        if let running = converter.running {
            HStack(spacing: JGSpacing.m) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(JGColor.accentText)
                VStack(alignment: .leading, spacing: JGSpacing.xxs) {
                    Text(String(
                        localized: "Converting “\(running.job.file.url.lastPathComponent)”…",
                        comment: "Convert progress card; the argument is the file"
                    ))
                    .jgTextStyle(.body)
                    .foregroundStyle(JGColor.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Text(verbatim: detail(running))
                        .jgTextStyle(.mono)
                        .foregroundStyle(JGColor.textSecondary)
                }
                ProgressView(value: running.progress)
                    .tint(JGColor.accent)
                    .frame(width: JGMetrics.sidebarWidth / 2)
                Button { converter.stop() } label: { Text("Stop Converting", comment: "Convert progress card: stops the run") }
                    .buttonStyle(.jg(.secondary))
            }
            .padding(JGSpacing.m)
            .jgPanelBackground(JGColor.bgRaised, in: JGShape(.large))
            .overlay(JGShape(.large).strokeBorder(JGColor.lineHair, lineWidth: JGMetrics.outlineWidth))
        }
    }

    private func detail(_ running: ConvertModel.Running) -> String {
        var parts: [String] = []
        if running.total > 1 {
            parts.append(String(localized: "\(running.number) of \(running.total)", comment: "Convert progress: which file of how many"))
        }
        parts.append("\(Int(running.progress * 100)) %")
        if let left = converter.secondsLeft {
            parts.append(String(
                localized: "\(Duration.seconds(left.rounded()).formatted(.time(pattern: .minuteSecond))) left",
                comment: "Convert progress: time left for the file"
            ))
        }
        if !converter.waiting.isEmpty {
            parts.append(String(localized: "\(converter.waiting.count) more waiting", comment: "Convert progress: files queued"))
        }
        return parts.joined(separator: " · ")
    }
}
