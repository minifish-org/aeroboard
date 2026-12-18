import SwiftUI

/// Each group of three is a plane. Empty outlines show unused seats even
/// when a route has many interested passengers but rivals share the market.
struct RouteReceipt: View {
    let flight: RouteEarnings
    let opening: Bool
    let compact: Bool

    private var capacity: String {
        if opening { return "If opened · 1 plane · \(flight.seats) seats" }
        if flight.connections > 0 {
            return "\(flight.tickets)/\(flight.seats) seats · \(flight.connections) connecting"
        }
        return "\(flight.planes) plane\(flight.planes == 1 ? "" : "s") · \(flight.seats) seats"
    }

    var body: some View {
        VStack(spacing: compact ? 4 : 7) {
            HStack(spacing: 6) {
                Text(capacity).font(.label(compact ? 13 : 14))
                Spacer(minLength: 0)
                ForEach(0..<flight.planes, id: \.self) { plane in
                    seats(plane)
                }
            }
            .foregroundStyle(Color.pine)
            HStack(spacing: 3) {
                amount(
                    "\(flight.tickets) ticket\(flight.tickets == 1 ? "" : "s") × $\(RouteEarnings.ticketPrice)",
                    "$\(flight.revenue)")
                Text("−")
                amount(
                    "\(flight.planes) flight\(flight.planes == 1 ? "" : "s") × $\(RouteEarnings.costPerPlane)",
                    "$\(flight.cost)")
                Text("=")
                amount("Est. profit", signedMoney(flight.profit), total: true)
            }
            .font(.label(compact ? 16 : 18))
            .foregroundStyle(Color.mutedInk)
        }
        .lineLimit(1).minimumScaleFactor(0.78)
        .padding(.horizontal, compact ? 8 : 11)
        .padding(.vertical, compact ? 6 : 9)
        .background(Color.mint.opacity(0.68), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            """
            \(opening ? "If opened. " : "")\(flight.planes) plane\(flight.planes == 1 ? "" : "s"), \(RouteEarnings.seatsPerPlane) seats each. \
            \(flight.tickets) of \(flight.seats) seats filled, including \(flight.connections) connecting. \
            \(flight.tickets) ticket\(flight.tickets == 1 ? "" : "s") at $\(RouteEarnings.ticketPrice) earn\(flight.tickets == 1 ? "s" : "") $\(flight.revenue). \
            Flight costs $\(flight.cost) at $\(RouteEarnings.costPerPlane) per plane. \
            Estimated profit \(signedMoney(flight.profit)) per round if rivals keep their planes.
            """
        )
        .accessibilityIdentifier("Route estimate")
    }

    private func seats(_ plane: Int) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<RouteEarnings.seatsPerPlane, id: \.self) { offset in
                let i = plane * RouteEarnings.seatsPerPlane + offset
                Image(
                    systemName: i < flight.direct
                        ? "person.fill" : i < flight.tickets ? "arrow.triangle.turn.up.right.diamond.fill" : "person"
                )
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .frame(width: compact ? 10 : 11)
                .foregroundStyle(i < flight.tickets ? Color.pine : Color.mutedInk)
            }
        }
        .padding(.horizontal, 5).frame(height: compact ? 17 : 20)
        .background(Color.card, in: .capsule)
    }

    private func amount(_ caption: String, _ amount: String, total: Bool = false) -> some View {
        VStack(spacing: 1) {
            Text(caption).font(.label(compact ? 12 : 13))
            Text(amount)
                .font(.label(compact ? 18 : 21)).monospacedDigit()
                .fixedSize()
                .frame(maxWidth: .infinity)
                .foregroundStyle(total ? (flight.profit < 0 ? Color.airline(1) : Color.pine) : Color.ink)
        }
        .frame(maxWidth: .infinity)
    }
}
