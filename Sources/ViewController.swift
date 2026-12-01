import UIKit
import Darwin

final class DylibManager {
    static let shared = DylibManager()
    private var handle: UnsafeMutableRawPointer?
    private(set) var isLoaded = false
    private(set) var lastError: String = ""

    @discardableResult
    func loadFrameworkDylib() -> Bool {
        if isLoaded, handle != nil { return true }

        let dylibPath = (Bundle.main.bundlePath as NSString)
            .appendingPathComponent("Frameworks/config.dylib")

        guard FileManager.default.fileExists(atPath: dylibPath) else {
            lastError = "Missing Frameworks/config.dylib"
            NSLog("[PLUESKYV3Pro] %@", lastError)
            return false
        }

        dlerror()
        let ptr = dlopen(dylibPath, RTLD_NOW | RTLD_GLOBAL)
        if let ptr = ptr {
            self.handle = ptr
            self.isLoaded = true
            self.lastError = ""
            NSLog("[PLUESKYV3Pro] Loaded config.dylib successfully")
            return true
        } else {
            let errMsg = dlerror().map { String(cString: $0) } ?? "unknown dlopen error"
            self.lastError = errMsg
            NSLog("[PLUESKYV3Pro] dlopen error: %@", errMsg)
            return false
        }
    }

    func setFeature(_ name: String, enabled: Bool) -> Bool {
        let loaded = loadFrameworkDylib()
        guard let handle = self.handle else { return loaded }

        let stateValue: Int32 = enabled ? 1 : 0
        let symbols = ["pluesky_toggle", "set_feature_state", "toggle_module"]

        for symName in symbols {
            if let sym = dlsym(handle, symName) {
                typealias FeatureFn = @convention(c) (UnsafePointer<CChar>, Int32) -> Void
                let fn = unsafeBitCast(sym, to: FeatureFn.self)
                name.withCString { cName in
                    fn(cName, stateValue)
                }
                NSLog("[PLUESKYV3Pro] Called %@('%@', %d)", symName, name, stateValue)
            }
        }

        if enabled {
            let featureKey = name.lowercased().replacingOccurrences(of: " ", with: "_")
            if let specificSym = dlsym(handle, featureKey) {
                typealias VoidFn = @convention(c) () -> Void
                let fn = unsafeBitCast(specificSym, to: VoidFn.self)
                fn()
            }
        }

        return loaded
    }
}

final class NeonFeatureRow: UIView {
    let title: String
    private let neonColor: UIColor
    private let container = UIView()
    private let nameLabel = UILabel()
    private let toggle = UISwitch()
    private let onToggleChanged: (String, Bool, NeonFeatureRow) -> Void

    init(
        title: String,
        neonColor: UIColor,
        onToggleChanged: @escaping (String, Bool, NeonFeatureRow) -> Void
    ) {
        self.title = title
        self.neonColor = neonColor
        self.onToggleChanged = onToggleChanged
        super.init(frame: .zero)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = UIColor(red: 0.07, green: 0.09, blue: 0.16, alpha: 0.92)
        container.layer.cornerRadius = 16
        container.layer.borderWidth = 1.2
        container.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        addSubview(container)

        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: topAnchor),
            container.bottomAnchor.constraint(equalTo: bottomAnchor),
            container.leadingAnchor.constraint(equalTo: leadingAnchor),
            container.trailingAnchor.constraint(equalTo: trailingAnchor),
            container.heightAnchor.constraint(equalToConstant: 62)
        ])

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.text = title
        nameLabel.textColor = .white
        nameLabel.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        container.addSubview(nameLabel)

        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.onTintColor = neonColor
        toggle.addTarget(self, action: #selector(handleSwitch), for: .valueChanged)
        container.addSubview(toggle)

        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            nameLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            toggle.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
    }

    @objc private func handleSwitch() {
        applyGlow(active: toggle.isOn)
        onToggleChanged(title, toggle.isOn, self)
    }

    func applyGlow(active: Bool) {
        UIView.animate(withDuration: 0.22) {
            if active {
                self.container.backgroundColor = self.neonColor.withAlphaComponent(0.14)
                self.container.layer.borderColor = self.neonColor.cgColor
                self.container.layer.borderWidth = 1.8
                self.container.layer.shadowColor = self.neonColor.cgColor
                self.container.layer.shadowRadius = 14
                self.container.layer.shadowOpacity = 0.85
                self.container.layer.shadowOffset = .zero
                self.nameLabel.textColor = self.neonColor
                self.nameLabel.layer.shadowColor = self.neonColor.cgColor
                self.nameLabel.layer.shadowRadius = 8
                self.nameLabel.layer.shadowOpacity = 0.9
                self.nameLabel.layer.shadowOffset = .zero
            } else {
                self.container.backgroundColor = UIColor(red: 0.07, green: 0.09, blue: 0.16, alpha: 0.92)
                self.container.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
                self.container.layer.borderWidth = 1.2
                self.container.layer.shadowOpacity = 0.0
                self.nameLabel.textColor = .white
                self.nameLabel.layer.shadowOpacity = 0.0
            }
        }
    }
}

