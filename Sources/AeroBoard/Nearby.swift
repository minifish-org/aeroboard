import SwiftUI

struct NearbyPage: View {
    @Environment(Game.self) private var game
    let lobby: Nearby
    let note: String

    var body: some View {
        VStack(spacing: 16) {
            Header(title: game.screen.kind.rawValue)
            ScrollView {
                VStack(spacing: 18) {
                    if !note.isEmpty { Notice(text: note) }
                    switch lobby.state {
                    case .browsing:
                        if let room = game.screen.route, room.count > 1 { party(room) }
                        if lobby.name != nil { players }
                    case .connected:
                        if let room = game.screen.route { party(room) }
                    case .contacting:
                        Text("Contacting \(lobby.name ?? "player")…").font(.display(24))
                        cancel
                    case .comparing:
                        if let code = lobby.code { compare(code) }
                    case .paused:
                        Text("Nearby paused").font(.display(25))
                        ActionButton(title: "Try again", symbol: "arrow.clockwise") { game.send(.reconnect) }
                    default:
                        Text("Checking the match…").font(.label(19))
                        cancel
                    }
                }
                .padding(.horizontal, 5)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(16)
        .frame(maxWidth: 520)
    }

    private func party(_ room: RouteScreen) -> some View {
        VStack(spacing: 14) {
            Text("\(room.count) of 4 airlines").font(.display(24))
                .accessibilityIdentifier("Route roster")
            HStack(spacing: 8) {
                ForEach(0..<4) { seat in
                    VStack(spacing: 5) {
                        Image(systemName: seat < room.count ? "airplane" : "plus")
                            .font(.label(19))
                        Text(seat == room.seat ? "You · P\(seat + 1)" : "P\(seat + 1)").font(.label(14))
                            .lineLimit(1).minimumScaleFactor(0.76)
                    }
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .foregroundStyle(seat < room.count ? Color.card : Color.mutedInk)
                    .background(seat < room.count ? Color.airline(seat) : Color.mint, in: .rect(cornerRadius: 14))
                }
            }
            if room.canStart, let roster = room.roster {
                ActionButton(title: "Start with \(room.count) players", symbol: "airplane.departure") {
                    game.send(.depart(roster))
                }
            } else {
                Text("Waiting for the group to start…").font(.label(16))
            }
            if let roster = room.roster {
                Text("Group \(roster.hex.prefix(6).uppercased()) · You are P\(room.seat + 1)")
                    .font(.label(14)).foregroundStyle(Color.mutedInk)
            }
        }
        .padding(16)
        .background(Color.card, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.edge) }
    }

    private var cancel: some View {
        ActionButton(title: lobby.incoming == true ? "Decline" : "Cancel", primary: false) {
            game.send(.decline)
        }
    }

    @ViewBuilder private var players: some View {
        let name = lobby.name ?? ""
        VStack(spacing: 7) {
            Image(systemName: "person.2.wave.2.fill").font(.system(size: 32))
            Text("Your nearby name").font(.label(15))
            Text(name).font(.display(28))
                .accessibilityIdentifier("Nearby name")
                .accessibilityLabel(name)
        }
        .foregroundStyle(Color.pine)
        .padding(.vertical, 21)
        .frame(maxWidth: .infinity)
        .background(Color.mint, in: .rect(cornerRadius: 21))
        if game.screen.access.canStart(game.screen.kind) {
            invitations
        } else {
            Text("Waiting for an invitation").font(.display(22))
                .accessibilityIdentifier("Waiting for invitation")
            Text(
                "Keep this screen open. Ask your friend to choose \(game.screen.kind.rawValue) → Nearby and invite \(name). You can join for free."
            )
            .font(.system(size: 16)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        ActionButton(title: "Search again with a new name", symbol: "arrow.clockwise", primary: false) {
            game.send(.reconnect)
        }
    }

    @ViewBuilder private var invitations: some View {
        Text(instructions).font(.system(size: 16))
            .fixedSize(horizontal: false, vertical: true)
        Text("Players nearby").font(.display(21)).frame(maxWidth: .infinity, alignment: .leading)
        if let peers = lobby.peers, !peers.isEmpty {
            ForEach(peers, id: \.label) { player in
                if let token = player.token {
                    Button {
                        game.send(.invite(token))
                    } label: {
                        HStack {
                            Text(player.label).font(.label(17))
                            Spacer()
                            Label("Invite", systemImage: "paperplane.fill")
                                .font(.label(16))
                                .foregroundStyle(Color.pine)
                        }
                        .padding(18)
                        .background(Color.card, in: .rect(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.edge) }
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("Invite \(player.label)")
                    .accessibilityIdentifier("Invite \(player.label)")
                } else {
                    Notice(text: "Two players share \(player.label). Ask one to search again for a new name.")
                }
            }
        } else {
            Text("Looking for \(game.screen.kind.rawValue) players…")
                .font(.label(16)).foregroundStyle(Color.mutedInk)
        }
    }

    private var instructions: String {
        switch game.screen.kind {
        case .reversi:
            "Open Reversi → Nearby on both devices. Turn on Wi-Fi, allow Local Network access and choose the name on the other screen."
        case .fleet:
            "Your friend can play free. Have them choose Fleet Duel → Join Nearby or Nearby. Turn on Wi-Fi, allow Local Network access and invite their name below."
        case .route:
            "Friends can play free. Have them choose AeroRoute → Join Nearby or Nearby. Turn on Wi-Fi and allow Local Network access. Invite one player at a time."
        }
    }

    @ViewBuilder private func compare(_ code: String) -> some View {
        let incoming = lobby.incoming == true
        Image(systemName: "lock.shield.fill")
            .font(.system(size: 38)).foregroundStyle(Color.pine)
        VStack(spacing: 5) {
            Text(incoming ? "Invitation from" : "Inviting").font(.label(16)).foregroundStyle(Color.mutedInk)
            Text(lobby.name ?? "").font(.display(26))
        }
        Text(code)
            .font(.system(size: 32, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.pine)
            .lineLimit(1).minimumScaleFactor(0.72)
            .frame(maxWidth: .infinity, minHeight: 80)
            .background(Color.mint, in: .rect(cornerRadius: 18))
            .accessibilityLabel(code)
            .accessibilityIdentifier("Pairing code")
        Text(
            "Compare all 12 characters in person. Confirm only if both screens show \(game.screen.kind.rawValue) and the same code."
        )
        .font(.system(size: 17))
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        if lobby.confirmed == true {
            Text("Waiting for the other player…").font(.label(16)).foregroundStyle(Color.pine)
        } else {
            ActionButton(title: incoming ? "Accept & verify" : "Codes match", symbol: "checkmark") {
                game.send(.confirm(code))
            }
        }
        cancel
    }
}
