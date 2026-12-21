/// Compare consecutive public screens, not taps or view appearances. An
/// acknowledgement, redraw, cold resume or replay must not repeat an effect.
enum GameSound: String, CaseIterable, Sendable {
    case disc, flip, cascade, slide, lock, fire, splash, ripple, hit, sink, takeoff, settle, finish

    static func changes(from old: Screen, to new: Screen) -> [Self] {
        if let before = old.table, let after = new.table, before.position.id == after.position.id {
            guard old.nearby == nil || old.nearby?.state == .connected else { return [] }
            var cues: [Self] = []
            let placed = (after.black | after.white) & ~(before.black | before.white)
            if placed.nonzeroBitCount == 1 {
                let flips = (before.white & after.black) | (before.black & after.white)
                cues = [.disc, flips.nonzeroBitCount > 1 ? .cascade : .flip]
            }
            if after.finished && !after.pending && (!before.finished || before.pending) { cues.append(.finish) }
            return cues
        }
        if let before = old.fleet, let after = new.fleet,
            before.position.id == after.position.id, before.playable, after.playable
        {
            var cues: [Self] = []
            if before.layout != after.layout { cues.append(.slide) }
            if !before.locked && after.locked { cues.append(.lock) }
            // A target and its automatic reply can arrive in the same render.
            let answered = after.sea.shots.count == before.sea.shots.count + 1
            if before.sea.aiming && (after.sea.target != nil || answered) { cues.append(.fire) }
            if answered, let shot = after.sea.shots.last {
                switch shot.reading {
                case .water: cues.append(.splash)
                case .ripple: cues.append(.ripple)
                case .hit: cues.append(shot.sunk ? .sink : .hit)
                }
            }
            if after.finished && !before.finished { cues.append(.finish) }
            return cues
        }
        if let before = old.route?.table, let after = new.route?.table,
            before.position.id == after.position.id
        {
            // A Nearby group can settle its final round before it agrees on
            // the result. Wait for confirmation before playing the final cue.
            if before.board.finished && !before.finished && after.finished && after.connected {
                return [.finish]
            }
            guard before.connected else { return [] }
            if after.board.completed == before.board.completed + 1 {
                var cues: [Self] = after.board.lastMoves.contains(where: { $0 != .pass }) ? [.takeoff] : []
                if !after.board.finished { cues.append(.settle) }
                if after.finished { cues.append(.finish) }
                return cues
            }
            // Do not let the next player infer even a pass from the sound.
            if before.turn != nil && before.turn != after.turn { return [.lock] }
        }
        return []
    }
}
