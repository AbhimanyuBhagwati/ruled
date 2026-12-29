import UIKit

/// The pencils and the eraser. They look in from the edge of the page; the one in use is pulled out further.
final class ToolRail: UIView {
    var onPick: ((Tool) -> Void)?
    var onGrade: ((Grade) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?

    private(set) var tool: Tool
    private(set) var grade: Grade
    let undo = UIButton(type: .system), redo = UIButton(type: .system)

    private var tools: [ToolButton] = []
    private var card: GradeCard?
    private let engine: InkEngine
    var paper: PaperKind { didSet { if paper != oldValue { colour() } } }
    /// Beside the page instead of on it.
    var onDesk = false { didSet { if onDesk != oldValue { colour() } } }
    /// How far they look in, as a share of the usual: a page in a small window has a narrow margin.
    var reach: CGFloat = 1 { didSet { if reach != oldValue { setNeedsLayout() } } }
    /// For people who write with the left hand.
    var onRight: Bool { didSet { setNeedsLayout() } }
    /// Out of the way while the Pencil writes where they are.
    private(set) var ducked = false
    /// The touch that is down belongs to a line and presses nothing here.
    private var deaf = false

    static let step: CGFloat = 52
    static let size = CGSize(width: 112, height: step * 5 + 12 + 44)

    init(engine: InkEngine, tool: Tool, grade: Grade, paper: PaperKind, onRight: Bool) {
        (self.engine, self.tool, self.grade, self.paper, self.onRight) = (engine, tool, grade, paper, onRight)
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        for t in Tool.allCases {
            let b = ToolButton(t)
            b.addAction(UIAction { [weak self] _ in self?.tapped(t) }, for: .touchUpInside)
            tools.append(b)
            addSubview(b)
        }
        undo.addAction(UIAction { [weak self] _ in if self?.deaf == false { self?.onUndo?() } }, for: .touchUpInside)
        redo.addAction(UIAction { [weak self] _ in if self?.deaf == false { self?.onRedo?() } }, for: .touchUpInside)
        for (b, name, symbol) in [(undo, "Undo", "arrow.uturn.backward"), (redo, "Redo", "arrow.uturn.forward")] {
            b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)), for: .normal)
            b.accessibilityLabel = name
            b.accessibilityIdentifier = name.lowercased()
            addSubview(b)
        }
        colour()
        mark()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func colour() {
        let ink = onDesk ? Desk.words : Tone(paper).ink
        undo.tintColor = ink
        redo.tintColor = ink
        tools.first?.night = paper == .night
        closeCard()
    }

    // MARK: Which one

    func pick(_ new: Tool, animated: Bool = true) {
        tool = new
        closeCard()
        mark()
        guard animated else { setNeedsLayout(); return }
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.4, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
    }

    private func tapped(_ t: Tool) {
        guard !deaf else { return }
        if t != tool {
            pick(t)
            onPick?(t)
        } else if t == .graphite {
            card == nil ? openCard() : closeCard()
        }
    }

    private func mark() {
        for b in tools {
            b.accessibilityTraits = b.tool == tool ? [.button, .selected] : .button
            b.accessibilityHint = b.tool == .graphite && b.tool == tool ? "Tap again for a finer or a broader lead" : nil
        }
    }

    // MARK: Where they are

    override func layoutSubviews() {
        super.layoutSubviews()
        for (i, b) in tools.enumerated() {
            let out: CGFloat = ducked ? -Self.size.width : b.tool == tool ? -8 - (1 - reach) * 40 : -46 - (1 - reach) * 24
            b.frame = CGRect(x: onRight ? bounds.width - Self.size.width - out : out, y: CGFloat(i) * Self.step, width: Self.size.width, height: Self.step)
            b.mirrored = onRight
        }
        let y = Self.step * 5 + 12
        for (i, b) in [undo, redo].enumerated() {
            let aside: CGFloat = ducked ? (onRight ? 100 : -100) : 0
            b.frame = CGRect(x: (onRight ? bounds.width - 96 : 4) + CGFloat(i) * 46 + aside, y: y, width: 46, height: 44)
        }
        if let card, let first = tools.first {
            card.center = CGPoint(x: onRight ? first.frame.minX - card.bounds.width / 2 - 4 : first.frame.maxX + card.bounds.width / 2 + 4, y: first.frame.midY)
        }
    }

    func duck(_ away: Bool) {
        guard away != ducked else { return }
        ducked = away
        closeCard()
        UIView.animate(withDuration: away ? 0.16 : 0.34, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, away ? .curveEaseOut : .curveEaseInOut]) {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
    }

    func isTool(_ view: UIView) -> Bool {
        view.isDescendant(of: self) && !(card.map { view.isDescendant(of: $0) } ?? false)
    }

    /// The Pencil that came down here writes. The tools make room, and what it touches is not pressed.
    func leaveAlone() {
        deaf = true
        duck(true)
    }

    /// The Pencil is up again.
    func listen() { DispatchQueue.main.async { self.deaf = false } }

    /// Between the tools there is paper, and paper is for writing.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        subviews.contains { !$0.isHidden && $0.point(inside: convert(point, to: $0), with: event) }
    }

    // MARK: How thick

    func closeCard() {
        guard let old = card else { return }
        card = nil
        UIView.animate(withDuration: 0.14, animations: { old.alpha = 0; old.transform = CGAffineTransform(scaleX: 0.94, y: 0.94) }) { _ in old.removeFromSuperview() }
    }

    private func openCard() {
        let new = GradeCard(engine, paper, grade) { [weak self] g in
            self?.grade = g
            self?.onGrade?(g)
            self?.closeCard()
        }
        card = new
        addSubview(new)
        setNeedsLayout()
        layoutIfNeeded()
        new.alpha = 0
        new.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0) { new.alpha = 1; new.transform = .identity }
        UIAccessibility.post(notification: .layoutChanged, argument: new)
    }
}

