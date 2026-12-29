import UIKit
import simd

/// The label of a notebook, held close so that one can write on it.
final class LabelController: UIViewController, UIGestureRecognizerDelegate {
    private let id: UUID
    private let library: Library, engine: InkEngine
    private let from: CGRect
    private let done: () -> Void
    private let paper: PaperView
    private let plate = UIView(), shade = UIView(), bar = UIStackView()
    private let pencil = PencilGesture()
    private var ink: InkPage!

    init(_ id: UUID, library: Library, engine: InkEngine, from: CGRect, _ done: @escaping () -> Void) {
        (self.id, self.library, self.engine, self.from, self.done) = (id, library, engine, from, done)
        paper = PaperView(engine: engine, look: CoverArt.labelLook())
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        shade.backgroundColor = UIColor(white: 0, alpha: 0.55)
        shade.frame = view.bounds
        shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shade.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(close)))
        view.addSubview(shade)
        plate.backgroundColor = UIColor(hex: 0xFBF6E8)
        plate.layer.cornerRadius = 14
        plate.layer.cornerCurve = .continuous
        plate.layer.shadowOpacity = 0.4
        plate.layer.shadowRadius = 24
        plate.layer.shadowOffset = CGSize(width: 0, height: 10)
        plate.isAccessibilityElement = true
        plate.accessibilityIdentifier = "label.paper"
        plate.accessibilityLabel = "Label"
        plate.accessibilityTraits = .allowsDirectInteraction
        plate.addSubview(paper)
        view.addSubview(plate)

        for (name, action) in [("Undo", #selector(undo)), ("Wipe clean", #selector(wipe)), ("Done", #selector(close))] {
            var look = UIButton.Configuration.filled()
            look.title = name
            look.baseBackgroundColor = name == "Done" ? UIColor(hex: 0xF1B22F) : UIColor(hex: 0x57534A)
            look.baseForegroundColor = name == "Done" ? UIColor(hex: 0x2B2A26) : Desk.words
            look.cornerStyle = .capsule
            look.contentInsets = .init(top: 12, leading: 22, bottom: 12, trailing: 22)
            let b = UIButton(configuration: look)
            b.addTarget(self, action: action, for: .touchUpInside)
            bar.addArrangedSubview(b)
        }
        bar.spacing = 14
        view.addSubview(bar)

        pencil.delegate = self
        // Whoever has no Pencil at hand may write here with a finger.
        pencil.allowedTouchTypes = [UITouch.TouchType.pencil.rawValue as NSNumber, UITouch.TouchType.direct.rawValue as NSNumber]
        pencil.onDown = { [weak self] t in
            guard let self else { return false }
            paper.beginLine(.graphite, .broad, at: t.timestamp)
            return true
        }
        pencil.onMove = { [weak self] a, b in guard let self else { return }; paper.extendLine(a.map(report), expecting: b.map(report)) }
        pencil.onCorrect = { [weak self] t in
            guard let self, let key = t.estimationUpdateIndex?.intValue else { return }
            let n = report(t).node
            paper.correct(key) { ($0.force, $0.altitude, $0.azimuth) = (n.force, n.altitude, n.azimuth) }
        }
        pencil.onUp = { [weak self] a in guard let self else { return }; paper.extendLine(a.map(report), expecting: []); paper.endLine(); wrote() }
        pencil.onCancel = { [weak self] in self?.paper.dropLine() }
        plate.addGestureRecognizer(pencil)
        let look = paper.look
        ink = InkPage(info: PageInfo(id: UUID(), created: .now, width: look.page.x, height: look.page.y, edition: 0), strokes: library.label(of: id), device: engine.device)
        wrote()
    }

    private func report(_ t: UITouch) -> Report { t.report(in: paper, corner: paper.corner, zoom: paper.zoom) }

    private var close_: CGRect {
        let size = CoverArt.labelSize, scale = min((view.bounds.width - 120) / CGFloat(size.x), 1.75)
        let s = CGSize(width: CGFloat(size.x) * scale, height: CGFloat(size.y) * scale)
        return CGRect(x: (view.bounds.width - s.width) / 2, y: view.bounds.height * 0.42 - s.height / 2, width: s.width, height: s.height).insetBy(dx: -18, dy: -18)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard plate.transform == .identity else { return }
        plate.frame = close_
        paper.frame = plate.bounds.insetBy(dx: 18, dy: 18)
        let zoom = paper.bounds.width / CGFloat(CoverArt.labelSize.x)
        if paper.leaf == nil || abs(paper.zoom - zoom) > 0.001 {
            paper.zoom = zoom
            if let leaf = try? Leaf(ink, number: nil, scale: Float(zoom * paper.dots), look: paper.look, engine) { paper.show(leaf) }
        }
        let size = bar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        bar.frame = CGRect(x: (view.bounds.width - size.width) / 2, y: plate.frame.maxY + 28, width: size.width, height: size.height)
    }

    /// Comes up from the cover and goes back there.
    private var small: CGAffineTransform {
        let to = close_
        return CGAffineTransform(translationX: from.midX - to.midX, y: from.midY - to.midY).scaledBy(x: from.width / to.width, y: from.width / to.width)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        plate.transform = small
        shade.alpha = 0
        bar.alpha = 0
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0) { self.plate.transform = .identity; self.shade.alpha = 1; self.bar.alpha = 1 }
    }

    private func wrote() {
        (bar.arrangedSubviews[0] as? UIButton)?.isEnabled = ink.canUndo
        (bar.arrangedSubviews[1] as? UIButton)?.isEnabled = !ink.isBlank
        plate.accessibilityValue = "\(ink.strokes.count) lines"
    }

    @objc private func undo() { if let box = ink.undo() { paper.redraw(box); wrote() } }
    @objc private func wipe() { if let box = ink.clear() { paper.redraw(box); wrote() } }

    @objc private func close() {
        paper.endLine()
        if ink.edition > 0 {
            library.saveLabel(ink.strokes, of: id)
            library.change(id) { $0.labelEdition += 1 }
        }
        done()
        UIView.animate(withDuration: 0.30, delay: 0, options: .curveEaseInOut, animations: {
            self.plate.transform = self.small
            self.shade.alpha = 0
            self.bar.alpha = 0
        }) { _ in self.dismiss(animated: false) }
    }
}