class ViewController: UIViewController, UITextFieldDelegate {
    private let validPassword: String? = nil
    private let presetPassword: String = "pluesky3"

    private let panelView = UIView()
    private let borderLayer = CAGradientLayer()

    private let authBox = UIView()
    private let passwordField = UITextField()
    private let eyeButton = UIButton(type: .system)
    private let unlockButton = UIButton(type: .system)
    private let authHintLabel = UILabel()

    private let featuresStack = UIStackView()
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1.0)
        setupPanel()
        setFeaturesLocked(true)
        _ = DylibManager.shared.loadFrameworkDylib()
        updateInitialStatus()

        let tapDismiss = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tapDismiss.cancelsTouchesInView = false
        view.addGestureRecognizer(tapDismiss)
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let rect = panelView.bounds.insetBy(dx: -1.5, dy: -1.5)
        borderLayer.frame = rect
        if let mask = borderLayer.mask as? CAShapeLayer {
            mask.path = UIBezierPath(roundedRect: CGRect(origin: .zero, size: rect.size), cornerRadius: 23.5).cgPath
        }
        if borderLayer.superlayer == nil {
            panelView.layer.addSublayer(borderLayer)
        }
    }

    private func setupPanel() {
        panelView.translatesAutoresizingMaskIntoConstraints = false
        panelView.backgroundColor = UIColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 0.96)
        panelView.layer.cornerRadius = 22
        panelView.layer.shadowColor = UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 1.0).cgColor
        panelView.layer.shadowRadius = 20
        panelView.layer.shadowOpacity = 0.35
        panelView.layer.shadowOffset = .zero
        view.addSubview(panelView)

        borderLayer.colors = [
            UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 0.9).cgColor,
            UIColor(red: 0.72, green: 0.30, blue: 1.0, alpha: 0.9).cgColor,
            UIColor(red: 1.0, green: 0.16, blue: 0.52, alpha: 0.9).cgColor
        ]
        borderLayer.startPoint = CGPoint(x: 0, y: 0)
        borderLayer.endPoint = CGPoint(x: 1, y: 1)
        borderLayer.cornerRadius = 23.5

        let maskLayer = CAShapeLayer()
        maskLayer.lineWidth = 3
        maskLayer.fillColor = UIColor.clear.cgColor
        maskLayer.strokeColor = UIColor.black.cgColor
        borderLayer.mask = maskLayer

        NSLayoutConstraint.activate([
            panelView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            panelView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            panelView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20)
        ])

        let headerStack = UIStackView()
        headerStack.axis = .horizontal
        headerStack.alignment = .center
        headerStack.spacing = 12
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        panelView.addSubview(headerStack)

        let logoView = UIImageView()
        logoView.translatesAutoresizingMaskIntoConstraints = false
        logoView.contentMode = .scaleAspectFill
        logoView.clipsToBounds = true
        logoView.layer.cornerRadius = 12
        logoView.layer.borderWidth = 1.2
        logoView.layer.borderColor = UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 0.7).cgColor
        if let imgPath = Bundle.main.path(forResource: "logomenu", ofType: "png") {
            logoView.image = UIImage(contentsOfFile: imgPath)
        }
        NSLayoutConstraint.activate([
            logoView.widthAnchor.constraint(equalToConstant: 46),
            logoView.heightAnchor.constraint(equalToConstant: 46)
        ])

        let titleStack = UIStackView()
        titleStack.axis = .vertical
        titleStack.spacing = 2

        let appTitle = UILabel()
        appTitle.text = "PLUESKYV3 Pro"
        appTitle.textColor = UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 1.0)
        appTitle.font = UIFont.systemFont(ofSize: 18, weight: .black)

        let adLabel = UILabel()
        adLabel.text = "ad: @ngotansang"
        adLabel.textColor = UIColor(red: 0.85, green: 0.55, blue: 1.0, alpha: 1.0)
        adLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)

        titleStack.addArrangedSubview(appTitle)
        titleStack.addArrangedSubview(adLabel)

        headerStack.addArrangedSubview(logoView)
        headerStack.addArrangedSubview(titleStack)

        authBox.translatesAutoresizingMaskIntoConstraints = false
        authBox.backgroundColor = UIColor(red: 0.07, green: 0.09, blue: 0.16, alpha: 0.95)
        authBox.layer.cornerRadius = 16
        authBox.layer.borderWidth = 1.2
        authBox.layer.borderColor = UIColor(red: 0.72, green: 0.30, blue: 1.0, alpha: 0.55).cgColor
        panelView.addSubview(authBox)

        passwordField.translatesAutoresizingMaskIntoConstraints = false
        passwordField.isUserInteractionEnabled = true
        passwordField.isEnabled = true
        passwordField.text = presetPassword
        passwordField.attributedPlaceholder = NSAttributedString(
            string: "Nhập password...",
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.35)]
        )
        passwordField.textColor = UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 1.0)
        passwordField.tintColor = UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 1.0)
        passwordField.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .bold)
        passwordField.isSecureTextEntry = true
        passwordField.autocapitalizationType = .none
        passwordField.autocorrectionType = .no
        passwordField.returnKeyType = .done
        passwordField.delegate = self
        authBox.addSubview(passwordField)

        eyeButton.translatesAutoresizingMaskIntoConstraints = false
        eyeButton.setTitle("HIỆN", for: .normal)
        eyeButton.setTitleColor(UIColor(red: 0.85, green: 0.55, blue: 1.0, alpha: 1.0), for: .normal)
        eyeButton.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        eyeButton.addTarget(self, action: #selector(togglePasswordVisibility), for: .touchUpInside)
        authBox.addSubview(eyeButton)

        unlockButton.translatesAutoresizingMaskIntoConstraints = false
        unlockButton.setTitle("MỞ KHÓA", for: .normal)
        unlockButton.setTitleColor(UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1.0), for: .normal)
        unlockButton.backgroundColor = UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 1.0)
        unlockButton.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .black)
        unlockButton.layer.cornerRadius = 10
        unlockButton.addTarget(self, action: #selector(verifyPassword), for: .touchUpInside)
        authBox.addSubview(unlockButton)

        authHintLabel.translatesAutoresizingMaskIntoConstraints = false
        authHintLabel.text = "Đã điền sẵn mật khẩu • Nhấn MỞ KHÓA hoặc sửa trực tiếp"
        authHintLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        authHintLabel.font = UIFont.systemFont(ofSize: 10.5, weight: .medium)
        authBox.addSubview(authHintLabel)

        NSLayoutConstraint.activate([
            passwordField.topAnchor.constraint(equalTo: authBox.topAnchor, constant: 12),
            passwordField.leadingAnchor.constraint(equalTo: authBox.leadingAnchor, constant: 14),
            passwordField.heightAnchor.constraint(equalToConstant: 36),

            eyeButton.centerYAnchor.constraint(equalTo: passwordField.centerYAnchor),
            eyeButton.leadingAnchor.constraint(equalTo: passwordField.trailingAnchor, constant: 6),
            eyeButton.widthAnchor.constraint(equalToConstant: 44),

            unlockButton.centerYAnchor.constraint(equalTo: passwordField.centerYAnchor),
            unlockButton.leadingAnchor.constraint(equalTo: eyeButton.trailingAnchor, constant: 6),
            unlockButton.trailingAnchor.constraint(equalTo: authBox.trailingAnchor, constant: -12),
            unlockButton.widthAnchor.constraint(equalToConstant: 78),
            unlockButton.heightAnchor.constraint(equalToConstant: 34),

            authHintLabel.topAnchor.constraint(equalTo: passwordField.bottomAnchor, constant: 4),
            authHintLabel.leadingAnchor.constraint(equalTo: authBox.leadingAnchor, constant: 14),
            authHintLabel.trailingAnchor.constraint(equalTo: authBox.trailingAnchor, constant: -14),
            authHintLabel.bottomAnchor.constraint(equalTo: authBox.bottomAnchor, constant: -10)
        ])

        featuresStack.axis = .vertical
        featuresStack.spacing = 12
        featuresStack.translatesAutoresizingMaskIntoConstraints = false
        panelView.addSubview(featuresStack)

        let rowMeti = NeonFeatureRow(
            title: "Meti pro",
            neonColor: UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 1.0),
            onToggleChanged: handleFeatureToggle
        )
        let rowPlue = NeonFeatureRow(
            title: "Plue pro",
            neonColor: UIColor(red: 0.72, green: 0.30, blue: 1.0, alpha: 1.0),
            onToggleChanged: handleFeatureToggle
        )
        let rowVeiu = NeonFeatureRow(
            title: "VEiu v1",
            neonColor: UIColor(red: 1.0, green: 0.16, blue: 0.52, alpha: 1.0),
            onToggleChanged: handleFeatureToggle
        )

        featuresStack.addArrangedSubview(rowMeti)
        featuresStack.addArrangedSubview(rowPlue)
        featuresStack.addArrangedSubview(rowVeiu)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        statusLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
        panelView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: panelView.topAnchor, constant: 20),
            headerStack.leadingAnchor.constraint(equalTo: panelView.leadingAnchor, constant: 18),
            headerStack.trailingAnchor.constraint(equalTo: panelView.trailingAnchor, constant: -18),

            authBox.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 14),
            authBox.leadingAnchor.constraint(equalTo: panelView.leadingAnchor, constant: 18),
            authBox.trailingAnchor.constraint(equalTo: panelView.trailingAnchor, constant: -18),

            featuresStack.topAnchor.constraint(equalTo: authBox.bottomAnchor, constant: 14),
            featuresStack.leadingAnchor.constraint(equalTo: panelView.leadingAnchor, constant: 18),
            featuresStack.trailingAnchor.constraint(equalTo: panelView.trailingAnchor, constant: -18),

            statusLabel.topAnchor.constraint(equalTo: featuresStack.bottomAnchor, constant: 16),
            statusLabel.leadingAnchor.constraint(equalTo: panelView.leadingAnchor, constant: 18),
            statusLabel.trailingAnchor.constraint(equalTo: panelView.trailingAnchor, constant: -18),
            statusLabel.bottomAnchor.constraint(equalTo: panelView.bottomAnchor, constant: -18)
        ])
    }

    @objc private func togglePasswordVisibility() {
        passwordField.isSecureTextEntry.toggle()
        eyeButton.setTitle(passwordField.isSecureTextEntry ? "HIỆN" : "ẨN", for: .normal)
        let current = passwordField.text
        passwordField.text = nil
        passwordField.text = current
    }

    @objc private func verifyPassword() {
        dismissKeyboard()
        let entered = (passwordField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if entered.isEmpty {
            authHintLabel.text = "Vui lòng nhập password!"
            authHintLabel.textColor = UIColor(red: 1.0, green: 0.25, blue: 0.45, alpha: 1.0)
            return
        }

        if let expected = validPassword, entered != expected {
            authHintLabel.text = "Sai password! Thử lại."
            authHintLabel.textColor = UIColor(red: 1.0, green: 0.25, blue: 0.45, alpha: 1.0)
            return
        }

        authHintLabel.text = "Đã mở khóa thành công!"
        authHintLabel.textColor = UIColor(red: 0.0, green: 0.96, blue: 1.0, alpha: 1.0)
        setFeaturesLocked(false)
        updateInitialStatus()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        verifyPassword()
        return true
    }

    private func setFeaturesLocked(_ locked: Bool) {
        featuresStack.isUserInteractionEnabled = !locked
        featuresStack.alpha = locked ? 0.42 : 1.0
    }

    private func updateInitialStatus() {
        if DylibManager.shared.isLoaded {
            statusLabel.text = "Frameworks/config.dylib: LOADED"
        } else {
            statusLabel.text = "dylib err: \(DylibManager.shared.lastError)"
        }
    }

    private func handleFeatureToggle(name: String, isOn: Bool, row: NeonFeatureRow) {
        let ok = DylibManager.shared.setFeature(name, enabled: isOn)
        let stateStr = isOn ? "ON" : "OFF"
        statusLabel.text = ok
            ? "\(name): \(stateStr) • config.dylib ACTIVE"
            : "\(name): \(stateStr) • \(DylibManager.shared.lastError)"
    }
}
