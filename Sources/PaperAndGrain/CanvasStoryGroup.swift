import SwiftUI

/// Uses the backdrop and grip as drag surfaces underneath the independently editable text,
/// and exposes corner and edge resize handles when selected.
struct CanvasStoryGroup<Content: View>: View {
    let frame: CGRect
    let bounds: CGRect
    let backdrops: [CGRect]
    let alignmentTargets: [CGRect]
    let selected: Bool
    var outlined = false
    var minimumSize = CGSize(width: 88, height: 44)
    var moveSpace: CoordinateSpace = .global
    let moveLabel: String
    let onSelect: () -> Void
    let onNudge: (CGSize) -> Bool
    let onMove: (CGSize) -> Void
    var onResize: ((CGRect) -> Void)? = nil
    /// Set while the story belongs to a selection of several objects: a drag moves the whole selection.
    var groupMove: ((_ translation: CGSize, _ ended: Bool) -> Void)? = nil
    @ViewBuilder let content: (_ liveFrame: CGRect?) -> Content

    @GestureState private var dragPreview: CanvasAlignment.Result?
    @GestureState private var isResizing = false
    @State private var shownResize: CanvasAlignment.Result?
    @State private var settlingFrame: CGRect?

    var body: some View {
        let activeResize = isResizing ? shownResize : nil
        let liveFrame = activeResize?.frame ?? settlingFrame
        let visibleFrame = liveFrame ?? frame
        let translation = liveFrame == nil ? (dragPreview.map { offset(to: $0.frame) } ?? .zero) : .zero
        ZStack(alignment: .topLeading) {
            if !backdrops.isEmpty {
                let hitBackdrops = liveFrame.map { CanvasStoryGrip.mappedBackdrops(backdrops, from: frame, to: $0) } ?? backdrops
                Color.clear
                    .contentShape(Path { $0.addRects(hitBackdrops) })
                    .gesture(drag)
                    .accessibilityHidden(true)
            }
            content(liveFrame)
            if selected || outlined {
                let outlineStyle = StrokeStyle(lineWidth: selected ? 1.5 : 2, dash: selected ? [4, 3] : [])
                Rectangle()
                    .strokeBorder(.tint, style: outlineStyle)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .frame(width: visibleFrame.width, height: visibleFrame.height)
                    .overlay {
                        if selected, !outlined, onResize != nil {
                            CanvasResizeHandles(size: visibleFrame.size, showsWidthHandles: true,
                                                showsHeightHandles: true,
                                                widthGesture: { resizeDrag($0, axis: .horizontal) },
                                                heightGesture: { resizeDrag($0, axis: .vertical) },
                                                gesture: { resizeDrag($0, axis: .both) })
                        }
                    }
                    .position(x: visibleFrame.midX, y: visibleFrame.midY)
            }
            grip(for: visibleFrame)
        }
        .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        .offset(translation)
        .preference(key: CanvasGuidePreference.self, value: activeResize?.guides ?? dragPreview?.guides ?? [])
        .onChange(of: frame) { _, _ in settlingFrame = nil }
        .task(id: settlingFrame) {
            guard settlingFrame != nil else { return }
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { settlingFrame = nil }
        }
    }

    private enum ResizeAxis { case both, horizontal, vertical }

    private func grip(for targetFrame: CGRect) -> some View {
        let grip = CanvasStoryGrip.frame(for: targetFrame, in: bounds)
        return Button(action: onSelect) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(selected ? .white : Color.accentColor)
                .frame(width: 22, height: 22)
                .background(selected ? Color.accentColor : .white.opacity(0.94), in: RoundedRectangle(cornerRadius: 4))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor.opacity(0.35)) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(moveLabel)
        .accessibilityLabel(moveLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .canvasArrowKeys(perform: onNudge)
        .gesture(drag)
        .position(x: grip.midX, y: grip.midY)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: moveSpace)
            .updating($dragPreview) { event, state, _ in
                guard groupMove == nil else { return }
                state = destination(event.translation)
            }
            .onChanged { event in groupMove?(event.translation, false) }
            .onEnded { event in
                if let groupMove {
                    groupMove(event.translation, true)
                    return
                }
                onSelect()
                let delta = offset(to: destination(event.translation).frame)
                if delta != .zero { onMove(delta) }
            }
    }

    private func resizeDrag(_ corner: CanvasCorner, axis: ResizeAxis) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: moveSpace)
            .updating($isResizing) { _, active, _ in active = true }
            .onChanged { value in
                shownResize = resizeDestination(value.translation, corner: corner, axis: axis)
            }
            .onEnded { value in
                let result = shownResize ?? resizeDestination(value.translation, corner: corner, axis: axis)
                shownResize = nil
                if !selected { onSelect() }
                if result.frame != frame, let onResize {
                    settlingFrame = result.frame
                    onResize(result.frame)
                }
            }
    }

    private func resizeDestination(_ translation: CGSize, corner: CanvasCorner, axis: ResizeAxis) -> CanvasAlignment.Result {
        let delta: CGSize
        switch axis {
        case .both: delta = translation
        case .horizontal: delta = CGSize(width: translation.width, height: 0)
        case .vertical: delta = CGSize(width: 0, height: translation.height)
        }
        return corner.resizeDuringDrag(frame, by: delta, in: bounds, minimumSize: minimumSize,
                                       preservesAspectRatio: false, allowsPhotoOverflow: false,
                                       alignmentTargets: [], snapsToEdges: false)
    }

    private func destination(_ offset: CGSize) -> CanvasAlignment.Result {
        CanvasAlignment.duringDrag(movedFrame(by: offset), to: alignmentTargets, edges: bounds, within: bounds)
    }

    private func movedFrame(by offset: CGSize) -> CGRect {
        frame.offsetBy(dx: min(bounds.maxX - frame.maxX, max(bounds.minX - frame.minX, offset.width)),
                       dy: min(bounds.maxY - frame.maxY, max(bounds.minY - frame.minY, offset.height)))
    }

    private func offset(to destination: CGRect) -> CGSize {
        CGSize(width: destination.minX - frame.minX, height: destination.minY - frame.minY)
    }
}

enum CanvasStoryGrip {
    static func frame(for story: CGRect, in bounds: CGRect) -> CGRect {
        let x = bounds.maxX - story.maxX >= 24 ? story.maxX + 12 : min(bounds.maxX - 11, story.maxX - 11)
        let y = story.minY - bounds.minY >= 24 ? story.minY - 12 : story.minY + 11
        return CGRect(x: max(bounds.minX, x - 11), y: min(bounds.maxY - 22, y - 11), width: 22, height: 22)
    }

    /// Maps backdrops proportionally from `original` to `target` for live resize preview.
    static func mappedBackdrops(_ backdrops: [CGRect], from original: CGRect, to target: CGRect) -> [CGRect] {
        guard original.width > 0, original.height > 0 else { return backdrops }
        let sx = target.width / original.width
        let sy = target.height / original.height
        return backdrops.map { rect in
            CGRect(x: target.minX + (rect.minX - original.minX) * sx,
                   y: target.minY + (rect.minY - original.minY) * sy,
                   width: max(1, rect.width * sx),
                   height: max(1, rect.height * sy))
        }
    }
}
