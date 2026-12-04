// SPDX-License-Identifier: MIT

import SwiftUI

/// What a row of a `FrozenNamesMatrix` belongs to: the title of a client or one of its ports.
public struct MatrixRowLook {
    let client: String?
    let isTitle: Bool
    let accent: Color?

    /// - Parameters:
    ///   - client: the name of the client; `accent`: its colour, nil for no bar.
    public init(client: String? = nil, isTitle: Bool = false, accent: Color? = nil) {
        self.client = client
        self.isTitle = isTitle
        self.accent = accent
    }
}

/// A matrix of ports and channels whose column of names and row of heads stay in place while the channels scroll under
/// them: the frozen panes of a spreadsheet. A hairline marks where the names end.
public struct FrozenNamesMatrix<Row: Identifiable, Title: View, Heads: View, Name: View, Cells: View>: View where Row.ID == String {
    private let rows: [Row]
    private let namesWidth: CGFloat
    private let cellsWidth: CGFloat
    private let headsHeight: CGFloat
    private let rowHeight: (Row) -> CGFloat
    private let owner: MatrixOwner?
    private let hover: MatrixHover?
    private let columnWidth: CGFloat
    private let look: (Row) -> MatrixRowLook
    private let title: Title
    private let heads: Heads
    private let name: (Row) -> Name
    private let cells: (Row) -> Cells
    @State private var scroll = MatrixScroll()
    @State private var window = ColumnWindow()

    /// - Parameters:
    ///   - cellsWidth: the width of all the channels together.
    ///   - rowHeight: the height of a row, the same for its name and for its cells.
    ///   - owner: the client of the application, on a first row of its own.
    ///   - hover: what lights the row and the column under the pointer, with the width of a column; the cells tell it
    ///     where the pointer is with `matrixPoint`, the heads read it with `matrixHeadLight`.
    ///   - look: what each row belongs to, for its bar and its light.
    ///   - title: what is above the names; `heads`: what is above the channels.
    public init(rows: [Row], namesWidth: CGFloat, cellsWidth: CGFloat, headsHeight: CGFloat,
                rowHeight: @escaping (Row) -> CGFloat, owner: MatrixOwner? = nil, hover: MatrixHover? = nil,
                columnWidth: CGFloat = 0, look: @escaping (Row) -> MatrixRowLook = { _ in MatrixRowLook() },
                @ViewBuilder title: () -> Title, @ViewBuilder heads: () -> Heads,
                @ViewBuilder name: @escaping (Row) -> Name, @ViewBuilder cells: @escaping (Row) -> Cells) {
        self.rows = rows
        self.namesWidth = namesWidth
        self.cellsWidth = cellsWidth
        self.headsHeight = headsHeight
        self.rowHeight = rowHeight
        self.owner = owner
        self.hover = hover
        self.columnWidth = columnWidth
        self.look = look
        self.title = title()
        self.heads = heads()
        self.name = name
        self.cells = cells
    }

