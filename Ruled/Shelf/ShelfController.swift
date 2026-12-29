import UIKit

/// The notebooks, lying on the desk.
final class ShelfController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let library: Library, engine: InkEngine, prints: Prints
    private var grid: UICollectionView!

    init(library: Library, engine: InkEngine) {
        (self.library, self.engine) = (library, engine)
        prints = Prints(library, engine)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Desk.colour
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 44
        layout.minimumInteritemSpacing = 40
        grid = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        grid.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        grid.backgroundColor = .clear
        grid.dataSource = self
        grid.delegate = self
        grid.alwaysBounceVertical = true
        grid.contentInsetAdjustmentBehavior = .never
        grid.contentInset = UIEdgeInsets(top: 112, left: 64, bottom: 64, right: 64)
        grid.register(CoverCell.self, forCellWithReuseIdentifier: "cover")
        grid.register(NewCell.self, forCellWithReuseIdentifier: "new")
        grid.accessibilityIdentifier = "shelf"
        view.addSubview(grid)
        let head = Desk.head(), title = UILabel()
        title.text = "Notebooks"
        Desk.set(title, 30, most: 40)
        title.textColor = Desk.words
        title.accessibilityTraits = .header
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(head)
        head.contentView.addSubview(title)
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: view.topAnchor), head.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            head.trailingAnchor.constraint(equalTo: view.trailingAnchor), head.heightAnchor.constraint(equalToConstant: 80),
            title.leadingAnchor.constraint(equalTo: head.leadingAnchor, constant: 64), title.centerYAnchor.constraint(equalTo: head.centerYAnchor, constant: 6),
        ])
        sheet.backgroundColor = UIColor(named: "LaunchPaper")
        sheet.frame = view.bounds
        sheet.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(sheet)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: Library.changed, object: library)
    }

    @objc private func reload() { if presentedViewController == nil { grid.reloadData() } }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        library.sort()
        grid.reloadData()
        grid.layoutIfNeeded()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        grid.collectionViewLayout.invalidateLayout()
    }

    /// Lies over the shelf until the page is there on which the app opens.
    private let sheet = UIView()

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard sheet.superview != nil else { return }
        openLast()
    }

    /// The app opens where it was left: on the page, ready to write.
    private func openLast() {
        if library.notebooks.isEmpty { library.add(Notebook(cover: .black)) }
        let last = Habits.book.flatMap { library[$0] } ?? library.notebooks[0]
        open(last.id, animated: false) { [sheet] in sheet.removeFromSuperview() }
    }

    private func open(_ id: UUID, animated: Bool, _ done: (() -> Void)? = nil) {
        guard presentedViewController == nil, library[id] != nil else { return }
        let book = BookController(id, library: library, engine: engine)
        book.modalPresentationStyle = .fullScreen
        let options = UIViewController.Transition.ZoomOptions()
        // Only the button closes a notebook: a hand that writes must not do it by accident.
        options.interactiveDismissShouldBegin = { _ in false }
        book.preferredTransition = .zoom(options: options) { [weak self] _ in self?.cell(of: id)?.board }
        present(book, animated: animated, completion: done)
    }

    private func cell(of id: UUID) -> CoverCell? {
        guard let i = library.notebooks.firstIndex(where: { $0.id == id }) else { return nil }
        return grid.cellForItem(at: IndexPath(item: i, section: 0)) as? CoverCell
    }

    private var width: CGFloat {
        let room = view.bounds.width - 128, columns = max((room / 250).rounded(.down), 2)
        return min(((room - (columns - 1) * 40) / columns).rounded(.down), 260)
    }

    func collectionView(_ v: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt i: IndexPath) -> CGSize {
        let size = CoverArt.size(width: width)
        return CGSize(width: size.width, height: size.height + 40)
    }

    func collectionView(_ v: UICollectionView, numberOfItemsInSection section: Int) -> Int { library.notebooks.count + 1 }

    func collectionView(_ v: UICollectionView, cellForItemAt i: IndexPath) -> UICollectionViewCell {
        guard i.item < library.notebooks.count else { return v.dequeueReusableCell(withReuseIdentifier: "new", for: i) }
        let cell = v.dequeueReusableCell(withReuseIdentifier: "cover", for: i) as! CoverCell
        let book = library.notebooks[i.item]
        cell.show(prints, book, width: width, scale: traitCollection.displayScale)
        cell.onLabel = { [weak self] in self?.writeLabel(book.id) }
        return cell
    }

    func collectionView(_ v: UICollectionView, didSelectItemAt i: IndexPath) {
        guard i.item == library.notebooks.count else { return open(library.notebooks[i.item].id, animated: true) }
        // Each new one in another colour than the last.
        let covers = Cover.allCases, last = library.notebooks.first.flatMap { covers.firstIndex(of: $0.cover) } ?? covers.count - 1
        let book = library.add(Notebook(cover: covers[(last + 1) % covers.count]))
        grid.reloadData()
        grid.layoutIfNeeded()
        open(book.id, animated: true)
    }

    // MARK: The label

    private func writeLabel(_ id: UUID) {
        guard presentedViewController == nil, let cell = cell(of: id) else { return }
        let label = LabelController(id, library: library, engine: engine, from: cell.board.convert(CoverArt.label(on: width), to: nil)) { [weak self] in self?.grid.reloadData() }
        label.modalPresentationStyle = .overFullScreen
        present(label, animated: false)
    }

    private func typeLabel(_ id: UUID) {
        let ask = UIAlertController(title: "Name of the notebook", message: nil, preferredStyle: .alert)
        ask.addTextField { $0.text = self.library[id]?.title; $0.autocapitalizationType = .sentences; $0.clearButtonMode = .whileEditing }
        ask.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ask.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak ask] _ in
            let name = ask?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self?.library.change(id) { $0.title = name.isEmpty ? nil : name }
            self?.grid.reloadData()
        })
        present(ask, animated: true)
    }

    func collectionView(_ v: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let i = paths.first?.item, i < library.notebooks.count else { return nil }
        let book = library.notebooks[i]
        let names: [(Cover, String)] = [(.black, "Black"), (.blue, "Blue"), (.red, "Red"), (.green, "Green")]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Write on the label", image: UIImage(systemName: "pencil.line")) { _ in self?.writeLabel(book.id) },
                UIAction(title: "Type a name", image: UIImage(systemName: "keyboard")) { _ in self?.typeLabel(book.id) },
                UIMenu(title: "Cover", image: UIImage(systemName: "paintpalette"), children: names.map { cover, name in
                    UIAction(title: name, state: book.cover == cover ? .on : .off) { _ in self?.library.change(book.id) { $0.cover = cover } }
                }),
                UIAction(title: "Share the notebook", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    guard let self, let cell = self.cell(of: book.id) else { return }
                    Press.share(book.pages.enumerated().map { ($0.element, $0.offset + 1) }, of: book, self.library, self.engine, from: self, at: cell)
                },
                UIMenu(options: .displayInline, children: [
                    UIAction(title: "Throw away", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in self?.throwAway(book) },
                ]),
            ])
        }
    }

    private func throwAway(_ book: Notebook) {
        library.remove(book.id)
        grid.reloadData()
        Notice.show("The notebook is in the bin for 30 days.", in: view, button: "Put it back") { [weak self] in
            self?.library.putBack(book)
            self?.grid.reloadData()
        }
    }
}

