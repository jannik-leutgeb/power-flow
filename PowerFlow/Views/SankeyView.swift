import SwiftUI

/// Offscreen verification renders have no backdrop behind the window — Liquid
/// Glass would swallow the whole subtree there. Flat rendering swaps glass for
/// plain fills; the running app never sets this.
private struct FlatRenderingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var flatRendering: Bool {
        get { self[FlatRenderingKey.self] }
        set { self[FlatRenderingKey.self] = newValue }
    }
}

private extension View {
    @ViewBuilder
    func sankeyCard(flat: Bool) -> some View {
        if flat {
            background(.quaternary, in: .rect(cornerRadius: 16))
        } else {
            glassEffect(.regular, in: .rect(cornerRadius: 16))
        }
    }
}

/// Integrates the dash phase per band over time. A naive `phase = t * speed`
/// jumps whenever the speed changes (watts tween between snapshots) because
/// `t` is huge; integrating `phase += dt * speed` keeps the motion continuous —
/// watt changes alter the pace, never the position.
final class FlowPhaseClock {
    /// Dash pattern period (3 + 18) — phases wrap here to stay small.
    static let dashPeriod: Double = 21

    private var phases: [SankeyFlowKey: Double] = [:]
    private var lastDate: Date?

    static func speed(forWatts watts: Double) -> Double {
        20 + min(watts, 50) * 0.6
    }

    func advance(to date: Date, bands: [SankeyLayout.BandLayout]) -> [SankeyFlowKey: Double] {
        let elapsed = lastDate.map { date.timeIntervalSince($0) } ?? 0
        // Never rewind, and no catch-up sprint after a stalled timeline.
        let dt = min(max(elapsed, 0), 0.1)
        lastDate = date

        var result: [SankeyFlowKey: Double] = [:]
        for band in bands {
            result[band.key] = ((phases[band.key] ?? 0) + dt * Self.speed(forWatts: band.watts))
                .truncatingRemainder(dividingBy: Self.dashPeriod)
        }
        phases = result   // also prunes bands that disappeared
        return result
    }
}

/// Live Sankey diagram: sources left, consumers right, Canvas + Bezier bands.
/// Nodes are blocks within the flow itself — bands attach flush, labels sit
/// inside the blocks. The battery switches sides with charge direction.
struct SankeyView: View {
    let snapshot: PowerSnapshot?
    let interval: TimeInterval

    @State private var animator = SankeyAnimator()
    @State private var phaseClock = FlowPhaseClock()
    @State private var devicesVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.flatRendering) private var flatRendering

    var body: some View {
        Group {
            if snapshot == nil {
                Label("No data yet", systemImage: "bolt.slash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                diagram
            }
        }
        .sankeyCard(flat: flatRendering)
        .onChange(of: snapshot) { _, newSnapshot in
            guard let newSnapshot else { return }
            updateDevicesVisibility(newSnapshot.flows.devicesW)
            let flows = SankeyFlowBuilder.flows(from: newSnapshot.flows, devicesVisible: devicesVisible)
            if reduceMotion {
                animator.snap(to: flows)
            } else {
                // Tween duration is coupled to the configured update interval.
                animator.retarget(flows, at: .now, duration: min(interval * 0.6, 0.9))
            }
        }
        .onAppear {
            guard let snapshot else { return }
            updateDevicesVisibility(snapshot.flows.devicesW)
            animator.snap(to: SankeyFlowBuilder.flows(from: snapshot.flows, devicesVisible: devicesVisible))
        }
    }

    private var diagram: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let tweened = animator.displayed(at: timeline.date)
            // Before the first retarget (first frame, offscreen rendering) fall
            // back to the snapshot's own flows.
            let displayed = tweened.isEmpty ? immediateFlows : tweened
            GeometryReader { proxy in
                let layout = SankeyLayout(flows: displayed, size: proxy.size)
                ZStack {
                    Canvas { context, _ in
                        draw(layout: layout, context: &context, date: timeline.date)
                    }
                    ForEach(layout.nodes) { node in
                        SankeyNodeLabel(node: node)
                    }
                }
            }
        }
        .padding(6)
    }

    private var immediateFlows: SankeyFlowMap {
        guard let snapshot else { return [:] }
        return SankeyFlowBuilder.flows(
            from: snapshot.flows,
            devicesVisible: snapshot.flows.devicesW > 0.6
        )
    }

    /// Hysteresis so a residual hovering around the threshold does not flicker.
    private func updateDevicesVisibility(_ watts: Double) {
        if devicesVisible {
            if watts < 0.4 { devicesVisible = false }
        } else if watts > 0.8 {
            devicesVisible = true
        }
    }

    private func draw(layout: SankeyLayout, context: inout GraphicsContext, date: Date) {
        // 1) Bands — drawn first so the blocks cover the seam at the junction.
        for band in layout.bands {
            let bounds = band.path.boundingRect
            let gradient = Gradient(colors: [
                band.key.from.color.opacity(0.55),
                band.key.to.color.opacity(0.55),
            ])
            context.fill(
                band.path,
                with: .linearGradient(
                    gradient,
                    startPoint: CGPoint(x: bounds.minX, y: bounds.midY),
                    endPoint: CGPoint(x: bounds.maxX, y: bounds.midY)
                )
            )
        }

        // 2) Node blocks: rounded on the outside, flat on the flow side.
        for node in layout.nodes {
            let outer: CGFloat = 9
            let inner: CGFloat = 2
            let radii = node.side == .left
                ? RectangleCornerRadii(topLeading: outer, bottomLeading: outer,
                                       bottomTrailing: inner, topTrailing: inner)
                : RectangleCornerRadii(topLeading: inner, bottomLeading: inner,
                                       bottomTrailing: outer, topTrailing: outer)
            let path = Path(roundedRect: node.blockRect, cornerRadii: radii)
            context.fill(path, with: .color(node.node.color.opacity(0.82)))
        }

        // 3) Flow animation: dashes travel from source (left) to sink (right);
        // when the battery flips sides, the direction flips with it. The phase
        // comes from FlowPhaseClock so watt tweens change pace, not position.
        // No wattage labels on the bands — the node blocks carry the numbers.
        if !reduceMotion {
            let phases = phaseClock.advance(to: date, bands: layout.bands)
            for band in layout.bands {
                context.stroke(
                    band.centerline,
                    with: .color(.primary.opacity(0.4)),
                    style: StrokeStyle(
                        lineWidth: min(4, band.thickness * 0.4),
                        lineCap: .round,
                        dash: [3, 18],   // period == FlowPhaseClock.dashPeriod
                        dashPhase: -CGFloat(phases[band.key] ?? 0)
                    )
                )
            }
        }
    }
}

// MARK: - In-block node label

private struct SankeyNodeLabel: View {
    let node: SankeyLayout.NodeLayout

    var body: some View {
        let leading = node.side == .left
        HStack(spacing: 4) {
            if leading { icon }
            VStack(alignment: leading ? .leading : .trailing, spacing: 0) {
                Text(node.node.title)
                    .font(.caption2)
                    .opacity(0.85)
                Text(verbatim: wattsText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
            if !leading { icon }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(Color.white)
        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
        .padding(.horizontal, 7)
        .frame(width: SankeyLayout.nodeWidth, height: node.blockRect.height)
        .position(x: node.blockRect.midX, y: node.blockRect.midY)
        .accessibilityElement(children: .combine)
    }

    private var icon: some View {
        Image(systemName: node.node.symbol)
            .font(.footnote)
    }

    private var wattsText: String {
        return Formatters.watts(node.watts, digits: node.watts < 10 ? 1 : 0)
    }
}
