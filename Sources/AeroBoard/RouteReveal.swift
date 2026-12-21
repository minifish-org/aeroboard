import SwiftUI

/// Only a settled round is available here. The shared-device reveal replaces
/// P1's usual handoff and never includes a choice from the following round.
struct RoundHandoff: View {
    let board: RouteBoard
    let start: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > 780 && proxy.size.width > proxy.size.height
            VStack(spacing: 12) {
                Header(title: String(localized: "Round \(board.completed) results"))
                if wide {
                    HStack(spacing: 22) {
                        RoundMap(board: board).frame(maxHeight: min(456, proxy.size.width * 0.42))
                        review(report)
                    }
                } else {
                    let height = min(422, proxy.size.width * 0.64, max(180, proxy.size.height - 548))
                    review(
                        VStack(spacing: 12) {
                            RoundMap(board: board).frame(height: height)
                            report
                        })
                }
            }
            .frame(maxWidth: wide ? 1060 : 660)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Keep a short report next to the handoff. When several routes changed,
    /// the entire breakdown can scroll while the next turn stays within reach.
    private func review(_ content: some View) -> some View {
        VStack(spacing: 14) {
            ViewThatFits(in: .vertical) {
                content.fixedSize(horizontal: false, vertical: true)
                ScrollView { content }.scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 12) {
                Text("Pass to P1").font(.label(20)).foregroundStyle(Color.airline(0))
                    .accessibilityIdentifier("Pass player")
                ActionButton(title: String(localized: "Start turn"), symbol: "arrow.right", action: start)
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: 430)
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var report: some View {
        // A shared destination alone does not imply equal earnings. Prior
        // airports and existing shares can make the results different.
        let same = board.airlines.indices.dropFirst().allSatisfy {
            board.lastMoves[$0] == board.lastMoves[0] && board.lastFees[$0] == board.lastFees[0]
                && board.changes[$0] == board.changes[0]
        }
        return VStack(spacing: 10) {
            VStack(spacing: 0) {
                ForEach(same ? 0..<1 : board.airlines.indices, id: \.self) { seat in
                    if seat > 0 { Divider() }
                    HStack(spacing: 10) {
                        if same {
                            Image(systemName: "person.3.fill").foregroundStyle(Color.pine).accessibilityHidden(true)
                        } else {
                            Text("P\(seat + 1)").font(.label(16)).foregroundStyle(.white)
                                .frame(width: 38, height: 32).background(Color.airline(seat), in: Capsule())
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            if case .fly(let index) = board.lastMoves[seat] {
                                let line = RouteLine.all[index]
                                Text("\(line.a.name) – \(line.b.name)").font(.label(16))
                            } else {
                                Text(board.lastMoves[seat].caption).font(.label(16))
                            }
                            FlightAccount(board: board, seat: seat)
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 2) {
                            if same { Text("Per player").font(.label(13)).foregroundStyle(Color.mutedInk) }
                            Text(board.changes[seat].signed).font(.label(19)).monospacedDigit()
                        }
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(same ? "Round everyone" : "Round P\(seat + 1)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
            .background(Color.card, in: .rect(cornerRadius: 15))
            RoundBreakdown(board: board)
        }
    }
}

struct FlightAccount: View {
    let board: RouteBoard
    let seat: Int

    var body: some View {
        let fee = board.lastFees[seat]
        if fee > 0 {
            let fares = board.changes[seat] + RouteMoney(dollars: fee)
            Text("Fares \(fares.signed) · Airport fees $\(fee)")
                .font(.label(14)).foregroundStyle(Color.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct RoundBreakdown: View {
    let board: RouteBoard

    var body: some View {
        ForEach(board.lastFlights.filter { $0.operators.count > 1 }) { flight in
            VStack(alignment: .leading, spacing: 5) {
                Label(flight.after.line.label, systemImage: "airplane")
                    .font(.label(17)).foregroundStyle(Color.pine)
                Text("\(flight.after.seated) passengers · \(flight.pool.description) split by planes")
                    .font(.label(15))
                ForEach(flight.operators, id: \.self) { seat in
                    HStack {
                        Text("P\(seat + 1)").foregroundStyle(Color.airline(seat))
                        Text("\(flight.after.planes[seat]) of \(flight.after.total) planes")
                        Spacer(minLength: 3)
                        Text("\(flight.before.fares(seat).description) → \(flight.after.fares(seat).description)")
                            .monospacedDigit()
                    }
                    .font(.label(14))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.mint, in: .rect(cornerRadius: 15))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("Fare split \(flight.after.line.label)")
        }
    }
}

struct RoundMap: View {
    let board: RouteBoard

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    RouteMap.coast(&context, size)
                    for line in RouteLine.all {
                        let used = board.lastFlights.contains { $0.id == line.id }
                        var path = Path()
                        path.move(to: line.a.point(size))
                        path.addLine(to: line.b.point(size))
                        context.stroke(
                            path, with: .color(used ? .pine : Color.ink.opacity(0.15)),
                            style: StrokeStyle(lineWidth: used ? 3 : 1.4, dash: used ? [] : [3, 3]))
                    }
                }
                ForEach(RouteCity.allCases, id: \.self) { city in
                    let used = board.lastFlights.contains { $0.after.line.a == city || $0.after.line.b == city }
                    Text(city.code).font(.label(13)).foregroundStyle(used ? Color.card : Color.mutedInk)
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(used ? Color.ink : Color.card.opacity(0.65), in: Capsule())
                        .position(city.point(size))
                }
                FlightPaths(board: board)
            }
            .background(Color(hex: 0xCEEBE9), in: .rect(cornerRadius: 19))
            .clipShape(.rect(cornerRadius: 19))
        }
        .accessibilityHidden(true)
    }
}

/// A single bounded SwiftUI animation, with parallel lanes for simultaneous
/// flights. There is no timer or drawing loop when the planes come to rest.
struct FlightPaths: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let board: RouteBoard
    @State private var arrived = false

    var body: some View {
        GeometryReader { proxy in
            ForEach(board.lastFlights) { flight in
                let line = flight.after.line
                let from = (line.a == .hkg ? line.a : line.b).point(proxy.size)
                let to = (line.a == .hkg ? line.b : line.a).point(proxy.size)
                let angle = atan2(to.y - from.y, to.x - from.x)
                let progress: CGFloat = arrived || reduceMotion ? 0.55 : 0.03
                // Keep the formation together at the edges of the map.
                let half = CGFloat(flight.pilots.count - 1) * 12
                let marginX = 14 + abs(sin(angle)) * half
                let marginY = 14 + abs(cos(angle)) * half
                let x = max(marginX, min(proxy.size.width - marginX, from.x + (to.x - from.x) * progress))
                let y = max(marginY, min(proxy.size.height - marginY, from.y + (to.y - from.y) * progress))
                ForEach(flight.pilots.indices, id: \.self) { index in
                    let seat = flight.pilots[index]
                    let lane = CGFloat(index) * 24 - half
                    Image(systemName: "airplane")
                        .font(.system(size: 16, weight: .bold))
                        .rotationEffect(.radians(angle))
                        .foregroundStyle(.white)
                        .frame(width: 25, height: 25)
                        .background(Color.airline(seat), in: Circle())
                        .overlay(Circle().strokeBorder(Color.card, lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                        .position(x: x - sin(angle) * lane, y: y + cos(angle) * lane)
                }
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            if !reduceMotion {
                withAnimation(.easeOut(duration: 0.78)) { arrived = true }
            }
        }
    }
}
