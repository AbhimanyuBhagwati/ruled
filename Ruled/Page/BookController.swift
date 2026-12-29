import UIKit
import simd

/// An open notebook: one page at a time, the pencils beside it.
///
/// The Pencil always writes and a finger never does. One finger turns the page, or moves it when it is larger than the
/// screen; two fingers make it larger; a tap with two fingers takes back the last line, with three brings it again.
final class BookController: UIViewController {
    let id: UUID
    private let library: Library
    private let engine: InkEngine
    private var book: Notebook
    private var index: Int

    /// The pages next to the open one are kept ready.
    private var leaves: [UUID: Leaf] = [:]
    private var inks: [UUID: InkPage] = [:]
    private var preparing: Set<UUID> = []
    private var changed: Set<UUID> = []
    /// Behind the last page there is always another. It joins the notebook when somebody turns to it.
    private var spare: PageInfo

    private let paper: PaperView
    private let scroll = UIScrollView(), sheet = UIView()
    private let rail: ToolRail
    private let toShelf = UIButton(type: .system), toPages = UIButton(type: .system), more = UIButton(type: .system)
    private let pencil = PencilGesture()
    private let turnPan = UIPanGestureRecognizer(), twoTap = UITapGestureRecognizer(), threeTap = UITapGestureRecognizer()
    private var fit: CGFloat = 0
    private var laidOut = CGSize.zero
    private var before: Tool = .graphite
    private var unsaved: Date?
    private var saving: DispatchWorkItem?, wakeFingers: DispatchWorkItem?, unduck: DispatchWorkItem?
    private var turning: (forward: Bool, to: Int, from: CGFloat, right: CGFloat)?
    /// The Pencil has come down on one of the tools. A tap takes the tool; as soon as it moves it writes, there too.
    private var overTool: (touch: UITouch, from: CGPoint, reports: [Report])?
    private weak var turner: UITouch?

    /// Room for the pencils on both sides of a page that does not fill the screen.
    private static let desk: CGFloat = 92

