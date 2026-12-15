import SwiftUI
import QuickCastCore

/// The radial menu. Renders a ring of selectable segments around a central hub, with a
/// highlighted hover segment. The window is positioned so the ring's center sits exactly
/// under the cursor.
struct RadialMenuView: View {
    @ObservedObject var state: OverlayState
    @ObservedObject private var settings = SettingsStore.shared
    var onSelect: (Int) -> Void

    @State private var entered = false

    private var accent: Color { Color(hex: settings.accentColorHex) }
    private var style: RingVisualStyle { settings.ringStyle }

    var body: some View {
        ZStack {
            background
            if let ring = state.ring {
                hub(ring: ring)
                ForEach(Array(ring.items.enumerated()), id: \.element.id) { index, item in
                    segment(index: index, item: item, count: ring.items.count)
                }
            }
        }
        .frame(width: RadialLayout.canvas, height: RadialLayout.canvas)
        .scaleEffect(entered || state.previewMode ? 1 : 0.62)
        .opacity(entered || state.previewMode ? 1 : 0)
        .onChange(of: state.isPresented) { _, presented in
            if presented {
                entered = false
                DispatchQueue.main.async {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) { entered = true }
                }
            } else {
                entered = false
            }
        }
    }

    // MARK: - Background

    @ViewBuilder
    private var background: some View {
        let diameter = (RadialLayout.outerRadius + 18) * 2
        switch style {
        case .glass, .liquid:
            if state.previewMode {
                Circle()
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
                    .frame(width: diameter, height: diameter)
            } else {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                    .clipShape(Circle())
                    .frame(width: diameter, height: diameter)
                    .shadow(color: .black.opacity(0.28), radius: 26, y: 9)
            }
        case .classic:
            Circle()
                .fill(Color(nsColor: .windowBackgroundColor))
                .frame(width: diameter, height: diameter)
                .shadow(color: .black.opacity(0.34), radius: 28, y: 10)
        case .minimal:
            Circle()
                .stroke(Color.primary.opacity(0.16), lineWidth: 1)
                .frame(width: diameter, height: diameter)
        case .tiles:
            EmptyView()
        }
    }

    // MARK: - Hub

    private func hub(ring: RingDefinition) -> some View {
        let hoveredTitle = state.hoveredIndex.flatMap { index in
            ring.items.indices.contains(index) ? ring.items[index].title : nil
        }
        let diameter = RadialLayout.innerRadius * 2 - 6
        return VStack(spacing: 3) {
            Text(ring.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(hoveredTitle ?? "Hover an action")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(maxWidth: 112)
                .animation(.easeInOut(duration: 0.12), value: hoveredTitle)
        }
        .frame(width: diameter, height: diameter)
        .background(hubBackground)
        .clipShape(Circle())
        .contentShape(Circle())
    }

    @ViewBuilder
    private var hubBackground: some View {
        switch style {
        case .glass, .liquid:
            if state.previewMode {
                Circle().fill(Color(nsColor: .controlBackgroundColor).opacity(0.95))
            } else {
                VisualEffectView(material: .popover, blendingMode: .withinWindow)
            }
        default:
            Circle().fill(Color.primary.opacity(0.055))
        }
    }

    // MARK: - Segments

    private func segment(index: Int, item: RingItem, count: Int) -> some View {
        let angles = RingGeometry.segmentAngles(count: count)
        let segment = angles[index]
        let mid = RingGeometry.midAngle(segment)
        let isHovered = state.hoveredIndex == index
        let iconPosition = point(angleDegrees: mid, radius: RadialLayout.itemRadius)

        return ZStack {
            if showsWedge {
                SectorShape(
                    startDegrees: segment.start,
                    endDegrees: segment.end,
                    innerRadius: RadialLayout.innerRadius,
                    outerRadius: RadialLayout.outerRadius
                )
                .fill(wedgeFill(isHovered: isHovered))
                .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isHovered)
            }

            iconNode(item: item, isHovered: isHovered)
                .position(iconPosition)
                .animation(.spring(response: 0.2, dampingFraction: 0.75), value: isHovered)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(.isButton)
                .accessibilityAddTraits(isHovered ? .isSelected : [])
        }
    }

    private var showsWedge: Bool {
        switch style {
        case .minimal, .tiles: return false
        default: return true
        }
    }

    private func wedgeFill(isHovered: Bool) -> AnyShapeStyle {
        if isHovered { return AnyShapeStyle(accent.opacity(0.85)) }
        switch style {
        case .liquid:
            return AnyShapeStyle(Color.primary.opacity(0.08))
        default:
            return AnyShapeStyle(Color.primary.opacity(0.06))
        }
    }

    private func iconNode(item: RingItem, isHovered: Bool) -> some View {
        let chipSize: CGFloat = style == .tiles ? 78 : 60
        return VStack(spacing: 3) {
            Image(systemName: item.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(isHovered ? .white : .primary)
            Text(item.title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isHovered ? .white : .primary)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(width: chipSize, height: chipSize)
        .background(
            Group {
                if style == .tiles {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(isHovered ? accent : tileFill)
                } else {
                    Circle().fill(isHovered ? accent : chipFill)
                }
            }
        )
        .scaleEffect(isHovered ? 1.1 : 1)
        .shadow(color: isHovered ? accent.opacity(0.5) : .black.opacity(0.18), radius: isHovered ? 14 : 5, y: 3)
    }

    private var chipFill: Color {
        switch style {
        case .minimal: return Color.primary.opacity(0.05)
        case .classic: return Color.primary.opacity(0.1)
        case .glass, .liquid: return Color.primary.opacity(0.08)
        case .tiles: return Color.primary.opacity(0.08)
        }
    }

    private var tileFill: Color {
        Color(nsColor: .controlBackgroundColor).opacity(0.9)
    }

    // MARK: - Geometry helper

    private func point(angleDegrees: Double, radius: CGFloat) -> CGPoint {
        let radians = angleDegrees * .pi / 180
        return CGPoint(
            x: RadialLayout.canvas / 2 + radius * CGFloat(sin(radians)),
            y: RadialLayout.canvas / 2 - radius * CGFloat(cos(radians))
        )
    }
}
