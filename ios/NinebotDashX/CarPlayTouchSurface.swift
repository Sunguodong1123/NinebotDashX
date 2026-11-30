import AVFoundation
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

struct CarPlayTouchSurface: UIViewRepresentable {
    let currentImage: () -> CGImage?
    let status: String
    let sendTouches: ([TouchPoint]) -> Void

    func makeCoordinator() -> CarPlayTouchGesture { CarPlayTouchGesture(target: nil, action: nil) }

    func makeUIView(context: Context) -> CarPlayPreviewView {
        let view = CarPlayPreviewView()
        view.addGestureRecognizer(context.coordinator)
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CarPlayPreviewView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else { return nil }
        return CGSize(width: width, height: height)
    }

    func updateUIView(_ view: CarPlayPreviewView, context: Context) {
        context.coordinator.sendTouches = sendTouches
        view.currentImage = currentImage
        view.statusLabel.text = status
        view.showLatestFrame()
    }

    static func dismantleUIView(_ view: CarPlayPreviewView, coordinator: CarPlayTouchGesture) {
        view.stopDisplayUpdates()
        view.currentImage = nil
        coordinator.releaseTouches()
        coordinator.sendTouches = nil
    }
}

final class CarPlayPreviewView: UIView {
    var currentImage: (() -> CGImage?)?
    let statusLabel = UILabel()
    private let video = CALayer()
    private var image: CGImage?
    private var link: CADisplayLink?
    var imageBounds: CGRect { image == nil ? .null : video.frame }

    init() {
        super.init(frame: .zero)
        backgroundColor = .black
        clipsToBounds = true
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityLabel = "CarPlay 触控画面"
        video.contentsGravity = .resizeAspect
        layer.addSublayer(video)
        statusLabel.textColor = .white
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        addSubview(statusLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        stopDisplayUpdates()
        guard window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(showLatestFrame))
        link.preferredFramesPerSecond = 60
        link.add(to: .main, forMode: .common)
        self.link = link
        showLatestFrame()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        statusLabel.frame = bounds.insetBy(dx: 14, dy: 12)
        fitVideo()
    }

    func stopDisplayUpdates() {
        link?.invalidate()
        link = nil
    }

    @objc func showLatestFrame() {
        let latest = currentImage?()
        guard image !== latest else { return }
        let sizeChanged = image?.width != latest?.width || image?.height != latest?.height
        image = latest
        statusLabel.isHidden = latest != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.contents = latest
        if sizeChanged { fitVideo() }
        CATransaction.commit()
    }

    private func fitVideo() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let image, !bounds.isEmpty {
            video.frame = AVMakeRect(aspectRatio: CGSize(width: image.width, height: image.height), insideRect: bounds)
        } else {
            video.frame = .zero
        }
        CATransaction.commit()
    }
}

final class CarPlayTouchGesture: UIGestureRecognizer {
    var sendTouches: (([TouchPoint]) -> Void)?
    private var fingers: [UITouch: Int] = [:]
    private var nextID = 0

    // The surrounding form can scroll from outside the image. A gesture that
    // begins on the image belongs to the CarPlay surface.
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
        if let scrollView = other.view as? UIScrollView, other === scrollView.panGestureRecognizer {
            return false
        }
        return super.canBePrevented(by: other)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let surface = view as? CarPlayPreviewView else { return }
        for touch in touches {
            guard surface.imageBounds.contains(touch.location(in: surface)),
                  fingers.count < CarPlayInfo.touchContacts else {
                ignore(touch, for: event)
                continue
            }
            fingers[touch] = nextID
            nextID += 1
        }
        guard !fingers.isEmpty else { return }
        state = state == .possible ? .began : .changed
        publishTouches()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !fingers.isEmpty else { return }
        state = .changed
        publishTouches()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { fingers.removeValue(forKey: touch) }
        publishTouches()
        state = fingers.isEmpty ? .ended : .changed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        releaseTouches()
        state = .cancelled
    }

    override func reset() {
        super.reset()
        releaseTouches()
        nextID = 0
    }

    func releaseTouches() {
        guard !fingers.isEmpty else { return }
        fingers.removeAll()
        sendTouches?([])
    }

    private func publishTouches() {
        guard let surface = view as? CarPlayPreviewView, !surface.imageBounds.isEmpty else { return }
        let rect = surface.imageBounds
        let points = fingers.sorted { $0.value < $1.value }.map { touch, id in
            let point = touch.location(in: surface)
            return TouchPoint(id: id, x: (point.x - rect.minX) / rect.width, y: (point.y - rect.minY) / rect.height)
        }
        sendTouches?(points)
    }
}
