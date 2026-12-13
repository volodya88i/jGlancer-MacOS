import AppKit
import JGDesign
import SwiftUI

/// The sidebar's fold at one moment (D-128). `openness` 0 is the strip, 1 the unfolded sidebar (the spring may pass 1 a
/// little). Everything that moves while the sidebar folds is drawn from it: the panel's width, each icon's place, the
/// names' opacity, the height of the rows only the unfolded sidebar has. So every part keeps time with the others, and
/// a fold that turns back half-way simply runs back.
struct SidebarMorph: Equatable {
    var openness: Double = 1
    /// Folding toward the strip, or folded: what only the unfolded sidebar shows takes no clicks.
    var isFolded = false
    /// The subfolders and the pinned folders are there; they are left out once the strip has settled.
    var hasOpenRows = true

    /// `openness` within 0 … 1.
    var progress: CGFloat {
        CGFloat(min(max(openness, 0), 1))
    }

    /// Names, section titles, counts, chevrons and the + buttons: they come in late while the sidebar unfolds and go
    /// early while it folds, so they never crowd the moving icons.
    var labels: Double {
        Self.smoothstep(0.45, 0.9, progress)
    }

    /// The rows that close with the fold (the pinned folders, subfolders): they show only once nearly open, so a row
    /// cut through by its closing height is never seen.
    var foldAway: Double {
        Self.smoothstep(0.65, 1, progress)
    }

    /// What only the strip shows (Show Sidebar, the albums' line, the top bar running on over the strip).
    var stripOnly: Double {
        1 - Self.smoothstep(0, 0.35, progress)
    }

    /// The value at the strip (`strip`) or unfolded (`open`), and in between while folding.
    func mix(_ strip: CGFloat, _ open: CGFloat) -> CGFloat {
        strip + (open - strip) * progress
    }

    private static func smoothstep(_ from: CGFloat, _ to: CGFloat, _ value: CGFloat) -> Double {
        let along = min(max((value - from) / (to - from), 0), 1)
        return Double(along * along * (3 - 2 * along))
    }
}

/// Where the strip puts its icons: centred in its rows (the strip less the rows' side padding).
enum SidebarStripGeometry {
    static let rowWidth = JGMetrics.sidebarStripWidth - 2 * JGSpacing.xs
    static let iconInset = (rowWidth - JGMetrics.sidebarIconBox) / 2
    /// A disclosure chevron's column in a folder row.
    static let chevronWidth = JGSpacing.m + JGSpacing.xxs
}

extension EnvironmentValues {
    /// A sidebar row's width when unfolded (the panel's content is laid out at it also while folded, D-128).
    @Entry var sidebarRowWidth: CGFloat = JGMetrics.sidebarWidth - 2 * JGSpacing.xs
    /// The sidebar's fold now (D-128).
    @Entry var sidebarMorph = SidebarMorph()
}

/// What fades with the fold: the names and the rest of the unfolded sidebar (`labels`), or what only the strip shows
/// (`stripOnly`). Each takes clicks only where it belongs.
struct SidebarFade: ViewModifier {
    enum Part {
        case labels, stripOnly
    }

    let part: Part
    @Environment(\.sidebarMorph) private var morph

    func body(content: Content) -> some View {
        content
            .opacity(part == .labels ? morph.labels : morph.stripOnly)
            .allowsHitTesting(part == .labels ? !morph.isFolded : morph.isFolded)
    }
}

/// Rows the strip has not (the pinned folders, subfolders): their height closes with the fold and they fade, so the rows
/// under them glide up instead of jumping.
private struct SidebarFoldAway: ViewModifier {
    @Environment(\.sidebarMorph) private var morph

    func body(content: Content) -> some View {
        HeightFraction(fraction: morph.progress) {
            content
        }
        .clipped()
        .opacity(morph.foldAway)
        .allowsHitTesting(!morph.isFolded)
    }
}

/// Its content at its own height, shown `fraction` of that high from the top.
private struct HeightFraction: Layout {
    var fraction: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: size.height * fraction)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard let child = subviews.first else { return }
        let height = child.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
        child.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
    }
}

/// As wide as the strip or the unfolded rows, and in between while folding.
private struct SidebarMorphWidth: ViewModifier {
    let strip: CGFloat
    let open: CGFloat
    @Environment(\.sidebarMorph) private var morph

    func body(content: Content) -> some View {
        content.frame(width: morph.mix(strip, open), alignment: .leading)
    }
}

extension View {
    func sidebarFade(_ part: SidebarFade.Part) -> some View {
        modifier(SidebarFade(part: part))
    }

    /// A part the strip has not: it closes with the fold.
    func sidebarFoldAway() -> some View {
        modifier(SidebarFoldAway())
    }

    /// The width `strip` on the strip, `open` unfolded.
    func sidebarMorphWidth(strip: CGFloat, open: CGFloat) -> some View {
        modifier(SidebarMorphWidth(strip: strip, open: open))
    }
}

/// A row the strip also has (a library folder, an album, the Trash): the icon glides between the strip's middle and its
/// place in the unfolded row, the row's highlight narrows to a square round it, the name follows the icon and fades.
struct SidebarStripRow<Icon: View, Label: View>: View {
    /// Where the icon stands in the unfolded row, from the row's leading edge.
    let iconLeading: CGFloat
    /// The gap between the icon and the name.
    var labelGap = JGSpacing.xxs
    let isSelected: Bool
    var isDropTarget = false
    /// The fill under the row when it is neither selected nor a drop target.
    var fill = JGColor.bgPanel
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let label: () -> Label
    @Environment(\.sidebarRowWidth) private var rowWidth
    @Environment(\.sidebarMorph) private var morph