    init(_ id: UUID, library: Library, engine: InkEngine) {
        self.id = id
        self.library = library
        self.engine = engine
        library.trim(id)
        book = library[id] ?? Notebook(cover: .black)
        let size = library.pageSize
        spare = PageInfo(id: UUID(), created: .now, width: size.x, height: size.y, edition: 0)
        index = min(max(book.at, 0), max(book.pages.count - 1, 0))
        paper = PaperView(engine: engine, look: Look(book.paper, book.ruling, page: book.pages.first?.size ?? size))
        rail = ToolRail(engine: engine, tool: Habits.tool, grade: Habits.grade, paper: book.paper, onRight: Habits.toolsOnRight)
        super.init(nibName: nil, bundle: nil)
        if book.pages.isEmpty { join() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var canBecomeFirstResponder: Bool { true }

    // MARK: Setting up

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: 0x7B7464)
        view.addSubview(paper)

        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.delaysContentTouches = false
        scroll.decelerationRate = .normal
        scroll.addSubview(sheet)
        sheet.isUserInteractionEnabled = false
        let fingers = [UITouch.TouchType.direct, .indirect, .indirectPointer].map { $0.rawValue as NSNumber }
        scroll.panGestureRecognizer.allowedTouchTypes = fingers
        scroll.pinchGestureRecognizer?.allowedTouchTypes = fingers
        scroll.isAccessibilityElement = true
        scroll.accessibilityIdentifier = "page"
        scroll.accessibilityTraits = .allowsDirectInteraction
        view.addSubview(scroll)

        turnPan.addTarget(self, action: #selector(turned))
        turnPan.maximumNumberOfTouches = 1
        twoTap.addTarget(self, action: #selector(undo))
        twoTap.numberOfTouchesRequired = 2
        threeTap.addTarget(self, action: #selector(redo))
        threeTap.numberOfTouchesRequired = 3
        for g in [turnPan, twoTap, threeTap] {
            g.allowedTouchTypes = fingers
            g.delegate = self
            scroll.addGestureRecognizer(g)
        }
        scroll.panGestureRecognizer.require(toFail: turnPan)
        if PencilGesture.finger { scroll.panGestureRecognizer.minimumNumberOfTouches = 2 }

        pencil.delegate = self
        pencil.onDown = { [weak self] in self?.pencilDown($0) ?? false }
        pencil.onMove = { [weak self] in self?.pencilMoved($0, $1) }
        pencil.onCorrect = { [weak self] in self?.pencilCorrected($0) }
        pencil.onUp = { [weak self] in self?.pencilUp($0) }
        pencil.onCancel = { [weak self] in self?.pencilCancelled() }
        view.addGestureRecognizer(pencil)
        view.addInteraction(UIPencilInteraction(delegate: self))

        rail.onPick = { [weak self] in self?.picked($0) }
        rail.onGrade = { Habits.grade = $0 }
        rail.onUndo = { [weak self] in self?.undo() }
        rail.onRedo = { [weak self] in self?.redo() }
        let move = UIPanGestureRecognizer(target: self, action: #selector(movedRail))
        move.allowedTouchTypes = fingers
        rail.addGestureRecognizer(move)
        view.addSubview(rail)

        for (b, name, symbol) in [(toShelf, "Notebooks", "books.vertical"), (toPages, "All pages", "square.grid.2x2"), (more, "More", "ellipsis.circle")] {
            b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .regular)), for: .normal)
            b.accessibilityLabel = name
            b.accessibilityIdentifier = name
            view.addSubview(b)
        }
        toShelf.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        toPages.addAction(UIAction { [weak self] _ in self?.showPages() }, for: .touchUpInside)
        more.showsMenuAsPrimaryAction = true
        more.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.menu() ?? []) }])
        colour()

        for name in [UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(leaving), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(trouble(_:)), name: Library.troubled, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(away), name: UIScene.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(back), name: UIScene.willEnterForegroundNotification, object: nil)
        Habits.book = id
        library.change(id) { $0.used = .now }
    }

    private func colour() {
        let tone = Tone(book.paper)
        for b in [toShelf, toPages, more] { b.tintColor = tone.ink }
        rail.paper = book.paper
        view.backgroundColor = book.paper == .night ? UIColor(hex: 0x14130F) : UIColor(hex: 0x7B7464)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        paper.frame = view.bounds
        scroll.frame = view.bounds
        if laidOut != view.bounds.size { layPage() }
        // The buttons lie on the page, away from the corners of the screen and from the red line.
        let page = pageOnScreen, edge = max(page.minX, 0), end = min(page.maxX, view.bounds.width), top = max(page.minY, 0) + 14
        toShelf.frame = CGRect(x: edge + 18, y: top, width: 48, height: 48)
        more.frame = CGRect(x: end - 66, y: top, width: 48, height: 48)
        toPages.frame = CGRect(x: end - 116, y: top, width: 48, height: 48)
        placeRail()
    }

    /// Where a page lies when nobody has moved it.
    private var pageOnScreen: CGRect {
        let width = CGFloat(paper.look.page.x) * fit, height = CGFloat(paper.look.page.y) * fit
        let side = max((view.bounds.width - width) / 2, 0)
        return CGRect(x: side, y: max((view.bounds.height - height) / 2, side > 1 ? 14 : 0), width: width, height: height)
    }

    private func placeRail() {
        let size = ToolRail.size, room = max(view.bounds.height - size.height - 100, 0)
        let y = 76 + room * min(max(Habits.toolsAt, 0), 1)
        rail.onRight = Habits.toolsOnRight
        rail.onDesk = pageOnScreen.minX > 60
        rail.reach = min(max(fit, 0.3), 1)
        rail.frame = CGRect(x: Habits.toolsOnRight ? view.bounds.width - size.width : 0, y: y, width: size.width, height: size.height)
    }

    @objc private func movedRail(_ pan: UIPanGestureRecognizer) {
        let room = max(view.bounds.height - ToolRail.size.height - 100, 1)
        Habits.toolsAt = min(max(Habits.toolsAt + pan.translation(in: view).y / room, 0), 1)
        pan.setTranslation(.zero, in: view)
        rail.closeCard()
        placeRail()
    }

    /// Lays the page out for the size of the window.
    private func layPage() {
        paper.finishTurn()
        laidOut = view.bounds.size
        let size = CGSize(width: CGFloat(paper.look.page.x), height: CGFloat(paper.look.page.y))
        let old = fit, share = old > 0 ? scroll.zoomScale / old : 1
        let middle = old > 0 ? CGPoint(x: (scroll.contentOffset.x + scroll.bounds.midX - scroll.bounds.minX) / scroll.zoomScale, y: max(scroll.contentOffset.y, 0) / scroll.zoomScale) : .zero
        fit = view.bounds.width <= size.width ? view.bounds.width / size.width : min(max((view.bounds.width - 2 * Self.desk) / size.width, 1), 1.25)
        scroll.minimumZoomScale = 0.1
        scroll.maximumZoomScale = 20
        scroll.zoomScale = 1
        sheet.frame = CGRect(origin: .zero, size: size)
        scroll.contentSize = size
        scroll.zoomScale = fit * share
        scroll.minimumZoomScale = fit
        scroll.maximumZoomScale = fit * 6
        inset()
        let rest = resting
        scroll.contentOffset = CGPoint(x: share > 1.01 ? min(max(middle.x * scroll.zoomScale - scroll.bounds.width / 2, rest.minX), rest.maxX) : rest.minX,
                                       y: min(max(middle.y * scroll.zoomScale, rest.minY), rest.maxY))
        leaves = [:]
        showPage()
        follow()
        paper.sharpen()
    }

    /// A page smaller than the screen lies in the middle of it.
    private func inset() {
        let w = sheet.frame.width, h = sheet.frame.height
        let side = max((scroll.bounds.width - w) / 2, 0), end = max((scroll.bounds.height - h) / 2, side > 1 ? 14 : 0)
        scroll.contentInset = UIEdgeInsets(top: end, left: side, bottom: end, right: side)
    }

    /// The offsets between which the page may rest.
    private var resting: CGRect {
        let i = scroll.contentInset
        let x = -i.left, y = -i.top
        return CGRect(x: x, y: y, width: max(sheet.frame.width + i.right - scroll.bounds.width - x, 0), height: max(sheet.frame.height + i.bottom - scroll.bounds.height - y, 0))
    }

    private func follow() {
        paper.zoom = scroll.zoomScale
        paper.corner = CGPoint(x: -scroll.contentOffset.x, y: -scroll.contentOffset.y)
    }

    // MARK: Pages

    private func info(_ i: Int) -> PageInfo? {
        i == book.pages.count ? spare : book.pages.indices.contains(i) ? book.pages[i] : nil
    }

    private var ink: InkPage? { info(index).flatMap { inks[$0.id] } }

    /// The page at a place in the notebook, read and drawn now if it is not ready.
    private func leaf(_ i: Int) -> Leaf? {
        guard let info = info(i) else { return nil }
        if let ready = leaves[info.id] { return ready }
        let page = inks[info.id] ?? InkPage(info: info, strokes: library.strokes(on: info.id, in: id), device: engine.device)
        inks[info.id] = page
        let new = try? Leaf(page, number: i + 1, scale: Float(fit * paper.dots), look: paper.look, engine)
        leaves[info.id] = new
        return new
    }

    /// Gets a page ready that will probably be turned to.
    private func prepare(_ i: Int) {
        guard let info = info(i), leaves[info.id] == nil, !preparing.contains(info.id) else { return }
        if inks[info.id] != nil { _ = leaf(i); return }
        preparing.insert(info.id)
        let scale = Float(fit * paper.dots), look = paper.look, fit = fit
        DispatchQueue.global(qos: .userInitiated).async { [weak self, library, engine, id] in
            let page = InkPage(info: info, strokes: library.strokes(on: info.id, in: id), device: engine.device)
            let new = try? Leaf(page, number: i + 1, scale: scale, look: look, engine)
            DispatchQueue.main.async { self?.prepared(page, new, at: i, fit: fit, look: look) }
        }
    }

    private func prepared(_ page: InkPage, _ new: Leaf?, at i: Int, fit old: CGFloat, look: Look) {
        let key = page.info.id
        preparing.remove(key)
        // Much can have happened meanwhile: somebody turned on, wrote there already, or held the iPad the other way.
        guard inks[key] == nil, old == fit, look.marginAt == paper.look.marginAt, info(i)?.id == key, abs(i - index) < 2 else { return }
        inks[key] = page
        leaves[key] = new
    }

    private func showPage() {
        guard fit > 0, let new = leaf(index) else { return }
        paper.show(new)
        update()
        // Two pages back and forth are enough; the rest is on the disk.
        let near = Set((index - 1 ... index + 1).compactMap { info($0)?.id })
        save()
        leaves = leaves.filter { near.contains($0.key) }
        inks = inks.filter { near.contains($0.key) }
        prepare(index + 1)
        prepare(index - 1)
    }

    /// The page behind the last one becomes part of the notebook.
    private func join() {
        let page = spare
        library.change(id) { $0.pages.append(page) }
        book = library[id] ?? book
        let size = library.pageSize
        spare = PageInfo(id: UUID(), created: .now, width: size.x, height: size.y, edition: 0)
    }

    private func go(to i: Int) {
        if i == book.pages.count { join() }
        index = min(max(i, 0), book.pages.count - 1)
        library.change(id) { $0.at = index }
        book = library[id] ?? book
        showPage()
        scroll.contentOffset = CGPoint(x: resting.minX, y: resting.minY)
        follow()
        paper.sharpen()
    }

    private func update() {
        rail.undo.isEnabled = ink?.canUndo ?? false
        rail.redo.isEnabled = ink?.canRedo ?? false
        scroll.accessibilityLabel = "Page \(index + 1) of \(book.pages.count)"
        let near = fit > 0 ? Int((scroll.zoomScale / fit * 100).rounded()) : 100
        scroll.accessibilityValue = "\(ink?.strokes.count ?? 0) lines" + (near > 100 ? ", enlarged to \(near) %" : "")
    }

    // MARK: Turning

    /// Where the bar is when the page has rolled off the screen.
    private static let gone = -PaperView.barRadius - 70

    private func startTurn(forward: Bool, grip: CGFloat) -> Bool {
        paper.finishTurn()
        let to = index + (forward ? 1 : -1)
        guard let here = leaf(index), let there = leaf(to) else { return false }
        let now = paper.corner, fresh = CGPoint(x: -resting.minX, y: -resting.minY)
        let over = forward ? here : there, overCorner = forward ? now : fresh
        let right = overCorner.x + CGFloat(over.page.size.x) * scroll.zoomScale
        let from = forward ? right : -PaperView.barRadius
        turning = (forward, to, from, right)
        paper.beginTurn(over, at: overCorner, above: forward ? there : here, at: forward ? fresh : now, grip: grip, bar: from)
        return true
    }

    private func finishTurn(_ all: Bool, speed: CGFloat) {
        guard let t = turning else { return }
        turning = nil
        let away = t.forward == all
        paper.endTurn(at: away ? Self.gone : t.right, speed: speed) { [weak self] in
            if all { self?.go(to: t.to) } else { self?.paper.needsPicture() }
        }
    }

    @objc private func turned(_ pan: UIPanGestureRecognizer) {
        let x = pan.translation(in: view).x
        switch pan.state {
        case .began:
            if !startTurn(forward: x < 0 || (x == 0 && pan.velocity(in: view).x < 0), grip: pan.location(in: view).y) { return }
            fallthrough
        case .changed:
            guard let t = turning else { return }
            paper.moveTurn(to: t.forward ? min(t.from + x, t.right) : min(max(t.from + x * 1.15, t.from), t.right))
        case .ended:
            guard let t = turning else { return }
            let speed = pan.velocity(in: view).x, reach = (x + speed * 0.22) * (t.forward ? -1 : 1)
            finishTurn(reach > view.bounds.width * 0.28, speed: speed)
        case .cancelled, .failed:
            finishTurn(false, speed: 0)
        default: break
        }
    }

    /// Turns a page without a hand on it.
    private func turn(_ forward: Bool) {
        guard presentedViewController == nil, !paper.isDrawing, forward || index > 0 else { return }
        guard startTurn(forward: forward, grip: view.bounds.height * 0.72) else { return }
        finishTurn(true, speed: forward ? -1400 : 1400)
    }

    @objc private func nextPage() { turn(true) }
    @objc private func pageBefore() { turn(false) }

    // MARK: Writing

    private func pencilDown(_ touch: UITouch) -> Bool {
        if touch.view?.isDescendant(of: rail) == true {
            overTool = (touch, touch.location(in: view), [])
            return true
        }
        paper.finishTurn()
        guard isOnPage(touch) else { return false }
        write(from: touch.timestamp)
        return true
    }

    private func isOnPage(_ touch: UITouch) -> Bool {
        guard let size = paper.leaf?.page.size else { return false }
        let at = report(touch).node.at
        return at.x >= 0 && at.y >= 0 && at.x <= size.x && at.y <= size.y
    }

    private func write(from time: TimeInterval) {
        rail.closeCard()
        fingers(false)
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        paper.beginLine(rail.tool, rail.grade, at: time)
    }

    private func report(_ touch: UITouch) -> Report { touch.report(in: view, corner: paper.corner, zoom: paper.zoom) }

    private func pencilMoved(_ touches: [UITouch], _ next: [UITouch]) {
        guard let p = touches.last?.location(in: view) else { return }
        if var o = overTool {
            o.reports += touches.map(report)
            overTool = o
            guard hypot(p.x - o.from.x, p.y - o.from.y) > 7, isOnPage(o.touch) else { return }
            overTool = nil
            paper.finishTurn()
            rail.leaveAlone()
            write(from: o.reports[0].at)
            paper.extendLine(o.reports, expecting: next.map(report))
        } else {
            paper.extendLine(touches.map(report), expecting: next.map(report))
        }
        if rail.frame.insetBy(dx: -14, dy: -24).contains(p) {
            unduck?.cancel()
            rail.duck(true)
        }
    }

    private func pencilCorrected(_ touch: UITouch) {
        guard let key = touch.estimationUpdateIndex?.intValue else { return }
        let true_ = report(touch).node
        func put(_ node: inout Node) {
            (node.x, node.y, node.force, node.altitude, node.azimuth) = (true_.x, true_.y, true_.force, true_.altitude, true_.azimuth)
        }
        if let i = overTool?.reports.firstIndex(where: { $0.key == key }) {
            put(&overTool!.reports[i].node)
            overTool!.reports[i].key = nil
        } else {
            paper.correct(key, put)
        }
    }

    private func pencilUp(_ touches: [UITouch]) {
        // It only tapped, and the tool under it has felt that too.
        guard overTool == nil else { overTool = nil; return }
        guard paper.isDrawing else { return }
        paper.extendLine(touches.map(report), expecting: [])
        paper.endLine()
        lifted()
        wrote()
    }

    private func pencilCancelled() {
        overTool = nil
        guard paper.isDrawing else { return }
        paper.dropLine()
        lifted()
    }

    private func lifted() {
        fingers(true)
        rail.listen()
        unduck?.cancel()
        let back = DispatchWorkItem { [weak self] in self?.rail.duck(false) }
        unduck = back
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: back)
    }

    /// While the Pencil is on the paper, and a moment after, the rest of the hand must not move anything.
    private func fingers(_ on: Bool) {
        wakeFingers?.cancel()
        let all = [scroll.panGestureRecognizer, scroll.pinchGestureRecognizer, turnPan, twoTap, threeTap].compactMap { $0 }
        guard on else { all.forEach { $0.isEnabled = false }; return }
        let wake = DispatchWorkItem { all.forEach { $0.isEnabled = true } }
        wakeFingers = wake
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: wake)
    }

    private func picked(_ tool: Tool) {
        if Habits.tool != .eraser { before = Habits.tool }
        Habits.tool = tool
    }

    private func pick(_ tool: Tool) {
        guard tool != rail.tool else { return }
        rail.pick(tool)
        picked(tool)
    }

    @objc private func undo() { change { $0.undo() } }
    @objc private func redo() { change { $0.redo() } }

    private func change(_ edit: (InkPage) -> Box?) {
        paper.finishTurn()
        guard !paper.isDrawing, let ink, let box = edit(ink) else { return }
        paper.redraw(box)
        wrote()
    }

    // MARK: Keeping

    private func wrote() {
        guard let page = info(index) else { return }
        changed.insert(page.id)
        update()
        saving?.cancel()
        let soon = DispatchWorkItem { [weak self] in self?.save() }
        saving = soon
        // In the first pause of the hand, but never later than three seconds after a line.
        let first = unsaved ?? .now
        unsaved = first
        DispatchQueue.main.asyncAfter(deadline: .now() + min(0.4, max(3 - Date.now.timeIntervalSince(first), 0)), execute: soon)
    }

    private func save() {
        saving?.cancel()
        unsaved = nil
        guard !changed.isEmpty else { return }
        for page in changed { if let ink = inks[page] { library.save(ink.strokes, on: page, in: id) } }
        let done = changed
        changed = []
        library.change(id) { b in for i in b.pages.indices where done.contains(b.pages[i].id) { b.pages[i].edition += 1 } }
        book = library[id] ?? book
    }

    @objc private func leaving() {
        save()
        let task = UIApplication.shared.beginBackgroundTask()
        library.finishWriting()
        UIApplication.shared.endBackgroundTask(task)
    }

    /// Out of sight the app needs little memory, so that iPadOS lets it live and it is there at once the next time.
    @objc private func away() {
        guard let here = info(index)?.id else { return }
        leaves = leaves.filter { $0.key == here }
    }

    @objc private func back() {
        guard fit > 0 else { return }
        prepare(index + 1)
        prepare(index - 1)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        away()
    }

    @objc private func trouble(_ note: Notification) {
        switch note.object as? Library.Trouble {
        case .unwritten(let why):
            Notice.show("Your last lines are not saved yet. \(why)", in: view, button: "Try again", stays: true) { [library] in library.tryAgain() }
        case .unreadable(let name):
            Notice.show("One page could not be read. Its file is kept as \(name).", in: view, button: "OK", stays: true)
        case nil: break
        }
    }

    private func close() {
        paper.finishTurn()
        save()
        dismiss(animated: true)
    }

    // MARK: The menu

    private func menu() -> [UIMenuElement] {
        let papers: [(PaperKind, String)] = [(.cream, "Cream"), (.legal, "Yellow"), (.green, "Green"), (.night, "Night")]
        let rulings: [(Ruling, String)] = [(.wide, "Wide"), (.college, "College"), (.plain, "None")]
        return [
            UIMenu(title: "Paper", image: UIImage(systemName: "doc.plaintext"), children: papers.map { kind, name in
                UIAction(title: name, state: book.paper == kind ? .on : .off) { [weak self] _ in self?.changeBook { $0.paper = kind } }
            }),
            UIMenu(title: "Lines", image: UIImage(systemName: "line.3.horizontal"), children: rulings.map { kind, name in
                UIAction(title: name, state: book.ruling == kind ? .on : .off) { [weak self] _ in self?.changeBook { $0.ruling = kind } }
            }),
            UIAction(title: "Pencils on the right", image: UIImage(systemName: "hand.raised"), state: Habits.toolsOnRight ? .on : .off) { [weak self] _ in
                Habits.toolsOnRight.toggle()
                self?.placeRail()
            },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Share this page", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.share(all: false) },
                UIAction(title: "Share the notebook", image: UIImage(systemName: "book.closed")) { [weak self] _ in self?.share(all: true) },
            ]),
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Tear out this page", image: UIImage(systemName: "scissors"), attributes: .destructive) { [weak self] _ in self?.tearOut() },
            ]),
        ]
    }

    private func changeBook(_ edit: (inout Notebook) -> Void) {
        paper.finishTurn()
        library.change(id, edit)
        book = library[id] ?? book
        paper.look = Look(book.paper, book.ruling, page: paper.look.page)
        colour()
        leaves = [:]
        showPage()
        paper.sharpen()
    }

    private func tearOut() {
        paper.finishTurn()
        save()
        guard let page = info(index), index < book.pages.count else { return }
        let at = index
        removed(at) { [library, id] in library.removePage(page.id, from: id) }
        Notice.show("Page \(at + 1) is torn out.", in: view, button: "Put it back") { [weak self] in
            guard let self else { return }
            library.putBack(page, at: at, in: id)
            book = library[id] ?? book
            leaves = [:]
            go(to: at)
        }
    }

    private func removed(_ at: Int, _ remove: () -> Void) {
        remove()
        book = library[id] ?? book
        leaves = [:]
        if book.pages.isEmpty { join() }
        go(to: min(at, book.pages.count - 1))
    }

    private func share(all: Bool) {
        save()
        let pages = all ? Array(book.pages.enumerated()).map { ($0.element, $0.offset + 1) } : [(book.pages[index], index + 1)]
        Press.share(pages, of: book, library, engine, from: self, at: more)
    }

    private func showPages() {
        paper.finishTurn()
        save()
        let all = PagesController(id, library: library, engine: engine, at: index) { [weak self] i in
            guard let self else { return }
            book = library[id] ?? book
            leaves = [:]
            inks = [:]
            if book.pages.isEmpty { join() }
            go(to: i)
        }
        all.modalPresentationStyle = .fullScreen
        all.modalTransitionStyle = .crossDissolve
        present(all, animated: true)
    }

    // MARK: Keys

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(title: "Undo", action: #selector(undo), input: "z", modifierFlags: .command),
         UIKeyCommand(title: "Redo", action: #selector(redo), input: "z", modifierFlags: [.command, .shift]),
         UIKeyCommand(title: "Next Page", action: #selector(nextPage), input: UIKeyCommand.inputRightArrow),
         UIKeyCommand(title: "Page Before", action: #selector(pageBefore), input: UIKeyCommand.inputLeftArrow)]
    }
}

// MARK: -

extension BookController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { sheet }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { follow() }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        inset()
        follow()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        paper.sharpen()
        update()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { paper.sharpen() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) { if !willDecelerate { paper.sharpen() } }
}

extension BookController: UIGestureRecognizerDelegate {
    /// Larger than a fingertip: the ball of the hand.
    private static let palm: CGFloat = 42

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if g === pencil {
            if let hit = touch.view, hit !== view, !hit.isDescendant(of: scroll), !rail.isTool(hit) { return false }
            // When a finger plays the Pencil, the edges are left for turning.
            let x = touch.location(in: view).x
            return !PencilGesture.finger || (x > 60 && x < view.bounds.width - 60)
        }
        if PencilGesture.finger, g === turnPan {
            let x = touch.location(in: view).x
            return x <= 60 || x >= view.bounds.width - 60
        }
        if g === turnPan {
            turner = touch
            Gauge.finger("D", touch, in: view, writing: paper.isDrawing)
        }
        return touch.majorRadius < Self.palm
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === turnPan else { return true }
        // A hand that is laid down begins as a small touch and grows.
        if let turner {
            Gauge.finger("T", turner, in: view, writing: paper.isDrawing)
            if turner.majorRadius >= Self.palm { return false }
        }
        let way = turnPan.translation(in: view), speed = turnPan.velocity(in: view)
        let x = way.x != 0 ? way.x : speed.x, y = way.y != 0 ? way.y : speed.y
        guard abs(x) > abs(y) * 1.2 else { return false }
        // A page that is larger than the screen moves first; at its end it turns.
        let forward = x < 0, rest = resting
        if forward ? scroll.contentOffset.x < rest.maxX - 1 : scroll.contentOffset.x > rest.minX + 1 { return false }
        return forward || index > 0
    }
}

extension BookController: UIPencilInteractionDelegate {
    /// The double tap on the Pencil does what the iPad's settings say.
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard !paper.isDrawing else { return }
        switch UIPencilInteraction.preferredTapAction {
        case .ignore, .runSystemShortcut: break
        case .switchPrevious: pick(before)
        default: pick(rail.tool == .eraser ? before : .eraser)
        }
    }
}
