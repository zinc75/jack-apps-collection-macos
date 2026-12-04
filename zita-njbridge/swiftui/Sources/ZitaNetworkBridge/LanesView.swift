// SPDX-License-Identifier: GPL-3.0-or-later

import AppearanceKit
import JackBridge
import MatrixKit
import SwiftUI
import ZitaBridgeKit

/// The channels of each direction wired to the ports of the other clients. The columns are the channels of the program
/// (`in_N` of the sender, `out_N` of the receiver), the rows are the ports of the other clients: the same in both directions.
struct LanesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let controller = model.controller
        SettingsPage {
            VStack(alignment: .leading, spacing: 2) {
                Text("Voies").font(.title2).fontWeight(.semibold)
                Text("Les branchements sont mémorisés. Ils sont refaits dès que la liaison démarre.").font(.callout).foregroundStyle(.secondary)
            }
            if controller.armedDirections.isEmpty {
                NoDirectionView(compact: true)
            }
            if controller.receiveArmed { LanesBlock(direction: .receive) }
            if controller.sendArmed { LanesBlock(direction: .send) }
        }
    }
}

struct LanesBlock: View {
    @Environment(\.appAccentColor) private var accent
    let direction: LinkDirection
    @Environment(AppModel.self) private var model
    @State private var collapsed: Set<String> = []
    @State private var showsChannels = false
    @State private var hover = MatrixHover()

    private static let nameWidth: CGFloat = 220, cellWidth: CGFloat = 40, headsHeight: CGFloat = 40

    var body: some View {
        let controller = model.controller
        let channels = controller.channels(for: direction)
        let clients = direction == .receive ? controller.graph.destinations : controller.graph.sources
        let wiring = controller.wiring(for: direction)
        let differences = controller.differences(for: direction)
        DirectionContainer(direction: direction, detail: direction == .receive ? "Du réseau vers JACK" : "De JACK vers le réseau") {
            Text(direction == .receive
                 ? "Chaque sortie de zita-n2j est reliée aux ports JACK de votre choix. Les voies que l'émetteur n'envoie pas restent silencieuses."
                 : "Chaque entrée de zita-j2n est reliée aux ports JACK de votre choix.")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                if direction == .receive {
                    let receiver = controller.receiver
                    // Which channels the receiver takes is set in the advanced settings of the flow; here, what it does now.
                    Text(receiver.settings.automaticChannels
                         ? "Voies reçues : toutes celles de l'émetteur (\(receiver.settings.effectiveChannels.count))"
                         : "Voies reçues : \(ChannelList.format(receiver.settings.effectiveChannels))")
                        .foregroundStyle(.secondary)
                    Button("Régler les voies reçues…") { showsChannels = true }
                } else {
                    Text("Nombre de voies").foregroundStyle(.secondary)
                    Stepper(value: channelCount, in: 1...ChannelList.maximum) { Text(verbatim: "\(channels.count)").monospacedDigit().frame(minWidth: 22, alignment: .trailing) }
                    Text("jusqu'à 64").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                // One control for both ways of starting again, instead of two buttons.
                Menu("Réinitialiser") {
                    Button("Effacer tous les branchements") { controller.clearWiring(direction) }
                    Button(direction == .receive ? "Revenir à la sortie système" : "Revenir à l'entrée système") { controller.wireToSoundCard(direction) }
                }
                .fixedSize()
                .help("Efface les branchements, ou remet chaque voie sur le port du même numéro de la carte son (voie 1 sur le port 1, voie 2 sur le port 2…).")
            }
            if clients.isEmpty {
                Text(direction == .receive ? "Aucune entrée audio dans le graphe JACK." : "Aucune sortie audio dans le graphe JACK.").foregroundStyle(.secondary)
            } else {
                matrix(clients: clients, channels: channels, wiring: wiring, differences: differences).frame(height: min(400 + MatrixStyle.bandHeight, height(clients))).blockBackground()
            }
            hint(channels: channels, wiring: wiring, differences: differences)
        }
        .sheet(isPresented: $showsChannels) { ReceivedChannelsSheet() }
        #if DEBUG
        .task { if direction == .receive, ProcessInfo.processInfo.environment["ZITABRIDGE_SHEET"] != nil { try? await Task.sleep(for: .seconds(2)); showsChannels = true } }
        #endif
    }

