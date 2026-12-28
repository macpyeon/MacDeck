import DeckCore
import DeckLink
import SwiftUI
import UIKit

/// 옆으로 밀어 조절하는 막대. 누른 자리로 튀지 않고 민 만큼만 움직인다.
struct SliderBar: View {
    let button: DeckLayout.Button
    @ObservedObject var levels: DeckLevels
    let failed: Bool
    let editing: Bool
    let slide: (Double) -> Void
    /// 편집 중이거나 잠긴 막대를 눌렀을 때.
    let tap: () -> Void

    /// 0...1. 지금 조절할 수 없으면 nil.
    private var value: Double? { levels.values[button.id] }
    private var locked: Bool { button.locked == true }
    private var usable: Bool { value != nil && !locked && !editing }
    private var percent: Int { Int(((value ?? 0) * 100).rounded()) }

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Color(hex: button.color) ?? Color(white: 0.13)
                Color.white.opacity(0.3).frame(width: area.size.width * (value ?? 0))
                HStack(spacing: 12) {
                    icon.frame(width: 30, height: 30)
                    Text(button.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if locked { Image(systemName: "lock.fill").font(.caption) }
                    else if value != nil { Text("\(percent)%").font(.subheadline.weight(.semibold)).monospacedDigit() }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                if usable { SlideArea(value: value ?? 0, slide: slide) }
            }
        }
        .frame(height: 68)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(failed ? Color.red : .white.opacity(0.08), lineWidth: failed ? 3 : 1)
        }
        .opacity(locked || (value == nil && !editing) ? 0.4 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture { if editing || locked { tap() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(button.title)
        .accessibilityValue(locked ? "구독하면 쓸 수 있는 칸" : value == nil ? "지금은 쓸 수 없음" : "\(percent)%")
        .accessibilityHint(editing ? "이름과 색 바꾸기" : "")
        .accessibilityAddTraits(editing || locked ? .isButton : [])
        .accessibilityAction { if editing || locked { tap() } }
        .accessibilityAdjustableAction { direction in
            guard usable, let value else { return }
            slide(min(1, max(0, value + (direction == .increment ? 0.1 : -0.1))))
        }
    }

    @ViewBuilder private var icon: some View {
        if let data = button.iconPNG, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: button.symbol).font(.system(size: 22))
        }
    }
}

/// 옆으로 미는 것만 받는다. 세로로 밀면 화면이 스크롤되고, 옆으로 밀 때 페이지가 넘어가지 않는다.
private struct SlideArea: UIViewRepresentable {
    let value: Double
    let slide: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.area = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var area: SlideArea?
        private var start = 0.0
        private var atEnd = false

        @objc func pan(_ pan: UIPanGestureRecognizer) {
            guard let area, let view = pan.view, view.bounds.width > 0 else { return }
            if pan.state == .began { start = area.value; atEnd = false }
            guard pan.state == .began || pan.state == .changed || pan.state == .ended else { return }
            let raw = start + pan.translation(in: view).x / view.bounds.width
            let value = min(1, max(0, raw))
            // 끝에 닿으면 한 번 톡 알려 준다.
            if value != raw, !atEnd { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
            atEnd = value != raw
            if value != area.value || pan.state == .ended { area.slide(value) }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
