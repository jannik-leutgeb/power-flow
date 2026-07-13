import SwiftUI

// MARK: - Flow model

enum SankeyNode: Hashable, Comparable {
    case adapter, battery, system, devices

    var color: Color {
        switch self {
        case .adapter: .green
        case .battery: .orange
        case .system: .blue
        case .devices: .purple
        }
    }

    var symbol: String {
        switch self {
        case .adapter: "powerplug.fill"
        case .battery: "battery.100percent"
        case .system: "laptopcomputer"
        case .devices: "cable.connector"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .adapter: "Power adapter"
        case .battery: "Battery"
        case .system: "System"
        case .devices: "Devices"
        }
    }
}

struct SankeyFlowKey: Hashable {
    let from: SankeyNode
    let to: SankeyNode
}

typealias SankeyFlowMap = [SankeyFlowKey: Double]

enum SankeyFlowBuilder {
    static let minFlowW = 0.05

    /// Maps derived flows onto source→sink bands. With two simultaneous sources
    /// (weak adapter + battery assist) each sink is fed proportionally.
    static func flows(from flows: PowerFlows, devicesVisible: Bool) -> SankeyFlowMap {
        var sources: [(SankeyNode, Double)] = []
        if flows.adapterInW > minFlowW { sources.append((.adapter, flows.adapterInW)) }
        if flows.batteryOutW > minFlowW { sources.append((.battery, flows.batteryOutW)) }

        var sinks: [(SankeyNode, Double)] = []
        if flows.systemW > minFlowW { sinks.append((.system, flows.systemW)) }
        if flows.batteryInW > minFlowW { sinks.append((.battery, flows.batteryInW)) }
        if devicesVisible, flows.devicesW > minFlowW { sinks.append((.devices, flows.devicesW)) }

        let totalSource = sources.reduce(0) { $0 + $1.1 }
        guard totalSource > 0, !sinks.isEmpty else { return [:] }

        var map = SankeyFlowMap()
        for (source, sourceWatts) in sources {
            let share = sourceWatts / totalSource
            for (sink, sinkWatts) in sinks where source != sink {
                map[SankeyFlowKey(from: source, to: sink)] = sinkWatts * share
            }
        }
        return map
    }
}

// MARK: - Tween between snapshots

/// Interpolates band widths between the previous and the newest flow map,
/// so value changes glide instead of jumping.
struct SankeyAnimator {
    private var current: SankeyFlowMap = [:]
    private var target: SankeyFlowMap = [:]
    private var start: Date = .distantPast
    private var duration: TimeInterval = 0.5

    mutating func retarget(_ next: SankeyFlowMap, at now: Date, duration: TimeInterval) {
        current = displayed(at: now)
        target = next
        start = now
        self.duration = max(0.12, duration)
    }

    mutating func snap(to next: SankeyFlowMap) {
        current = next
        target = next
        start = .distantPast
    }

    func displayed(at now: Date) -> SankeyFlowMap {
        let progress = min(max(now.timeIntervalSince(start) / duration, 0), 1)
        guard progress < 1 else { return target }
        let eased = progress * progress * (3 - 2 * progress)   // smoothstep
        var merged = SankeyFlowMap()
        for key in Set(current.keys).union(target.keys) {
            let from = current[key] ?? 0
            let to = target[key] ?? 0
            let value = from + (to - from) * eased
            if value > 0.01 { merged[key] = value }
        }
        return merged
    }
}

// MARK: - Geometry

/// Nodes are blocks that are part of the flow itself: bands attach flush to a
/// block's inner edge, labels live inside the blocks — no floating chips.
struct SankeyLayout {
    enum Side { case left, right }

    struct NodeLayout: Identifiable {
        let node: SankeyNode
        let side: Side
        var blockRect: CGRect
        var watts: Double

        var id: String { "\(node)-\(side)" }
    }

    struct BandLayout: Identifiable {
        let key: SankeyFlowKey
        var path: Path
        var centerline: Path
        var thickness: CGFloat
        var watts: Double
        /// Top edge of the band at its left/right attachment point.
        var startY: CGFloat
        var endY: CGFloat

        var id: SankeyFlowKey { key }
    }

    static let nodeWidth: CGFloat = 104
    /// Blocks never get smaller than this so their label always fits;
    /// smaller flow sums are centered on the block edge.
    static let minNodeHeight: CGFloat = 36
    private static let nodeGap: CGFloat = 12
    private static let horizontalMargin: CGFloat = 4
    private static let verticalPadding: CGFloat = 10
    private static let minBandThickness: CGFloat = 5

    var nodes: [NodeLayout] = []
    var bands: [BandLayout] = []

    private static let leftOrder: [SankeyNode] = [.adapter, .battery]
    private static let rightOrder: [SankeyNode] = [.system, .battery, .devices]

    init(flows: SankeyFlowMap, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }

        // Nodes without flow are not laid out at all — a full battery on AC
        // simply disappears from the diagram instead of showing 0 W.
        let leftNodes = Self.leftOrder.compactMap { node -> (SankeyNode, Double)? in
            let total = flows.filter { $0.key.from == node }.values.reduce(0, +)
            return total > 0 ? (node, total) : nil
        }
        let rightNodes = Self.rightOrder.compactMap { node -> (SankeyNode, Double)? in
            let total = flows.filter { $0.key.to == node }.values.reduce(0, +)
            return total > 0 ? (node, total) : nil
        }
        guard !leftNodes.isEmpty, !rightNodes.isEmpty else { return }

