import AppKit
import Common

/// Pure layout planning for monitor-local reservations. The existing tiling tree needs one
/// rectangle, so it gets the largest rectangle that does not intersect any pinned window.
struct StickyLayout {
    let frames: [Rect]
    let tilingRect: Rect

    static func make(in area: Rect, frames: [Rect], gap: CGSize, allowRepositioning: Bool = true) -> StickyLayout {
        guard !frames.isEmpty, area.width > 0, area.height > 0 else {
            return StickyLayout(frames: frames, tilingRect: area)
        }
        let fitted = allowRepositioning ? frames.map { fit($0, in: area) } : frames
        let available = availableRect(in: area, excluding: fitted, gap: gap)
        if !allowRepositioning {
            // Do not fight a user's drag/resize. If it temporarily covers everything, leave
            // existing tiles alone until mouse-up instead of shrinking them to zero size.
            return StickyLayout(frames: fitted, tilingRect: available ?? area.copy(\.width, 0))
        }
        let overlaps = fitted.enumerated().contains { index, frame in
            fitted.dropFirst(index + 1).contains { intersects(frame, $0) }
        }
        if let available, !overlaps,
           available.width >= min(480, area.width / 2),
           available.height >= min(320, area.height / 2),
           available.width * available.height >= area.width * area.height / 4
        {
            return StickyLayout(frames: fitted, tilingRect: available)
        }

        // A maximized pin (or conflicting pins) must not consume the entire workspace.
        // Pack them into a right-hand half-screen panel, leaving a useful tiling area.
        let width = (area.width / 2).rounded(.down)
        let rowGap = min(max(0, gap.height), area.height / (2 * CGFloat(frames.count)))
        let height = (area.height - rowGap * CGFloat(frames.count - 1)) / CGFloat(frames.count)
        let packed = frames.indices.map { index in
            Rect(topLeftX: area.maxX - width, topLeftY: area.minY + CGFloat(index) * (height + rowGap), width: width, height: height)
        }
        let tiled = Rect(topLeftX: area.minX, topLeftY: area.minY,
                         width: max(0, area.width - width - max(0, gap.width)), height: area.height)
        return StickyLayout(frames: packed, tilingRect: tiled)
    }

    /// Split free rectangles around each obstacle, retaining overlapping candidates so the
    /// final choice is not restricted to one arbitrary sequence of horizontal/vertical cuts.
    /// Pruning contained candidates keeps the search small for the usual handful of pins.
    static func availableRect(in area: Rect, excluding frames: [Rect], gap: CGSize) -> Rect? {
        var candidates = [area]
        for frame in frames {
            let blocked = Rect(topLeftX: frame.minX - max(0, gap.width), topLeftY: frame.minY - max(0, gap.height),
                               width: frame.width + 2 * max(0, gap.width), height: frame.height + 2 * max(0, gap.height))
            let split = candidates.flatMap { free -> [Rect] in
                guard intersects(free, blocked) else { return [free] }
                var parts: [Rect] = []
                if blocked.minX > free.minX {
                    parts.append(Rect(topLeftX: free.minX, topLeftY: free.minY, width: blocked.minX - free.minX, height: free.height))
                }
                if blocked.maxX < free.maxX {
                    parts.append(Rect(topLeftX: blocked.maxX, topLeftY: free.minY, width: free.maxX - blocked.maxX, height: free.height))
                }
                if blocked.minY > free.minY {
                    parts.append(Rect(topLeftX: free.minX, topLeftY: free.minY, width: free.width, height: blocked.minY - free.minY))
                }
                if blocked.maxY < free.maxY {
                    parts.append(Rect(topLeftX: free.minX, topLeftY: blocked.maxY, width: free.width, height: free.maxY - blocked.maxY))
                }
                return parts
            }
            candidates = split.enumerated().filter { index, candidate in
                !split.enumerated().contains { otherIndex, other in
                    otherIndex != index && contains(other, candidate) && (other != candidate || otherIndex < index)
                }
            }.map(\.element)
        }
        var best: Rect?
        for candidate in candidates where candidate.width > 0 && candidate.height > 0 {
            if candidate.width * candidate.height > (best.map { $0.width * $0.height } ?? -1) {
                best = candidate
            }
        }
        return best
    }

    private static func fit(_ frame: Rect, in area: Rect) -> Rect {
        let width = min(frame.width, area.width)
        let height = min(frame.height, area.height)
        return Rect(topLeftX: frame.minX.coerce(in: area.minX ... max(area.minX, area.maxX - width)),
                    topLeftY: frame.minY.coerce(in: area.minY ... max(area.minY, area.maxY - height)), width: width, height: height)
    }

    private static func intersects(_ a: Rect, _ b: Rect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }

    private static func contains(_ outer: Rect, _ inner: Rect) -> Bool {
        outer.minX <= inner.minX && outer.minY <= inner.minY && outer.maxX >= inner.maxX && outer.maxY >= inner.maxY
    }
}
