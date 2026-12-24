import ShapeshiftCore
import SwiftUI

/// The radial wheel, built from native Liquid Glass.
struct WheelView: View {
    static let canvas: CGFloat = 600

    @Bindable var model: WheelModel
    @Namespace private var glassSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var failures = 0

    private var g: WheelGeometry { model.geometry }
    private var center: CGPoint { CGPoint(x: Self.canvas / 2, y: Self.canvas / 2) }
    private var isChoosing: Bool { model.phase == .choosing }

    /// Radii of the drawn rings (slightly inside the hit-test radii so gaps read as gaps).
    private var innerRing: (inner: Double, outer: Double) { (g.hubRadius + 8, g.innerRadius) }
    private var outerRing: (inner: Double, outer: Double) { (g.innerRadius + 9, g.outerRadius) }

    var body: some View {
        ZStack {
            // Liquid Glass is composited by the system, so the window's own pixels are transparent there
            // and macOS would send clicks straight through to Finder. This nearly invisible disc makes the
            // whole wheel clickable.
            Circle()
                .fill(Color.black.opacity(0.012))
                .frame(width: g.dismissRadius * 2, height: g.dismissRadius * 2)
                .allowsHitTesting(false)
            if case .message(let symbol, let title, let detail) = model.phase {
                messageCard(symbol: symbol, title: title, detail: detail)
            } else {
                wheel
                resultCapsule
                    .position(x: center.x, y: center.y + g.outerRadius + 40)
            }
        }
        .frame(width: Self.canvas, height: Self.canvas)
        .scaleEffect(appeared || reduceMotion ? 1 : 0.85)
        .opacity(appeared ? 1 : 0)
        .blur(radius: appeared || reduceMotion ? 0 : 10)
        .keyframeAnimator(initialValue: 0.0, trigger: failures) { content, x in
            content.offset(x: x)
        } keyframes: { _ in
            KeyframeTrack {
                SpringKeyframe(14, duration: 0.07)
                SpringKeyframe(-11, duration: 0.08)
                SpringKeyframe(7, duration: 0.08)
                SpringKeyframe(0, duration: 0.12)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) { appeared = true }
        }
        .onChange(of: model.phase) { _, phase in
            if case .failure = phase { failures += 1 }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: model.hit)
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: model.phase)
        .preferredColorScheme(nil)
    }

    // MARK: Wheel

    private var wheel: some View {
        ZStack {
            // Glass only. Labels live in a separate layer above, so later glass never refracts them.
            GlassEffectContainer(spacing: 2) {
                ZStack {
                    // Removing the slices (instead of fading them) lets the container morph them
                    // into the hub: the "collapse into the center" moment.
                    if isChoosing {
                        ForEach(Array(model.options.enumerated()), id: \.element.id) { index, option in
                            sliceGlass(index, option)
                        }
                    }
                    if let (active, option) = openFan {
                        ForEach(Array(option.presets.enumerated()), id: \.offset) { index, _ in
                            presetGlass(index, of: option, at: active)
                        }
                    }
                    hubGlass
                }
            }
            ForEach(Array(model.options.enumerated()), id: \.element.id) { index, option in
                sliceLabel(index, option)
            }
            if let (active, option) = openFan {
                ForEach(Array(option.presets.enumerated()), id: \.offset) { index, preset in
                    presetLabel(index, preset, of: option, at: active)
                }
            }
            hubContent
        }
        .frame(width: Self.canvas, height: Self.canvas)
    }

    /// The format whose preset fan is showing, if any.
    private var openFan: (Int, WheelOption)? {
        guard isChoosing, let active = model.activeIndex, model.options[active].presets.count > 1 else { return nil }
        return (active, model.options[active])
    }

    private func isSliceActive(_ index: Int) -> Bool { isChoosing && model.hit.formatIndex == index }

    private func point(radius: Double, angle: Double) -> CGPoint {
        CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }

    // MARK: Format slices

    private func sliceGlass(_ index: Int, _ option: WheelOption) -> some View {
        let (start, end) = g.sliceAngles(index, count: model.options.count)
        let active = isSliceActive(index)
        let shape = RingSegment(start: start, end: end, innerRadius: innerRing.inner, outerRadius: innerRing.outer,
                                gap: 7, cornerRadius: 18)
        let glass: Glass = active ? .regular.tint(option.target.accent.opacity(0.78)).interactive() : .regular.interactive()
        return Color.clear
            .frame(width: Self.canvas, height: Self.canvas)
            .glassEffect(glass, in: shape)
            .glassEffectID("format-\(option.target.rawValue)", in: glassSpace)
            .modifier(SliceMotion(index: index, active: active, choosing: isChoosing, appeared: appeared,
                                  reduceMotion: reduceMotion, lift: 1.05))
    }

    private func sliceLabel(_ index: Int, _ option: WheelOption) -> some View {
        let active = isSliceActive(index)
        let mid = (innerRing.inner + innerRing.outer) / 2 + 2
        return VStack(spacing: 5) {
            Image(systemName: option.target.symbolName)
                .font(.system(size: 20, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(option.target.accent))
                .symbolEffect(.bounce, value: active)
            Text(option.target.displayName)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .shadow(color: .black.opacity(active ? 0.22 : 0), radius: 2, y: 1)
        .frame(width: 78)
        .position(point(radius: mid, angle: g.sliceCenter(index, count: model.options.count)))
        .frame(width: Self.canvas, height: Self.canvas)
        .modifier(SliceMotion(index: index, active: active, choosing: isChoosing, appeared: appeared,
                              reduceMotion: reduceMotion, lift: 1.05))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Convert to \(option.target.displayName)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: Preset fan

    private func presetAngles(_ index: Int, _ option: WheelOption, _ format: Int) -> (start: Double, end: Double) {
        g.presetAngles(index, presetCount: option.presets.count, format: format, formatCount: model.options.count)
    }

    private func presetGlass(_ index: Int, of option: WheelOption, at format: Int) -> some View {
        let (start, end) = presetAngles(index, option, format)
        let active = model.activePresetIndex == index
        let shape = RingSegment(start: start, end: end, innerRadius: outerRing.inner, outerRadius: outerRing.outer,
                                gap: 7, cornerRadius: 16)
        let glass: Glass = active ? .regular.tint(option.target.accent.opacity(0.78)).interactive() : .regular.interactive()
        return Color.clear
            .frame(width: Self.canvas, height: Self.canvas)
            .glassEffect(glass, in: shape)
            .glassEffectID("preset-\(index)", in: glassSpace)
            .scaleEffect(active && !reduceMotion ? 1.035 : 1)
    }

    private func presetLabel(_ index: Int, _ preset: Preset, of option: WheelOption, at format: Int) -> some View {
        let (start, end) = presetAngles(index, option, format)
        let active = model.activePresetIndex == index
        let isDefault = model.activePresetIndex == nil && preset == option.defaultPreset
        let mid = (outerRing.inner + outerRing.outer) / 2
        return VStack(spacing: 2) {
            Text(preset.displayName)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            Text(preset.detail)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .opacity(active ? 0.85 : 0.6)
            Circle()
                .frame(width: 4, height: 4)
                .foregroundStyle(option.target.accent)
                .opacity(isDefault ? 1 : 0)
        }
        .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .shadow(color: .black.opacity(active ? 0.22 : 0), radius: 2, y: 1)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(width: 88)
        .offset(y: 3)
        .position(point(radius: mid, angle: (start + end) / 2))
        .frame(width: Self.canvas, height: Self.canvas)
        .scaleEffect(active && !reduceMotion ? 1.035 : 1)
        .transition(.opacity.combined(with: .scale(scale: 0.92)))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(option.target.displayName), \(preset.displayName), \(preset.detail)")
    }

    // MARK: Hub

    private var hubRadius: Double { g.hubRadius - 2 }

    private var hubGlass: some View {
        Circle()
            .fill(.clear)
            .frame(width: hubRadius * 2, height: hubRadius * 2)
            .glassEffect(.regular.tint(hubTint).interactive(), in: Circle())
            .glassEffectID("hub", in: glassSpace)
            .scaleEffect(hubScale)
            .position(center)
    }

    private var hubContent: some View {
        let r = hubRadius
        return ZStack {
            switch model.phase {
            case .success:
                Image(systemName: "checkmark")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            case .failure:
                Image(systemName: "exclamationmark")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            default:
                thumbnail
                    .transition(.opacity)
            }
            if case .converting(let progress) = model.phase {
                Circle()
                    .stroke(.white.opacity(0.18), lineWidth: 3.5)
                    .frame(width: r * 2 - 10, height: r * 2 - 10)
                Circle()
                    .trim(from: 0, to: max(0.04, progress))
                    .stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: r * 2 - 10, height: r * 2 - 10)
                    .animation(.easeOut(duration: 0.25), value: progress)
            }
        }
        .frame(width: r * 2, height: r * 2)
        .scaleEffect(hubScale)
        .position(center)
        .allowsHitTesting(false)
        .accessibilityLabel(model.title)
    }

    private var hubTint: Color {
        switch model.phase {
        case .success: Color(red: 0.2, green: 0.78, blue: 0.42).opacity(0.75)
        case .failure: Color(red: 1, green: 0.3, blue: 0.3).opacity(0.75)
        case .converting: (model.pending?.option.target.accent ?? .accentColor).opacity(0.5)
        default: .clear
        }
    }

    private var hubScale: CGFloat {
        switch model.phase {
        case .converting, .success, .failure: reduceMotion ? 1 : 1.12
        default: model.hit == .center ? 1 : 0.96
        }
    }

    private var thumbnail: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let image = model.thumbnail {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "doc")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)

            if model.files.count > 1 {
                Text("\(model.files.count)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(Color.accentColor))
                    .offset(x: 10, y: -8)
            }
        }
    }

    // MARK: Capsule

    private var capsuleKey: String {
        switch model.phase {
        case .choosing: "choosing"
        case .converting: "converting"
        case .success: "success"
        case .failure: "failure"
        case .message: "message"
        }
    }

    private var resultCapsule: some View {
        HStack(spacing: 8) {
            switch model.phase {
            case .converting:
                Text("Converting \(model.title)…")
                    .foregroundStyle(.secondary)
            case .success(let text):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(text)
            case .failure(let text):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(text)
            default:
                Text(model.title)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 200)
                Image(systemName: model.pending == nil ? "circle.fill" : "arrow.right")
                    .font(.system(size: model.pending == nil ? 3 : 11, weight: .bold))
                    .foregroundStyle(.tertiary)
                Text(model.pending == nil ? model.fileSizeLine : model.resultLine)
                    .contentTransition(.numericText())
                if model.pending == nil {
                    Text("Drag to a format")
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .lineLimit(1)
        .id(capsuleKey)
        .transition(.blurReplace)
        .padding(.horizontal, 16)
        .frame(height: 36)
        .glassEffect(.regular, in: Capsule())
        .fixedSize()
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : -16)
        .animation(.spring(response: 0.45, dampingFraction: 0.8).delay(reduceMotion ? 0 : 0.08), value: appeared)
    }

    // MARK: Message

    private func messageCard(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .symbolEffect(.bounce, value: appeared)
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            Text(detail)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

/// Shared motion for a format slice's glass and its label, so they move as one.
private struct SliceMotion: ViewModifier {
    let index: Int
    let active: Bool
    let choosing: Bool
    let appeared: Bool
    let reduceMotion: Bool
    let lift: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(active && !reduceMotion ? lift : 1)
            .scaleEffect(choosing || reduceMotion ? 1 : 0.55)
            .opacity(choosing ? 1 : 0)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.72)
            .animation(.spring(response: 0.42, dampingFraction: 0.72).delay(reduceMotion ? 0 : Double(index) * 0.02),
                       value: appeared)
    }
}
