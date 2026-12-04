// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI

// The look the connection matrices of the collection share: the application's own client on the first row, a bar in the
// colour of each client, the title of a client, and what is lit under the pointer.

/// The measures and colours of a matrix.
public enum MatrixStyle {
    /// The rules that separate the blocks of a matrix.
    public static let strongRule = Color.primary.opacity(0.22)
    /// The height of the row of the application's own client.
    public static let bandHeight: CGFloat = 46
    /// The height of the title of a client.
    public static let clientHeight: CGFloat = 46
    /// The side of the badge of a client, that of the application's own one included.
    public static let badgeSize: CGFloat = 30

    /// The colour of a client: the main colour of the icon of its application when there is one, else that of its badge.
    @MainActor
    public static func accent(client: String, isCapture: Bool = false, isPlayback: Bool = false, bundleID: String? = nil) -> Color {
        if let bundleID, let rgb = AppIcons.accent(forBundleID: bundleID) { return rgb.color }
        return BadgeStyle(client: client, kind: isCapture ? .capture : isPlayback ? .playback : .client).bottom.color
    }
}

/// The client of the application in the JACK graph, which the channels of a matrix belong to.
public struct MatrixOwner: Equatable, Sendable {
    public let name: String
    /// What it offers, as JackMate writes it: "2in", "4out".
    public let detail: String
    /// The accent of the application, as the lit points of its matrix: the colour of its line.
    public let color: Color

    public init(name: String, detail: String, color: Color) {
        self.name = name
        self.detail = detail
        self.color = color
    }
}

/// On the first row, above the names: the icon of the application, right against the first channel. A program with no
/// icon of its own keeps the badge of its client.
public struct MatrixOwnerCorner: View {
    private let owner: MatrixOwner
    private let width: CGFloat

    public init(_ owner: MatrixOwner, width: CGFloat) {
        self.owner = owner
        self.width = width
    }

    /// The icon of the running application, nil when its bundle declares none. It is read from the bundle: macOS puts a rim
    /// around `applicationIconImage` and the icons of the Finder, which blurs a badge this small. A hairline in the accent
    /// of the application takes its place, so that the dark square does not melt into a dark page.
    @MainActor private static let appIcon: NSImage? = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String)
        .flatMap { Bundle.main.image(forResource: $0) }

    @ViewBuilder private var badge: some View {
        if let icon = Self.appIcon {
            // Sized and inflated as the icons of the other applications are in `BadgeView`.
            // The icons of the collection are a square of 824 with corners of 185, in the middle of 1024.
            let unit = MatrixStyle.badgeSize * 1.2 / 1024
            Image(nsImage: icon).resizable().scaledToFit()
                .frame(width: MatrixStyle.badgeSize, height: MatrixStyle.badgeSize)
                .scaleEffect(1.2)
                .overlay {
                    RoundedRectangle(cornerRadius: 185 * unit, style: .continuous)
                        .strokeBorder(owner.color.opacity(0.55), lineWidth: 0.5)
                        .frame(width: 824 * unit, height: 824 * unit)
                }
                .accessibilityHidden(true)
        } else {
            BadgeView(client: owner.name, size: MatrixStyle.badgeSize)
        }
    }

    public var body: some View {
        badge
            .padding(.trailing, 12)
            .frame(width: width, height: MatrixStyle.bandHeight, alignment: .trailing)
            .overlay(alignment: .bottom) { Rectangle().fill(MatrixStyle.strongRule).frame(height: 1) }
    }
}

/// On the first row, above the channels: the name of the application's client, which stays at the start of the channels,
/// over a line in the accent of the application, which follows them.
public struct MatrixOwnerStrip: View {
    private let owner: MatrixOwner
    private let scroll: MatrixScroll
    private let channelsWidth: CGFloat
    private let width: CGFloat

    /// - Parameters:
    ///   - channelsWidth: the width of all the channels together; `width`: what is in view of the row.
    public init(_ owner: MatrixOwner, scroll: MatrixScroll, channelsWidth: CGFloat, width: CGFloat) {
        self.owner = owner
        self.scroll = scroll
        self.channelsWidth = channelsWidth
        self.width = width
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            ScrollFollower(scroll: scroll, axis: .horizontal) {
                Rectangle().fill(owner.color)
                    .frame(width: channelsWidth, height: 3)
                    .frame(height: MatrixStyle.bandHeight, alignment: .bottom)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: owner.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(verbatim: owner.detail)
                    .font(.system(.caption, design: .rounded)).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.leading, 2)
            .frame(height: MatrixStyle.bandHeight, alignment: .center)
        }
        .frame(width: width, height: MatrixStyle.bandHeight, alignment: .topLeading)
        .background(alignment: .bottom) { Rectangle().fill(MatrixStyle.strongRule).frame(height: 1) }
        .clipped()
        .accessibilityElement(children: .combine)
    }
}

