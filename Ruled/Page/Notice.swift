import UIKit

/// A line at the foot of the screen that says what has happened, with one thing that can be done about it.
final class Notice: UIView {
    private static weak var last: Notice?
    private let words = UILabel()

    @discardableResult
    static func show(_ text: String, in view: UIView, button: String? = nil, stays: Bool = false, _ action: (() -> Void)? = nil) -> Notice {
        last?.close()
        let n = Notice(text, button, action)
        last = n
        view.addSubview(n)
        n.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            n.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            n.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -56),
            n.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -60),
        ])
        n.alpha = 0
        n.transform = CGAffineTransform(translationX: 0, y: 14)
        UIView.animate(withDuration: 0.25) { n.alpha = 1; n.transform = .identity }
        UIAccessibility.post(notification: .announcement, argument: text)
        if !stays { DispatchQueue.main.asyncAfter(deadline: .now() + (button == nil ? 3.5 : 8)) { [weak n] in n?.close() } }
        return n
    }

    private init(_ text: String, _ button: String?, _ action: (() -> Void)?) {
        super.init(frame: .zero)
        backgroundColor = UIColor(hex: 0x2B2A26, alpha: 0.94)
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        words.text = text
        words.font = .preferredFont(forTextStyle: .subheadline)
        words.textColor = UIColor(hex: 0xF3EBD8)
        words.numberOfLines = 0
        let row = UIStackView(arrangedSubviews: [words])
        row.spacing = 14
        row.alignment = .center
        if let button {
            let b = UIButton(type: .system)
            b.setTitle(button, for: .normal)
            b.titleLabel?.font = UIFont.preferredFont(forTextStyle: .subheadline).bold
            b.tintColor = UIColor(hex: 0xF6C94B)
            b.accessibilityIdentifier = "notice.button"
            b.addAction(UIAction { [weak self] _ in action?(); self?.close() }, for: .touchUpInside)
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            row.addArrangedSubview(b)
        }
        addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            row.topAnchor.constraint(equalTo: topAnchor, constant: button == nil ? 12 : 1), row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: button == nil ? -12 : -1),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var text: String? {
        get { words.text }
        set { words.text = newValue }
    }

    func close() {
        UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview() }
    }
}

extension UIFont {
    var bold: UIFont { UIFont(descriptor: fontDescriptor.withSymbolicTraits(.traitBold) ?? fontDescriptor, size: 0) }
}