        func bandKeys(for node: SankeyNode, side: Side) -> [SankeyFlowKey] {
            switch side {
            case .left:
                return Self.rightOrder.compactMap { sink in
                    let key = SankeyFlowKey(from: node, to: sink)
                    return flows[key] != nil ? key : nil
                }
            case .right:
                return Self.leftOrder.compactMap { source in
                    let key = SankeyFlowKey(from: source, to: node)
                    return flows[key] != nil ? key : nil
                }
            }
        }

        // One global scale keeps a band equally thick on both of its ends.
        // Minimum node heights and minimum band thicknesses inflate small nodes,
        // so the scale is refined until the actual column heights fit.
        let available = size.height - 2 * Self.verticalPadding
        func thicknessMap(scale: CGFloat) -> [SankeyFlowKey: CGFloat] {
            flows.mapValues { max(Self.minBandThickness, CGFloat($0) * scale) }
        }
        func columnNeed(
            _ column: [(SankeyNode, Double)], side: Side,
            thickness: [SankeyFlowKey: CGFloat]
        ) -> CGFloat {
            var need = CGFloat(max(0, column.count - 1)) * Self.nodeGap
            for (node, _) in column {
                let sum = bandKeys(for: node, side: side).reduce(0) { $0 + (thickness[$1] ?? 0) }
                need += max(sum, Self.minNodeHeight)
            }
            return need
        }

        let leftTotal = leftNodes.reduce(0) { $0 + $1.1 }
        let rightTotal = rightNodes.reduce(0) { $0 + $1.1 }
        var scale = available / CGFloat(max(max(leftTotal, rightTotal), 0.001))
        for _ in 0..<4 {
            let candidate = thicknessMap(scale: scale)
            let worst = max(
                columnNeed(leftNodes, side: .left, thickness: candidate),
                columnNeed(rightNodes, side: .right, thickness: candidate)
            ) / available
            if worst <= 1.001 { break }
            scale /= worst
        }
        let thickness = thicknessMap(scale: scale)

        func bandSum(_ node: SankeyNode, _ side: Side) -> CGFloat {
            bandKeys(for: node, side: side).reduce(0) { $0 + (thickness[$1] ?? 0) }
        }

        // Place the block columns, vertically centered. The band cursor starts
        // centered on the block edge when the block is taller than its bands.
        var blockRects: [String: CGRect] = [:]
        var cursors: [String: CGFloat] = [:]

        func placeColumn(_ column: [(SankeyNode, Double)], side: Side) {
            let x = side == .left
                ? Self.horizontalMargin
                : size.width - Self.horizontalMargin - Self.nodeWidth
            let sums = column.map { bandSum($0.0, side) }
            let heights = sums.map { max($0, Self.minNodeHeight) }
            let totalHeight = heights.reduce(0, +) + CGFloat(max(0, column.count - 1)) * Self.nodeGap
            var y = max(Self.verticalPadding, (size.height - totalHeight) / 2)
            for (index, (node, watts)) in column.enumerated() {
                let rect = CGRect(x: x, y: y, width: Self.nodeWidth, height: heights[index])
                blockRects["\(node)-\(side)"] = rect
                cursors["\(node)-\(side)"] = rect.minY + (heights[index] - sums[index]) / 2
                nodes.append(NodeLayout(node: node, side: side, blockRect: rect, watts: watts))
                y = rect.maxY + Self.nodeGap
            }
        }
        placeColumn(leftNodes, side: .left)
        placeColumn(rightNodes, side: .right)

        // Bands attach flush to the block edges; consistent ordering avoids crossings.
        for source in Self.leftOrder {
            for sink in Self.rightOrder {
                let key = SankeyFlowKey(from: source, to: sink)
                guard let watts = flows[key], let bandThickness = thickness[key],
                      let leftBlock = blockRects["\(source)-\(Side.left)"],
                      let rightBlock = blockRects["\(sink)-\(Side.right)"],
                      let y0 = cursors["\(source)-\(Side.left)"],
                      let y1 = cursors["\(sink)-\(Side.right)"]
                else { continue }
                cursors["\(source)-\(Side.left)"] = y0 + bandThickness
                cursors["\(sink)-\(Side.right)"] = y1 + bandThickness

                bands.append(Self.band(
                    key: key, watts: watts, thickness: bandThickness,
                    x0: leftBlock.maxX, y0: y0, x1: rightBlock.minX, y1: y1
                ))
            }
        }
    }

    private static func band(
        key: SankeyFlowKey, watts: Double, thickness: CGFloat,
        x0: CGFloat, y0: CGFloat, x1: CGFloat, y1: CGFloat
    ) -> BandLayout {
        let controlX0 = x0 + (x1 - x0) * 0.42
        let controlX1 = x1 - (x1 - x0) * 0.42

        var path = Path()
        path.move(to: CGPoint(x: x0, y: y0))
        path.addCurve(
            to: CGPoint(x: x1, y: y1),
            control1: CGPoint(x: controlX0, y: y0),
            control2: CGPoint(x: controlX1, y: y1)
        )
        path.addLine(to: CGPoint(x: x1, y: y1 + thickness))
        path.addCurve(
            to: CGPoint(x: x0, y: y0 + thickness),
            control1: CGPoint(x: controlX1, y: y1 + thickness),
            control2: CGPoint(x: controlX0, y: y0 + thickness)
        )
        path.closeSubpath()

        let centerY0 = y0 + thickness / 2
        let centerY1 = y1 + thickness / 2
        var centerline = Path()
        centerline.move(to: CGPoint(x: x0, y: centerY0))
        centerline.addCurve(
            to: CGPoint(x: x1, y: centerY1),
            control1: CGPoint(x: controlX0, y: centerY0),
            control2: CGPoint(x: controlX1, y: centerY1)
        )

        return BandLayout(
            key: key, path: path, centerline: centerline, thickness: thickness,
            watts: watts, startY: y0, endY: y1
        )
    }
}