    var body: some View {
        let iconX = morph.mix(SidebarStripGeometry.iconInset, iconLeading)
        let labelX = iconX + JGMetrics.sidebarIconBox + labelGap
        ZStack(alignment: .leading) {
            icon()
                .offset(x: iconX)
            label()
                .frame(width: max(rowWidth - iconLeading - JGMetrics.sidebarIconBox - labelGap - JGSpacing.xs, 0), alignment: .leading)
                .offset(x: labelX)
                .sidebarFade(.labels)
        }
        .frame(width: morph.mix(SidebarStripGeometry.rowWidth, rowWidth), height: JGMetrics.controlHeightCompact, alignment: .leading)
        .background(isSelected ? JGColor.bgRaised : fill, in: JGShape(.medium))
        .jgDropMark(isDropTarget, in: JGShape(.medium))
        .contentShape(JGShape(.medium))
    }
}

/// One sidebar row: disclosure chevron, folder or disk icon (a library folder's own one, D-129), name, offline mark.
/// A library folder is a strip row (D-128); a subfolder folds away: its height closes with the sidebar and it fades.
struct FolderRowView: View {
    let name: String
    let depth: Int
    let icon: FolderIconImage?
    let isRoot: Bool
    let hasChildren: Bool
    let isExpanded: Bool
    let isSelected: Bool
    let isOffline: Bool
    let isDropTarget: Bool
    let toggle: () -> Void
    @Environment(\.sidebarMorph) private var morph
    @Environment(\.sidebarRowWidth) private var rowWidth

    var body: some View {
        Group {
            if isRoot {
                SidebarStripRow(
                    iconLeading: leading + SidebarStripGeometry.chevronWidth,
                    isSelected: isSelected,
                    isDropTarget: isDropTarget
                ) {
                    FolderIconView(icon: icon, fallback: "externaldrive", isSelected: isSelected)
                } label: {
                    label
                }
                .overlay(alignment: .leading) {
                    disclosure
                        .offset(x: leading)
                        .sidebarFade(.labels)
                }
            } else {
                subfolder
            }
        }
        .help(morph.isFolded ? Text(verbatim: name) : Text(verbatim: ""))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
    }

    /// A subfolder: laid out unfolded all the time; folding closes its height and fades it.
    private var subfolder: some View {
        HStack(spacing: 0) {
            disclosure
            FolderIconView(icon: icon, fallback: "folder", isSelected: isSelected)
            label
                .padding(.leading, JGSpacing.xxs)
            Spacer(minLength: 0)
        }
        .padding(.leading, leading)
        .frame(width: rowWidth, height: JGMetrics.controlHeightCompact)
        .background(isSelected ? JGColor.bgRaised : JGColor.bgPanel, in: JGShape(.medium))
        .jgDropMark(isDropTarget, in: JGShape(.medium))
        .contentShape(JGShape(.medium))
        .sidebarFoldAway()
    }

    private var leading: CGFloat {
        JGSpacing.xs + CGFloat(depth) * JGSpacing.s
    }

    private var label: some View {
        HStack(spacing: JGSpacing.xxs) {
            Text(verbatim: name)
                .jgTextStyle(.body)
                .foregroundStyle(isOffline ? JGColor.textTertiary : (isSelected ? JGColor.textPrimary : JGColor.textSecondary))
                .lineLimit(1)
                .truncationMode(.middle)
            if isOffline {
                Text("Offline", comment: "A library folder whose disk is not available")
                    .jgTextStyle(.label)
                    .foregroundStyle(JGColor.textTertiary)
            }
        }
    }

    private var disclosure: some View {
        Group {
            if hasChildren {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .onTapGesture(perform: toggle)
                    .accessibilityLabel(isExpanded ? Text("Collapse") : Text("Expand"))
            } else {
                Color.clear
            }
        }
        .font(.system(size: JGTextStyle.mono.size, weight: .semibold))
        .foregroundStyle(JGColor.textTertiary)
        .frame(width: JGSpacing.m, height: JGMetrics.controlHeightCompact)
        .frame(width: SidebarStripGeometry.chevronWidth, alignment: .leading)
    }
}

/// The Trash at the bottom of the sidebar: drop tiles (or files from Finder) on it to move them to the Trash
/// (undoable); a click shows the Trash in Finder. On the strip: the icon alone.
struct TrashRow: View {
    let model: LibraryModel
    @State private var isTargeted = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash", isDirectory: true))
        } label: {
            SidebarStripRow(iconLeading: JGSpacing.xs, isSelected: false, fill: isTargeted ? JGColor.bgRaised : JGColor.bgPanel) {
                Image(systemName: isTargeted ? "trash.fill" : "trash")
                    .font(.system(size: JGTextStyle.body.size))
                    .foregroundStyle(isTargeted ? JGColor.textPrimary : JGColor.textSecondary)
                    .frame(width: JGMetrics.sidebarIconBox)
            } label: {
                Text("Trash", comment: "Sidebar: the system Trash")
                    .jgTextStyle(.body)
                    .foregroundStyle(isTargeted ? JGColor.textPrimary : JGColor.textSecondary)
                    .lineLimit(1)
            }
            .overlay {
                if isTargeted {
                    JGShape(.medium).strokeBorder(JGColor.danger, lineWidth: JGMetrics.selectionEdgeWidth)
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JGSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(Text("Show the Trash in Finder; drop files here to move them to the Trash", comment: "Sidebar Trash tooltip"))
        .accessibilityLabel(Text("Trash", comment: "Sidebar: the system Trash"))
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            Task {
                let urls = await FolderPicker.urls(from: providers)
                model.onTrashFiles?(urls)
            }
            return true
        }
    }
}