/// One of the things in the margin.
private final class ToolButton: UIControl {
    let tool: Tool
    private let picture = UIImageView()
    private static let names: [Tool: String] = [.graphite: "Pencil", .blue: "Blue pencil", .red: "Red pencil", .yellow: "Yellow highlighter", .eraser: "Eraser"]

    var night = false { didSet { if night != oldValue { picture.image = Self.draw(tool, night) } } }
    var mirrored = false { didSet { picture.transform = mirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity } }

    init(_ tool: Tool) {
        self.tool = tool
        super.init(frame: .zero)
        picture.image = Self.draw(tool, false)
        picture.contentMode = .center
        addSubview(picture)
        isAccessibilityElement = true
        accessibilityLabel = Self.names[tool]
        accessibilityIdentifier = "tool.\(tool)"
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.bounds = bounds
        picture.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override var isHighlighted: Bool {
        didSet { UIView.animate(withDuration: 0.12) { self.picture.alpha = self.isHighlighted ? 0.82 : 1 } }
    }

    private static func draw(_ tool: Tool, _ night: Bool) -> UIImage? {
        let size = CGSize(width: ToolRail.size.width, height: 46), scale: CGFloat = 3
        guard let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: scale, y: -scale)
        c.translateBy(x: 0, y: -size.height)
        PencilArt.draw(tool, c, size, night: night)
        return c.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
    }
}

/// Three leads to choose from, each shown by a line drawn with it.
private final class GradeCard: UIView {
    init(_ engine: InkEngine, _ paper: PaperKind, _ now: Grade, _ pick: @escaping (Grade) -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 3 * 74 + 12, height: 62))
        let tone = Tone(paper)
        backgroundColor = tone.card
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.24
        layer.shadowRadius = 9
        layer.shadowOffset = CGSize(width: 0, height: 3)
        for (i, g) in Grade.allCases.enumerated() {
            let b = UIButton(type: .custom)
            b.frame = CGRect(x: 6 + CGFloat(i) * 74, y: 6, width: 74, height: 50)
            b.setImage(Self.sample(engine, paper, g), for: .normal)
            b.layer.cornerRadius = 11
            b.layer.cornerCurve = .continuous
            b.backgroundColor = g == now ? tone.ink.withAlphaComponent(0.20) : .clear
            b.accessibilityLabel = ["Fine", "Medium", "Broad"][i]
            b.accessibilityIdentifier = "grade.\(g)"
            if g == now { b.accessibilityTraits = [.button, .selected] }
            b.addAction(UIAction { _ in pick(g) }, for: .touchUpInside)
            addSubview(b)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A real line, cut out of the page it was drawn on.
    private static func sample(_ engine: InkEngine, _ paper: PaperKind, _ grade: Grade) -> UIImage? {
        let size = SIMD2<Float>(240, 40)
        var look = Look(paper, .plain, page: size)
        let card = Tone(paper).card.cgColor.components ?? [1, 1, 1, 1]
        look.paper = colour(UInt32(card[0] * 255 + 0.5) << 16 | UInt32(card[1] * 255 + 0.5) << 8 | UInt32(card[2] * 255 + 0.5))
        look.mottle = 0
        var line = Stroke(tool: .graphite, grade: grade, seed: 7)
        for i in 0 ... 60 {
            let t = Float(i) / 60
            line.nodes.append(Node(x: 172 + 48 * t, y: 20 - sin(t * 3 * .pi) * 7 * (1 - t * 0.4), force: 0.30 * min(t * 12, 1), altitude: 0.95, azimuth: 0.8, time: t))
        }
        let info = PageInfo(id: UUID(), created: .now, width: size.x, height: size.y, edition: 0)
        guard let leaf = try? Leaf(InkPage(info: info, strokes: [line], device: engine.device), number: nil, scale: 3, look: look, engine),
              let all = engine.picture(leaf, look: look, scale: 3),
              let cut = all.cropping(to: CGRect(x: 164 * 3, y: 0, width: 64 * 3, height: 40 * 3)),
              let mask = Self.clear(cut, look) else { return nil }
        return UIImage(cgImage: mask, scale: 3, orientation: .up)
    }

    /// Makes the paper see-through, so that the chosen line can stand on another colour.
    private static func clear(_ image: CGImage, _ look: Look) -> CGImage? {
        guard let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let dots = c.data?.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4) else { return nil }
        let paper = Float(dots[1]), ink: Float = look.night > 0 ? 216 : 38
        let shade = UInt8(ink)
        for i in stride(from: 0, to: image.width * image.height * 4, by: 4) {
            let a = min(max((Float(dots[i + 1]) - paper) / (ink - paper), 0), 1)
            let v = UInt8(Float(shade) * a)
            (dots[i], dots[i + 1], dots[i + 2], dots[i + 3]) = (v, v, v, UInt8(a * 255))
        }
        return c.makeImage()
    }
}
