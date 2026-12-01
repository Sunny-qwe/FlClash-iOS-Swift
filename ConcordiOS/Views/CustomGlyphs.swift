import SwiftUI

// MARK: - Custom glyphs (v0.2.68, MuYu sheet chrome)
// SF Symbols has no broom and no delete-sweep glyph, and no gavel,
// so these are drawn with Paths in a 24x24 box scaled to `size`.
// The broom follows upstream FlClash's AppGlyphs.broom (stroked
// outlines, v0.2.133); delete-sweep and gavel are filled
// silhouettes in `color` (default the label colour).

/// Upstream FlClash's broom (AppGlyphs.broom, app_glyphs.dart):
/// three stroked outlines in a 24x24 box at fill 0 — a slanted
/// handle top-right, a small quad band across the joint, and the
/// brush head bottom-left. prism_ui GlyphPainter strokes every
/// shape at Glyph.strokeWidth (1.8) with round caps/joins; the
/// GlyphVertex third value is a corner radius, not a width, so the
/// quads' corners are rounded (r=1, 1, 1.5, 1.5) with quadratic
/// curves through the vertices, as GlyphPolyline._corner does.
struct BroomIcon: View {
    var size: CGFloat = 20
    var color: Color = Color(.label)

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 24
            ZStack {
                // Handle: (20.1, 3.9) -> (13.6, 10.4).
                Path { path in
                    path.move(to: CGPoint(x: 20.1 * s, y: 3.9 * s))
                    path.addLine(to: CGPoint(x: 13.6 * s, y: 10.4 * s))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
                // Ferrule band: closed quad, corners r=1, 1, 0, 0.
                roundedQuad([
                    (15.44, 12.24, 1), (11.76, 8.56, 1),
                    (9.78, 10.54, 0), (13.46, 14.22, 0),
                ], s: s)
                .stroke(color, style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round, lineJoin: .round))
                // Brush head: closed quad, corners r=1, 1, 1.5, 1.5.
                roundedQuad([
                    (14.02, 14.78, 1), (9.22, 9.98, 1),
                    (3.28, 13.09, 1.5), (10.91, 20.72, 1.5),
                ], s: s)
                .stroke(color, style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
    }

    /// A closed polyline with per-vertex rounded corners, following
    /// prism_ui GlyphPolyline._corner: each corner is cut back by
    /// min(radius, half the adjacent edge) and rounded with a
    /// quadratic curve through the vertex.
    private func roundedQuad(_ vertices: [(x: CGFloat, y: CGFloat, r: CGFloat)], s: CGFloat) -> Path {
        var path = Path()
        let count = vertices.count
        guard count > 1 else { return path }
        func point(_ i: Int) -> CGPoint {
            let v = vertices[((i % count) + count) % count]
            return CGPoint(x: v.x * s, y: v.y * s)
        }
        func corner(_ i: Int) -> (enter: CGPoint, exit: CGPoint) {
            let vertex = point(i)
            let prev = point(i - 1)
            let next = point(i + 1)
            let radius = vertices[((i % count) + count) % count].r * s
            func inset(from: CGPoint, toward: CGPoint) -> CGPoint {
                let dx = toward.x - from.x
                let dy = toward.y - from.y
                let dist = max(hypot(dx, dy), 0.0001)
                let d = min(radius, dist / 2)
                return CGPoint(x: from.x + dx / dist * d, y: from.y + dy / dist * d)
            }
            return (inset(from: vertex, toward: prev), inset(from: vertex, toward: next))
        }
        path.move(to: corner(0).exit)
        for i in 1...count {
            let (enter, exit) = corner(i)
            path.addLine(to: enter)
            path.addQuadCurve(to: exit, control: point(i))
        }
        path.closeSubpath()
        return path
    }
}

/// A trash can (trapezoid body + lid + handle) with three short
/// horizontal lines to its right (Flutter delete_sweep). The video's
/// 运行中 sheet disconnect-all button.
struct DeleteSweepIcon: View {
    var size: CGFloat = 20
    var color: Color = Color(.label)

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 24
            ZStack {
                // Lid.
                Path { path in
                    path.addRoundedRect(in: CGRect(x: 3.5 * s, y: 7.0 * s, width: 12.0 * s, height: 2.2 * s), cornerSize: CGSize(width: 1.1 * s, height: 1.1 * s))
                }
                .fill(color)
                // Lid handle.
                Path { path in
                    path.move(to: CGPoint(x: 7.5 * s, y: 7.0 * s))
                    path.addLine(to: CGPoint(x: 7.5 * s, y: 5.2 * s))
                    path.addLine(to: CGPoint(x: 11.5 * s, y: 5.2 * s))
                    path.addLine(to: CGPoint(x: 11.5 * s, y: 7.0 * s))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))
                // Body: trapezoid, wider at the top.
                Path { path in
                    path.move(to: CGPoint(x: 4.5 * s, y: 10.0 * s))
                    path.addLine(to: CGPoint(x: 14.5 * s, y: 10.0 * s))
                    path.addLine(to: CGPoint(x: 13.2 * s, y: 21.0 * s))
                    path.addLine(to: CGPoint(x: 5.8 * s, y: 21.0 * s))
                    path.closeSubpath()
                }
                .fill(color)
                // Two slits on the body, cut in the page colour so
                // they read on the sheet background.
                Path { path in
                    path.move(to: CGPoint(x: 8.0 * s, y: 12.5 * s))
                    path.addLine(to: CGPoint(x: 8.0 * s, y: 18.5 * s))
                    path.move(to: CGPoint(x: 11.0 * s, y: 12.5 * s))
                    path.addLine(to: CGPoint(x: 11.0 * s, y: 18.5 * s))
                }
                .stroke(ConcordTheme.pageBackground, style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
                // Three sweep lines to the right of the can.
                Path { path in
                    for y in [11.0, 14.5, 18.0] as [CGFloat] {
                        path.move(to: CGPoint(x: 17.5 * s, y: y * s))
                        path.addLine(to: CGPoint(x: 22.5 * s, y: y * s))
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
    }
}

/// A gavel: tilted rectangular head + handle going down-right +
/// a short horizontal base line below. The Tools 免责声明 icon
/// (the video's icon is a gavel-like shape; SF has no gavel).
struct GavelIcon: View {
    var size: CGFloat = 20
    var color: Color = Color(.label)

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 24
            ZStack {
                // Head: a rectangle rotated 45 degrees (corners
                // computed from centre (9, 8), long half-axis 6,
                // short half-axis 3, at 45 degrees).
                Path { path in
                    path.move(to: CGPoint(x: 6.88 * s, y: 1.64 * s))
                    path.addLine(to: CGPoint(x: 15.36 * s, y: 10.12 * s))
                    path.addLine(to: CGPoint(x: 11.12 * s, y: 14.36 * s))
                    path.addLine(to: CGPoint(x: 2.64 * s, y: 5.88 * s))
                    path.closeSubpath()
                }
                .fill(color)
                // Handle: from the head's lower edge down-right.
                Path { path in
                    path.move(to: CGPoint(x: 12.0 * s, y: 13.0 * s))
                    path.addLine(to: CGPoint(x: 19.0 * s, y: 20.0 * s))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2.4 * s, lineCap: .round))
                // Base line below.
                Path { path in
                    path.move(to: CGPoint(x: 3.0 * s, y: 22.0 * s))
                    path.addLine(to: CGPoint(x: 21.0 * s, y: 22.0 * s))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
    }
}

/// A horizontal usage bar like the video's config card (~6pt tall):
/// a sine-wave filled path in `color` from the left up to `progress`,
/// then a thin gray track to the right, with a small solid dot in
/// `color` at the wave's end.
/// The M3 Expressive wavy linear indicator, mirroring upstream
/// FlClash-iOS `_WavyProgressPainter` (lib/views/dashboard/widgets/
/// profiles.dart) exactly: a stroked wave up to `progress`, a gap,
/// then a flat track ending in a stop dot at the far right end.
/// The dot is the STOP dot (right end), never at the wave's leading
/// edge, and the wave is a stroke, not a fill — so at 1% the bar is
/// a tiny wavy stub + track + stop dot, never a doubled blob
/// (v0.2.205: the old fill + leading-edge dot read as two dots).
struct WavyProgressBar: View {
    var progress: Double
    var color: Color
    var trackColor: Color = Color(.systemGray5)

    // Upstream constants (_WavyProgressPainter).
    private static let stroke: CGFloat = 4
    private static let amplitude: CGFloat = 3
    private static let wavelength: CGFloat = 12
    private static let gap: CGFloat = 6
    private static let stop: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let clamped = min(1, max(0, progress))
            let mid = height / 2
            let start = Self.stroke / 2
            let end = width - Self.stroke / 2
            let split = start + (end - start) * clamped
            ZStack {
                // Stroked sine wave up to `progress`.
                if clamped > 0 {
                    Path { path in
                        path.move(to: CGPoint(x: start, y: mid))
                        var x = start
                        while x <= split {
                            path.addLine(to: CGPoint(
                                x: x,
                                y: mid + Self.amplitude * sin((x - start) / Self.wavelength * 2 * .pi)
                            ))
                            x += 1
                        }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: Self.stroke, lineCap: .round))
                }
                // Flat track after the gap.
                let trackStart = clamped > 0 ? split + Self.gap + Self.stroke : start
                if trackStart < end - Self.stop {
                    Path { path in
                        path.move(to: CGPoint(x: trackStart, y: mid))
                        path.addLine(to: CGPoint(x: end - Self.stop - Self.gap, y: mid))
                    }
                    .stroke(trackColor, style: StrokeStyle(lineWidth: Self.stroke, lineCap: .round))
                }
                // Stop dot at the far right end (only while < 100%).
                if clamped < 1 {
                    Circle()
                        .fill(color)
                        .frame(width: Self.stop, height: Self.stop)
                        .position(x: end - Self.stop / 2, y: mid)
                }
            }
            .frame(width: width, height: height)
        }
        .frame(height: 12)
    }
}

/// A "Tt" text-size glyph (MuYu's 尺寸 menu icon): a capital T
/// followed by a smaller lowercase t, like Flutter's text_fields
/// icon. SF Symbols has no Tt, so this draws the two letters as
/// Text on a shared baseline.
struct TtIcon: View {
    var size: CGFloat = 20
    var color: Color = Color(.label)

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text("T")
                .font(.system(size: size * 0.85, weight: .semibold))
            Text("t")
                .font(.system(size: size * 0.62, weight: .semibold))
        }
        .foregroundStyle(color)
        .frame(width: size, height: size)
    }
}