final class CoverCell: UICollectionViewCell {
    let board = UIImageView()
    private let words = UILabel(), label = UIButton(type: .custom)
    private var job: Operation?
    var onLabel: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        board.layer.shadowColor = UIColor.black.cgColor
        board.layer.shadowOpacity = 0.42
        board.layer.shadowRadius = 8
        board.layer.shadowOffset = CGSize(width: 2, height: 5)
        Desk.set(words, 14, most: 23)
        words.textColor = Desk.words
        words.textAlignment = .center
        contentView.addSubview(board)
        contentView.addSubview(words)
        contentView.addSubview(label)
        label.accessibilityLabel = "Label"
        label.accessibilityHint = "Write a name on it"
        label.accessibilityIdentifier = "label"
        label.addAction(UIAction { [weak self] _ in self?.onLabel?() }, for: .touchUpInside)
        board.isAccessibilityElement = true
        board.accessibilityTraits = .button
        board.accessibilityIdentifier = "cover"
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        board.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 40)
        board.layer.shadowPath = UIBezierPath(roundedRect: board.bounds, cornerRadius: 10).cgPath
        words.frame = CGRect(x: -10, y: bounds.height - 30, width: bounds.width + 20, height: 30)
        label.frame = CoverArt.label(on: bounds.width).insetBy(dx: -8, dy: -8)
    }

    func show(_ prints: Prints, _ book: Notebook, width: CGFloat, scale: CGFloat) {
        job?.cancel()
        board.backgroundColor = board.image == nil ? CoverArt.paint(book.cover).board : .clear
        let pages = book.pages.count
        words.text = "\(pages) \(pages == 1 ? "page" : "pages"), \((book.used ?? book.created).formatted(.dateTime.day().month(.wide)))"
        board.accessibilityLabel = "\(book.title ?? "Notebook"), \(words.text ?? "")"
        job = prints.cover(book, width: width, scale: scale) { [weak self] image in
            self?.board.image = image
            self?.board.backgroundColor = .clear
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        job?.cancel()
        board.image = nil
    }

    override var isHighlighted: Bool {
        didSet { UIView.animate(withDuration: 0.15) { self.board.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.975, y: 0.975) : .identity } }
    }
}

/// An empty place on the desk where a new notebook can lie.
private final class NewCell: UICollectionViewCell {
    private let place = CAShapeLayer(), plus = UIImageView(), words = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        place.fillColor = UIColor(white: 0, alpha: 0.10).cgColor
        place.strokeColor = Desk.words.withAlphaComponent(0.55).cgColor
        place.lineWidth = 1.5
        place.lineDashPattern = [7, 6]
        contentView.layer.addSublayer(place)
        plus.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .light))
        plus.tintColor = Desk.words
        plus.contentMode = .center
        contentView.addSubview(plus)
        words.text = "New notebook"
        Desk.set(words, 14, most: 23)
        words.textColor = Desk.words
        words.textAlignment = .center
        contentView.addSubview(words)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "New notebook"
        accessibilityIdentifier = "new"
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let r = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 40)
        place.path = UIBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), byRoundingCorners: [.topRight, .bottomRight], cornerRadii: CGSize(width: 14, height: 14)).cgPath
        plus.frame = r
        words.frame = CGRect(x: 0, y: bounds.height - 30, width: bounds.width, height: 30)
    }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }
}
