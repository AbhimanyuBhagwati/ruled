import UIKit

/// All pages of a notebook, laid out side by side.
final class PagesController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let id: UUID
    private let library: Library, engine: InkEngine, prints: Prints
    private let at: Int
    private let pick: (Int) -> Void
    private var grid: UICollectionView!
    private let title_ = UILabel(), back = UIButton(type: .system)
    private var book: Notebook { library[id] ?? Notebook(cover: .black) }

    init(_ id: UUID, library: Library, engine: InkEngine, at: Int, _ pick: @escaping (Int) -> Void) {
        (self.id, self.library, self.engine, self.at, self.pick) = (id, library, engine, at, pick)
        prints = Prints(library, engine)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Desk.colour
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 34
        layout.minimumInteritemSpacing = 30
        grid = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        grid.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        grid.backgroundColor = .clear
        grid.dataSource = self
        grid.delegate = self
        grid.contentInsetAdjustmentBehavior = .never
        grid.contentInset = UIEdgeInsets(top: 104, left: 48, bottom: 60, right: 48)
        grid.register(PageCell.self, forCellWithReuseIdentifier: "page")
        grid.accessibilityIdentifier = "pages"
        view.addSubview(grid)

        title_.text = "All pages"
        Desk.set(title_, 30, most: 40)
        title_.textColor = Desk.words
        title_.accessibilityTraits = .header
        back.setTitle("Done", for: .normal)
        back.titleLabel?.font = UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 18, weight: .semibold), maximumPointSize: 28)
        back.titleLabel?.adjustsFontForContentSizeCategory = true
        back.tintColor = Desk.words
        back.addAction(UIAction { [weak self] _ in guard let self else { return }; leave(to: min(self.at, book.pages.count - 1)) }, for: .touchUpInside)
        let head = Desk.head()
        view.addSubview(head)
        for v in [title_, back] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; head.contentView.addSubview(v) }
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: view.topAnchor), head.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            head.trailingAnchor.constraint(equalTo: view.trailingAnchor), head.heightAnchor.constraint(equalToConstant: 76),
            title_.leadingAnchor.constraint(equalTo: head.leadingAnchor, constant: 48), title_.centerYAnchor.constraint(equalTo: head.centerYAnchor, constant: 4),
            back.trailingAnchor.constraint(equalTo: head.trailingAnchor, constant: -44), back.centerYAnchor.constraint(equalTo: title_.centerYAnchor),
            back.heightAnchor.constraint(equalToConstant: 48), back.widthAnchor.constraint(greaterThanOrEqualToConstant: 64),
        ])
    }

    private var shown = false
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !shown, grid.bounds.width > 0, at < book.pages.count else { return }
        shown = true
        grid.layoutIfNeeded()
        grid.scrollToItem(at: IndexPath(item: at, section: 0), at: .centeredVertically, animated: false)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        grid.collectionViewLayout.invalidateLayout()
    }

    private func leave(to i: Int) {
        pick(max(i, 0))
        dismiss(animated: true)
    }

    private var cellSize: CGSize {
        let room = view.bounds.width - 96, columns = max((room / 230).rounded(.down), 2)
        let width = ((room - (columns - 1) * 30) / columns).rounded(.down)
        return CGSize(width: width, height: (width * 1.334).rounded() + 34)
    }

    func collectionView(_ v: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt i: IndexPath) -> CGSize { cellSize }
    func collectionView(_ v: UICollectionView, numberOfItemsInSection section: Int) -> Int { book.pages.count }

    func collectionView(_ v: UICollectionView, cellForItemAt i: IndexPath) -> UICollectionViewCell {
        let cell = v.dequeueReusableCell(withReuseIdentifier: "page", for: i) as! PageCell
        cell.show(prints, book.pages[i.item], i.item + 1, of: book, here: i.item == at, width: cellSize.width, scale: traitCollection.displayScale)
        return cell
    }

    func collectionView(_ v: UICollectionView, didSelectItemAt i: IndexPath) { leave(to: i.item) }

    func collectionView(_ v: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let i = paths.first?.item, book.pages.indices.contains(i) else { return nil }
        let page = book.pages[i]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Share this page", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    guard let self, let cell = v.cellForItem(at: IndexPath(item: i, section: 0)) else { return }
                    Press.share([(page, i + 1)], of: self.book, self.library, self.engine, from: self, at: cell)
                },
                UIAction(title: "Tear out this page", image: UIImage(systemName: "scissors"), attributes: .destructive) { _ in self?.tearOut(page, i) },
            ])
        }
    }

    private func tearOut(_ page: PageInfo, _ i: Int) {
        library.removePage(page.id, from: id)
        grid.reloadData()
        Notice.show("Page \(i + 1) is torn out.", in: view, button: "Put it back") { [weak self] in
            guard let self else { return }
            library.putBack(page, at: i, in: id)
            grid.reloadData()
        }
    }
}

private final class PageCell: UICollectionViewCell {
    private let picture = UIImageView(), number = UILabel()
    private var job: Operation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.layer.shadowColor = UIColor.black.cgColor
        picture.layer.shadowOpacity = 0.30
        picture.layer.shadowRadius = 5
        picture.layer.shadowOffset = CGSize(width: 0, height: 3)
        number.textColor = Desk.words
        number.textAlignment = .center
        contentView.addSubview(picture)
        contentView.addSubview(number)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 34)
        picture.layer.shadowPath = UIBezierPath(rect: picture.bounds).cgPath
        number.frame = CGRect(x: 0, y: bounds.height - 28, width: bounds.width, height: 28)
    }

    func show(_ prints: Prints, _ page: PageInfo, _ n: Int, of book: Notebook, here: Bool, width: CGFloat, scale: CGFloat) {
        job?.cancel()
        picture.image = nil
        picture.backgroundColor = Tone(book.paper).card
        number.text = "\(n)"
        // The open page is marked the way one marks something: in red.
        number.layer.borderWidth = 0
        number.textColor = here ? UIColor(hex: 0xFFB9A8) : Desk.words
        Desk.set(number, here ? 17 : 15, most: 22, bold: here)
        accessibilityLabel = "Page \(n)" + (here ? ", the open one" : "")
        accessibilityIdentifier = "page.\(n)"
        job = prints.page(page, n, of: book, width: width, scale: scale) { [weak self] image in self?.picture.image = image }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        job?.cancel()
    }
}

/// How everything looks that lies on the desk.
enum Desk {
    static let colour = UIColor(hex: 0x655F52)
    static let words = UIColor(hex: 0xF3EBD8)

    /// Letters that follow the text size of the iPad as far as there is room.
    static func set(_ label: UILabel, _ size: CGFloat, most: CGFloat, bold: Bool = false) {
        let letters = UIFont(name: bold ? "Georgia-Bold" : "Georgia", size: size) ?? .systemFont(ofSize: size)
        label.font = UIFontMetrics.default.scaledFont(for: letters, maximumPointSize: most)
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
    }

    /// The strip at the top, under which the things on the desk pass.
    static func head() -> UIVisualEffectView {
        let head = UIVisualEffectView(effect: nil)
        head.backgroundColor = colour
        head.translatesAutoresizingMaskIntoConstraints = false
        return head
    }
}