    public var body: some View {
        GeometryReader { geometry in
            // What is left for the channels, beside the names and under the heads.
            let width = max(geometry.size.width - namesWidth, 0)
            let top = (owner == nil ? 0 : MatrixStyle.bandHeight) + headsHeight
            let height = max(geometry.size.height - top, 0)
            let content = rows.reduce(0) { $0 + rowHeight($1) }
            VStack(spacing: 0) {
                if let owner {
                    HStack(spacing: 0) {
                        MatrixOwnerCorner(owner, width: namesWidth)
                        MatrixOwnerStrip(owner, scroll: scroll, channelsWidth: cellsWidth, width: width)
                    }
                    // Above what has scrolled up under it, which would otherwise still take the clicks.
                    .contentShape(Rectangle())
                    .zIndex(1)
                }
                HStack(spacing: 0) {
                    title
                        .frame(width: namesWidth, height: headsHeight, alignment: .leading)
                        .contentShape(Rectangle())
                        .zIndex(1)
                    ScrollFollower(scroll: scroll, axis: .horizontal) {
                        heads.frame(width: cellsWidth, height: headsHeight, alignment: .leading)
                    }
                    .frame(width: width, alignment: .leading)
                    .clipped()
                }
                // Above the names that have scrolled up under it, which would otherwise still take the clicks.
                .contentShape(Rectangle())
                .zIndex(1)
                HStack(alignment: .top, spacing: 0) {
                    ScrollFollower(scroll: scroll, axis: .vertical) {
                        VStack(spacing: 0) {
                            ForEach(rows) { row in
                                styledName(row)
                            }
                        }
                    }
                    .frame(width: namesWidth, height: height, alignment: .top)
                    .clipped()
                    ScrollView([.horizontal, .vertical]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(rows) { row in
                                cells(row).frame(width: cellsWidth, height: rowHeight(row), alignment: .leading)
                                    .overlay(alignment: .top) { titleRule(look(row).isTitle) }
                            }
                        }
                        .frame(width: cellsWidth, alignment: .leading)
                        .overlay(alignment: .topLeading) { veil }
                        // The names and the heads are not scroll views: the wheel over them is handed to the channels.
                        .background(WheelBridge(namesWidth: namesWidth, headsHeight: top))
                        // At the top left, not centred in what is left.
                        .frame(minWidth: width, minHeight: height, alignment: .topLeading)
                    }
                    .onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { _, new in scroll.move(to: new) }
                    .onScrollGeometryChange(for: ClosedRange<CGFloat>.self) { ColumnWindow.span(around: $0.visibleRect) } action: { _, new in window.span = new }
                    .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
                    .frame(width: width, height: height)
                }
            }
            // The hairline between the names and the channels, from the title down to the last row.
            .overlay(alignment: .topLeading) {
                Rectangle().fill(Color.primary.opacity(0.12))
                    .frame(width: 0.5, height: top + min(content, height))
                    .offset(x: namesWidth)
                    .allowsHitTesting(false)
            }
        }
        .environment(window)
    }

    @ViewBuilder private func styledName(_ row: Row) -> some View {
        let look = look(row)
        let content = name(row).frame(width: namesWidth, height: rowHeight(row), alignment: .leading)
        Group {
            if let hover {
                content.matrixNameLight(hover, row: row.id, client: look.client, isTitle: look.isTitle)
            } else {
                content
            }
        }
        .matrixAccentBar(look.accent ?? .clear)
        .overlay(alignment: .top) { titleRule(look.isTitle) }
    }

    /// The rule above the title of a client.
    @ViewBuilder private func titleRule(_ isTitle: Bool) -> some View {
        if isTitle { Rectangle().fill(MatrixStyle.strongRule).frame(height: 1).allowsHitTesting(false) }
    }

    @ViewBuilder private var veil: some View {
        if let hover, columnWidth > 0 {
            MatrixHoverVeil(hover, rows: rows.map { ($0.id, rowHeight($0)) },
                            columns: Int((cellsWidth / columnWidth).rounded()), columnWidth: columnWidth)
        }
    }
}

/// The part of the channels that is in view, with a margin, in steps wide enough that scrolling rarely changes it.
@MainActor @Observable
final class ColumnWindow {
    var span: ClosedRange<CGFloat> = 0...2048

    nonisolated static func span(around visible: CGRect) -> ClosedRange<CGFloat> {
        let step: CGFloat = 80
        let from = max(((visible.minX - step) / step).rounded(.down) * step, 0)
        let to = ((visible.maxX + step) / step).rounded(.up) * step
        return from...max(to, from)
    }
}

/// The channels of a line of a `FrozenNamesMatrix`, its heads included: only those in view are built, the room of the
/// others is kept. With a hundred channels, building them all is what makes scrolling stutter.
public struct ColumnStrip<Cell: View>: View {
    private let count: Int
    private let width: CGFloat
    private let cell: (Int) -> Cell
    @Environment(ColumnWindow.self) private var window: ColumnWindow?

    /// - Parameter cell: the view of the channel at an index from 0 to `count - 1`; it is given the width of a column.
    public init(count: Int, width: CGFloat, @ViewBuilder cell: @escaping (Int) -> Cell) {
        self.count = count
        self.width = width
        self.cell = cell
    }

    private var shown: Range<Int> {
        guard let span = window?.span else { return 0..<count }
        let first = min(Int(span.lowerBound / width), count)
        let end = min(Int((span.upperBound / width).rounded(.up)), count)
        return first..<max(end, first)
    }

    public var body: some View {
        let shown = shown
        HStack(spacing: 0) {
            Color.clear.frame(width: CGFloat(shown.lowerBound) * width, height: 1)
            ForEach(shown, id: \.self) { index in
                cell(index).frame(width: width)
            }
        }
        .frame(width: CGFloat(count) * width, alignment: .leading)
    }
}