    /// The number of channels of the sender: it sends channels 1 to N.
    private var channelCount: Binding<Int> {
        let controller = model.controller
        return Binding(get: { controller.sender.settings.channels }, set: { controller.sender.settings.channels = $0 })
    }

    /// A row of the matrix: a client that can be closed, or one of its ports.
    private enum Line: Identifiable {
        case client(JackPortClient)
        case port(name: String, full: String, client: JackPortClient)

        var id: String {
            switch self {
            case .client(let client): "client " + client.name
            case .port(_, let full, _): "port " + full
            }
        }

        var height: CGFloat {
            if case .client = self { MatrixStyle.clientHeight } else { 31 }
        }
    }

    private func lines(_ clients: [JackPortClient]) -> [Line] {
        clients.flatMap { client in
            [Line.client(client)] + (collapsed.contains(client.name) ? [] : client.ports.map { .port(name: $0, full: client.fullName(of: $0), client: client) })
        }
    }

    /// What the matrix needs to show everything.
    private func height(_ clients: [JackPortClient]) -> CGFloat {
        lines(clients).reduce(MatrixStyle.bandHeight + Self.headsHeight) { $0 + $1.height }
    }

    /// The column of the ports stays in place while the channels scroll beside it.
    private func matrix(clients: [JackPortClient], channels: [Int], wiring: ChannelWiring, differences: WiringDifferences) -> some View {
        let portName = direction == .receive ? "out" : "in"
        return FrozenNamesMatrix(rows: lines(clients), namesWidth: Self.nameWidth, cellsWidth: Self.cellWidth * CGFloat(channels.count),
                                 headsHeight: Self.headsHeight, rowHeight: { $0.height },
                                 owner: owner(channels: channels.count), hover: hover, columnWidth: Self.cellWidth, look: look) {
            Text(direction == .receive ? "Ports JACK de destination" : "Ports JACK de source").font(.callout).foregroundStyle(.secondary)
                .padding(.leading, 14)
        } heads: {
            ColumnStrip(count: channels.count, width: Self.cellWidth) { index in
                let channel = channels[index]
                VStack(spacing: 2) {
                    ChannelNumber(number: channel, warns: (wiring.ports[channel] ?? []).isEmpty)
                    Text(verbatim: "\(portName)_\(channel)").font(.system(size: 9.5)).foregroundStyle(.secondary)
                }
                .matrixHeadLight(hover, column: index)
            }
        } name: { line in
            name(of: line)
        } cells: { line in
            cells(of: line, channels: channels, wiring: wiring, differences: differences)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// The program the channels belong to, under the name it has in JACK.
    private func owner(channels: Int) -> MatrixOwner {
        let controller = model.controller
        return direction == .receive
            ? MatrixOwner(name: controller.receiver.runningSettings?.clientName ?? controller.receiver.settings.clientName, detail: "\(channels)out", color: accent)
            : MatrixOwner(name: controller.sender.runningSettings?.clientName ?? controller.sender.settings.clientName, detail: "\(channels)in", color: accent)
    }

    private func accent(of client: JackPortClient) -> Color {
        MatrixStyle.accent(client: client.name, isCapture: direction == .send && client.isSystem,
                           isPlayback: direction == .receive && client.isSystem, bundleID: client.bundleID)
    }

    private func look(of line: Line) -> MatrixRowLook {
        switch line {
        case .client(let client): MatrixRowLook(client: client.name, isTitle: true, accent: accent(of: client))
        case .port(_, _, let client): MatrixRowLook(client: client.name, accent: accent(of: client))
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
                               detail: Text(verbatim: "\(client.ports.count)" + (direction == .receive ? "in" : "out")),
                               isCapture: direction == .send && client.isSystem, isPlayback: direction == .receive && client.isSystem,
                               isJackMoebiusMaster: client.isJackMoebiusMaster, bundleID: client.bundleID,
                               isCollapsed: collapsed.contains(client.name),
                               state: collapsed.contains(client.name) ? Text("replié") : Text("déplié")) { toggle(client) }
            .help(displayName(client))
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
    @ViewBuilder private func cells(of line: Line, channels: [Int], wiring: ChannelWiring, differences: WiringDifferences) -> some View {
        switch line {
        case .client(let client):
            // The whole line opens and closes the client.
            Color.clear.contentShape(Rectangle()).onTapGesture { toggle(client) }
        case .port(_, let full, let client):
            VStack(spacing: 0) {
                Divider()
                ColumnStrip(count: channels.count, width: Self.cellWidth) { index in
                    let channel = channels[index]
                    let difference: AccentLED.Difference = differences.missing.contains(channel: channel, port: full) ? .removedElsewhere
                        : differences.foreign.contains(channel: channel, port: full) ? .madeElsewhere : .none
                    AccentLED(isOn: wiring.contains(channel: channel, port: full), difference: difference) {
                        model.controller.toggleWire(direction, channel: channel, port: full)
                    }
                    .matrixPoint(hover, row: line.id, client: client.name, column: index)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func displayName(_ client: JackPortClient) -> String {
        guard client.isSystem else { return client.name }
        return direction == .receive ? "system (playback)" : "system (capture)"
    }

    private func hint(channels: [Int], wiring: ChannelWiring, differences: WiringDifferences) -> some View {
        let unwired = wiring.unwired(in: channels)
        let base: Text
        if unwired.isEmpty {
            base = Text("Toutes les voies sont branchées.")
        } else {
            let list = unwired.map(String.init).joined(separator: ", ")
            let one = unwired.count == 1
            base = direction == .send
                ? (one ? Text("Voie \(list) : aucune source branchée, l'émetteur enverra du silence.") : Text("Voies \(list) : aucune source branchée, l'émetteur enverra du silence."))
                : (one ? Text("Voie \(list) : aucune destination branchée.") : Text("Voies \(list) : aucune destination branchée."))
        }
        let summed = direction == .receive && !wiring.summedPorts(in: channels).isEmpty
        // A channel that the sender that is heard does not send stays silent.
        let beyond: [Int] = direction == .receive ? (model.controller.receiver.sender.map { s in channels.filter { $0 > s.channels } } ?? []) : []
        var text = base + (summed ? Text(" ") + Text("Un port qui reçoit plusieurs voies les additionne.") : Text(verbatim: ""))
        if !beyond.isEmpty, let sent = model.controller.receiver.sender?.channels {
            let list = ChannelList.format(beyond)
            text = text + Text(" ") + (beyond.count == 1
                ? Text("Voie \(list) : l'émetteur n'en envoie que \(sent), elle reste silencieuse.")
                : Text("Voies \(list) : l'émetteur n'en envoie que \(sent), elles restent silencieuses."))
        }
        // What another tool changed in JACK while the link runs: told, not corrected.
        if differences.foreignCount > 0 {
            let n = differences.foreignCount
            text = text + Text(" ") + (n == 1 ? Text("1 connexion faite par un autre outil (anneau orange) : un clic l'ajoute au branchement.")
                                              : Text("\(n) connexions faites par un autre outil (anneaux orange) : un clic les ajoute au branchement."))
        }
        if differences.missingCount > 0 {
            let n = differences.missingCount
            text = text + Text(" ") + (n == 1 ? Text("1 connexion du branchement a été défaite dans JACK (cercle en pointillés) : un clic la retire du branchement.")
                                              : Text("\(n) connexions du branchement ont été défaites dans JACK (cercles en pointillés) : un clic les retire du branchement."))
        }
        return text.font(.callout).foregroundStyle(unwired.isEmpty && beyond.isEmpty && differences.isEmpty ? Color.secondary : .orange)
    }
}
