// SPDX-License-Identifier: GPL-3.0-or-later

import AppearanceKit
import JackBridge
import JConvolverKit
import MatrixKit
import SwiftUI

/// The channels of jconvolver connected to the ports of the other JACK clients. The columns are the channels of the program,
/// the rows are the ports of the other clients, grouped by client. A channel can have several ports: the configuration file
/// lists them, and jconvolver (with the 0004 patch) connects them all when it starts.
struct ConnectionsView: View {
    @Environment(\.appAccentColor) private var accent
    @Environment(AppModel.self) private var model
    @State private var collapsed: Set<String> = []
    @State private var hover = MatrixHover()

    private static let nameWidth: CGFloat = 230, cellWidth: CGFloat = 44, headsHeight: CGFloat = 44

    var body: some View {
        if model.wiringSource == nil {
            SettingsPage {
                Text("Connexions").font(.title2).fontWeight(.semibold)
                Text("Aucune configuration ouverte.").foregroundStyle(.secondary)
            }
        } else {
            content
        }
    }

    private var side: PortSide { model.connectionSide }

    private var content: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Connexions").font(.title2).fontWeight(.semibold)
                Text("Chaque voie de jconvolver se relie à des ports d'autres applications.").font(.callout).foregroundStyle(.secondary)
            }
            if model.isLocked, model.mode == .realTime {
                // The only thing that is changed while the engine runs: made in JACK at once, the file is not touched.
                Label("Moteur en cours d'exécution : les branchements s'appliquent tout de suite à JACK, sans modifier le fichier de configuration. À l'arrêt, vous pourrez les y reporter.",
                      systemImage: "arrow.left.arrow.right")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            // The two ways are two tabs laid out as the system does (the tabs centred over a box), but drawn here: the tab view of
            // macOS keeps the accent of the system and ignores the one of the application.
            VStack(spacing: 0) {
                GlassTabs(selection: $model.connectionSide, items: [(.input, String(localized: "Entrées")), (.output, String(localized: "Sorties"))])
                    .padding(.top, 12).padding(.horizontal, 12)
                tab(side)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { model.jack.refresh() }
    }

    /// One way: what it is, the menu to start again, the matrix and what it says.
    private func tab(_ way: PortSide) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(way == .input ? "De JACK vers jconvolver" : "De jconvolver vers JACK").font(.callout).foregroundStyle(.secondary)
                InfoButton(text: "Une voie peut avoir plusieurs ports ; leurs signaux s'additionnent. Le fichier de configuration les écrit sur la ligne de la voie : le jconvolver livré avec cette application les connecte tous, une autre version ne connecte que le premier. Les connexions que vous faites ailleurs (patchbay) ne sont ni montrées ni modifiées ici.")
                Spacer()
                Menu("Réinitialiser") {
                    Button("Effacer tous les branchements") { model.clearWires(way) }
                    Button(way == .input ? "Revenir à l'entrée système" : "Revenir à la sortie système") { model.wireToSoundCard(way) }
                        .disabled((way == .input ? model.jack.capturePorts : model.jack.playbackPorts).isEmpty)
                }
                .fixedSize()
                .help("Efface les branchements, ou remet chaque voie sur le port du même numéro de la carte son.")
            }
            // With the absent ports to show, the matrix has no room for what is said about the graph: it goes above it.
            if let graphNote, !lines.isEmpty {
                Text(graphNote).font(.callout).foregroundStyle(.secondary)
            }
            matrix.frame(maxHeight: .infinity).blockBackground()
            hint
        }
        .padding(16)
    }

    // MARK: The matrix

    private var channels: [Int] { Array(0..<((side == .input ? model.wiringSource?.inputCount : model.wiringSource?.outputCount) ?? 0)) }

    /// The clients of the other side, except this engine itself, and only while it runs (before that it has no client: one that has the name of the file
    /// belongs to another engine, which is one to connect to: a chain of convolutions is a thing to do).
    private var clients: [JackPortClient] {
        (side == .input ? model.jack.sources : model.jack.destinations).filter { !model.isOwnClient($0.name) }
    }

    /// Ports the file connects to that are not in the graph (the other application is not running, or JACK is not).
    private var absentPorts: [String] {
        let known = Set(clients.flatMap { c in c.ports.map { c.fullName(of: $0) } })
        let named = channels.flatMap { model.wiringSource?.connections(side, $0) ?? [] }
        return Array(Set(named).subtracting(known)).sorted()
    }

    /// A row of the matrix: a client that can be closed, the head of the ports that are absent, or a port.
    private enum Line: Identifiable {
        case client(JackPortClient)
        case absent
        /// `client` is nil for a port that is absent.
        case port(name: String, full: String, client: JackPortClient?)

        var id: String {
            switch self {
            case .client(let client): "client " + client.name
            case .absent: "absent"
            case .port(_, let full, let client): (client == nil ? "absent " : "port ") + full
            }
        }

        var height: CGFloat {
            switch self {
            case .client: MatrixStyle.clientHeight
            // Both its lines can take two in the longer languages.
            case .absent: 62
            case .port: 31
            }
        }
    }

    private var lines: [Line] {
        var lines: [Line] = []
        for client in clients {
            lines.append(.client(client))
            if !collapsed.contains(client.name) {
                lines += client.ports.map { .port(name: $0, full: client.fullName(of: $0), client: client) }
            }
        }
        if !absentPorts.isEmpty {
            lines.append(.absent)
            lines += absentPorts.map { .port(name: $0, full: $0, client: nil) }
        }
        return lines
    }

    /// Why no other application shows, if none does.
    private var graphNote: LocalizedStringKey? {
        if !model.jack.isConnected { return "JACK n'est pas démarré : les ports des autres applications apparaîtront dès qu'il l'est." }
        guard clients.isEmpty else { return nil }
        return side == .input ? "Aucune sortie audio dans le graphe JACK." : "Aucune entrée audio dans le graphe JACK."
    }

    /// The column of the ports stays in place while the channels scroll beside it.
    private var matrix: some View {
        FrozenNamesMatrix(rows: lines, namesWidth: Self.nameWidth, cellsWidth: Self.cellWidth * CGFloat(channels.count),
                          headsHeight: Self.headsHeight, rowHeight: { $0.height },
                          owner: MatrixOwner(name: model.ownClientName, detail: "\(channels.count)" + (side == .input ? "in" : "out"), color: accent),
                          hover: hover, columnWidth: Self.cellWidth, look: look) {
            Text(side == .input ? "Ports JACK de source" : "Ports JACK de destination").font(.callout).foregroundStyle(.secondary)
                .padding(.leading, 14)
        } heads: {
            heads
        } name: { line in
            name(of: line)
        } cells: { line in
            cells(of: line)
        }
        .overlay(alignment: .topLeading) {
            if let graphNote, lines.isEmpty {
                Text(graphNote).font(.callout).foregroundStyle(.secondary).padding(14).padding(.top, MatrixStyle.bandHeight + Self.headsHeight)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .id(side)
    }

    private var heads: some View {
        ColumnStrip(count: channels.count, width: Self.cellWidth) { index in
            let name = model.wiringSource?.portName(side, index) ?? ""
            VStack(spacing: 2) {
                ChannelNumber(number: index + 1, warns: model.wiringSource?.connections(side, index).isEmpty ?? true)
                Text(verbatim: name).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(name)
            }
            .matrixHeadLight(hover, column: index)
        }
    }

    private func accent(of client: JackPortClient) -> Color {
        MatrixStyle.accent(client: client.name, isCapture: side == .input && client.isSystem,
                           isPlayback: side == .output && client.isSystem, bundleID: client.bundleID)
    }

    private func look(of line: Line) -> MatrixRowLook {
        switch line {
        case .client(let client): MatrixRowLook(client: client.name, isTitle: true, accent: accent(of: client))
        case .absent: MatrixRowLook(isTitle: true)
        case .port(_, _, let client): MatrixRowLook(client: client?.name, accent: client.map(accent))
        }
    }

    private func toggle(_ client: JackPortClient) {
        if collapsed.contains(client.name) { collapsed.remove(client.name) } else { collapsed.insert(client.name) }
    }

    /// The part of a row that stays on the left.
    @ViewBuilder private func name(of line: Line) -> some View {
        switch line {
        case .client(let client):
            MatrixClientHeader(client: client.name, title: displayName(client),
                               detail: Text(verbatim: "\(client.ports.count)" + (side == .input ? "out" : "in")),
                               isCapture: side == .input && client.isSystem, isPlayback: side == .output && client.isSystem,
                               isJackMoebiusMaster: client.isJackMoebiusMaster, bundleID: client.bundleID,
                               isCollapsed: collapsed.contains(client.name),
                               state: collapsed.contains(client.name) ? Text("replié") : Text("déplié")) { toggle(client) }
            .help(displayName(client))
        case .absent:
            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle").foregroundStyle(.secondary).frame(width: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Absents du graphe JACK").fontWeight(.semibold)
                    Text("Ports du fichier dont l'application ne tourne pas").font(.caption).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .port(let name, let full, _):
            VStack(spacing: 0) {
                Divider()
                Text(verbatim: name).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
                    .padding(.leading, 30).padding(.trailing, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .help(full)
            }
        }
    }

    /// The part of a row that scrolls with the channels.
    @ViewBuilder private func cells(of line: Line) -> some View {
        switch line {
        case .client(let client):
            // The whole line opens and closes the client.
            Color.clear.contentShape(Rectangle()).onTapGesture { toggle(client) }
        case .absent:
            Color.clear
        case .port(_, let full, let client):
            VStack(spacing: 0) {
                Divider()
                ColumnStrip(count: channels.count, width: Self.cellWidth) { index in
                    WireLED(isOn: model.wiringSource?.connections(side, index).contains(full) ?? false) {
                        model.toggleWire(side, channel: index, port: full)
                    }
                    .matrixPoint(hover, row: line.id, client: client?.name ?? "", column: index)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func displayName(_ client: JackPortClient) -> String {
        guard client.isSystem else { return client.name }
        return side == .input ? "system (capture)" : "system (playback)"
    }

    // MARK: What it says

    private var hint: some View {
        let loose = model.unconnected(side)
        let list = loose.map(String.init).joined(separator: ", ")
        let base: Text
        if loose.isEmpty {
            base = Text("Toutes les voies sont branchées.")
        } else if side == .input {
            base = loose.count == 1 ? Text("Voie \(list) : aucune source branchée, l'entrée restera silencieuse.")
                                    : Text("Voies \(list) : aucune source branchée, les entrées resteront silencieuses.")
        } else {
            base = loose.count == 1 ? Text("Voie \(list) : aucune destination branchée.") : Text("Voies \(list) : aucune destination branchée.")
        }
        let summed = side == .output && !(model.wiringSource?.summedDestinations.isEmpty ?? true)
        let mixed = side == .input ? (model.wiringSource?.mixedInputs ?? []).map { $0 + 1 } : []
        var text = base + (summed ? Text(" ") + Text("Un port qui reçoit plusieurs sorties les additionne.") : Text(verbatim: ""))
        if !mixed.isEmpty {
            let list = mixed.map(String.init).joined(separator: ", ")
            text = text + Text(" ") + (mixed.count == 1 ? Text("Entrée \(list) : plusieurs sources, leurs signaux s'additionnent.")
                                                          : Text("Entrées \(list) : plusieurs sources, leurs signaux s'additionnent."))
        }
        return text.font(.callout).foregroundStyle(loose.isEmpty ? Color.secondary : .orange)
    }
}

/// A point of the matrix, lit in the accent of the application. Drawn flat on every system: Liquid Glass tinted with the accent
/// would read as grey, and the lit point must show the accent.
struct WireLED: View {
    let isOn: Bool
    let action: () -> Void
    @Environment(\.appAccentColor) private var accent
    @Environment(\.colorScheme) private var scheme
    @State private var isHovered = false

    private var fill: Color { isOn ? accent : (scheme == .dark ? .ledOffFill : Color(white: 0, opacity: 0.07)) }
    private var outline: Color {
        if isOn { return accent.opacity(isHovered ? 0.9 : 0.5) }
        let base = scheme == .dark ? Color.white : Color.black
        return base.opacity(isHovered ? 0.35 : (scheme == .dark ? 0.06 : 0.14))
    }

    var body: some View {
        Button(action: action) {
            Circle().fill(fill).overlay(Circle().strokeBorder(outline, lineWidth: 1)).frame(width: 16, height: 16)
                .shadow(color: isOn ? accent.opacity(isHovered ? 0.8 : 0.55) : .clear, radius: isHovered ? 5 : 4)
                .scaleEffect(isHovered ? 1.2 : 1)
                .frame(width: 44, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(.spring(duration: 0.2, bounce: 0.35)) { isHovered = hovering } }
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? Text("activé") : Text("désactivé"))
    }
}

/// The number of a channel, in a disc.
struct ChannelNumber: View {
    let number: Int
    var warns = false
    var body: some View {
        Text(verbatim: "\(number)")
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .frame(width: 20, height: 20)
            .background(warns ? Color.orange.opacity(0.3) : Color.primary.opacity(0.1), in: Circle())
    }
}