/// The title of a client in a matrix, as the section headers of Finder's list view: no filled bar, a disclosure chevron,
/// the badge and the name over what the client offers. Under the pointer only the chevron brightens.
public struct MatrixClientHeader: View {
    private let client: String
    private let title: String
    private let detail: Text
    private let isCapture: Bool
    private let isPlayback: Bool
    private let isJackMoebiusMaster: Bool
    private let bundleID: String?
    private let isAbsent: Bool
    private let isCollapsed: Bool
    private let state: Text
    private let toggle: () -> Void
    @State private var isHovered = false

    /// - Parameters:
    ///   - client: the name of the client in JACK; `title`: what is written for it, if it is not that name.
    ///   - detail: what the client offers ("4out"), or that it is absent.
    ///   - state: whether it is folded, in the words of the application, for VoiceOver.
    public init(client: String, title: String? = nil, detail: Text, isCapture: Bool = false, isPlayback: Bool = false,
                isJackMoebiusMaster: Bool = false, bundleID: String? = nil, isAbsent: Bool = false, isCollapsed: Bool,
                state: Text, toggle: @escaping () -> Void) {
        self.client = client
        self.title = title ?? client
        self.detail = detail
        self.isCapture = isCapture
        self.isPlayback = isPlayback
        self.isJackMoebiusMaster = isJackMoebiusMaster
        self.bundleID = bundleID
        self.isAbsent = isAbsent
        self.isCollapsed = isCollapsed
        self.state = state
        self.toggle = toggle
    }

    public var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isHovered ? Color.primary : Color.secondary)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .frame(width: 12)
                BadgeView(client: client, isCapture: isCapture, isPlayback: isPlayback,
                          isJackMoebiusMaster: isJackMoebiusMaster, size: MatrixStyle.badgeSize, bundleID: bundleID)
                    .opacity(isAbsent ? 0.45 : 1)
                // Same layout as the boxes of the JackMate patchbay: the name, then what the client offers.
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    detail.font(.system(.caption, design: .rounded)).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(state)
    }
}

extension View {
    /// The bar in the colour of a client, which closes the column of names against the first channel.
    public func matrixAccentBar(_ color: Color) -> some View {
        overlay(alignment: .trailing) { Rectangle().fill(color).frame(width: 3) }
    }

    /// Lights a row of the column of names when the pointer is on it, or on one of the ports of the client for a title.
    public func matrixNameLight(_ hover: MatrixHover, row: String, client: String?, isTitle: Bool) -> some View {
        background {
            HoverReader(hover) { h in
                let lit = isTitle ? client != nil && h.client == client : h.row == row
                Color.primary.opacity(lit ? (isTitle ? 0.06 : 0.11) : 0).animation(.easeOut(duration: 0.15), value: lit)
            }
        }
    }

    /// Tells the matrix that the pointer is on this point: its row and its column are lit.
    public func matrixPoint(_ hover: MatrixHover, row: String, client: String, column: Int) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { hover.set(row: row, client: client, column: column) }
                else { hover.clear(row: row, column: column) }
            }
    }

    /// Lights the head of a channel when the pointer is on its column.
    public func matrixHeadLight(_ hover: MatrixHover, column: Int) -> some View {
        modifier(MatrixHeadLight(hover: hover, column: column))
    }
}

private struct MatrixHeadLight: ViewModifier {
    let hover: MatrixHover
    let column: Int

    func body(content: Content) -> some View {
        HoverReader(hover) { h in
            let lit = h.column == column
            content
                .scaleEffect(lit ? 1.15 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(lit ? 0.07 : 0))
                .animation(.easeOut(duration: 0.15), value: lit)
        }
    }
}

/// A faint veil over the row and the column of the point under the pointer.
public struct MatrixHoverVeil: View {
    private let hover: MatrixHover
    private let rows: [String: (y: CGFloat, height: CGFloat)]
    private let height: CGFloat
    private let columns: Int
    private let columnWidth: CGFloat

    /// - Parameter rows: the rows from the top, each with the identifier given to `matrixPoint` and its height.
    public init(_ hover: MatrixHover, rows: [(id: String, height: CGFloat)], columns: Int, columnWidth: CGFloat) {
        var places: [String: (y: CGFloat, height: CGFloat)] = [:]
        var y: CGFloat = 0
        for row in rows {
            places[row.id] = (y, row.height)
            y += row.height
        }
        self.hover = hover
        self.rows = places
        self.height = y
        self.columns = columns
        self.columnWidth = columnWidth
    }

    public var body: some View {
        HoverReader(hover) { h in
            ZStack(alignment: .topLeading) {
                if let id = h.row, let row = rows[id] {
                    Rectangle().fill(Color.primary.opacity(0.05))
                        .frame(width: CGFloat(columns) * columnWidth, height: row.height).offset(y: row.y)
                }
                if let c = h.column, c < columns {
                    Rectangle().fill(Color.primary.opacity(0.05))
                        .frame(width: columnWidth, height: height).offset(x: CGFloat(c) * columnWidth)
                }
            }
            .animation(.easeOut(duration: 0.12), value: h.row)
            .animation(.easeOut(duration: 0.12), value: h.column)
            .allowsHitTesting(false)
        }
    }
}
