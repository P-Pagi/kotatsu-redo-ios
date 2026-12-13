import Foundation

public final class SourceSettings: @unchecked Sendable {
	private enum Keys {
		static let domain = "domain"
		static let noCaptcha = "no_captcha"
		static let noAutoCaptcha = "no_auto_captcha"
		static let slowdown = "slowdown"
		static let sortOrder = "sort_order"
		static let cfUserAgent = "cf_user_agent"
	}

	private let defaults: UserDefaults

	public let sourceName: String

	public init(sourceName: String, defaults: UserDefaults? = nil) {
		self.sourceName = sourceName
		let sanitized = sourceName.replacingOccurrences(of: "/", with: "$")
		self.defaults = defaults ?? UserDefaults(suiteName: "source.\(sanitized)") ?? .standard
	}

	public var domain: String? {
		get { defaults.string(forKey: Keys.domain) }
		set { defaults.set(newValue, forKey: Keys.domain) }
	}

	public var isCaptchaDisabled: Bool {
		get { defaults.bool(forKey: Keys.noCaptcha) }
		set { defaults.set(newValue, forKey: Keys.noCaptcha) }
	}

	public var isAutoCaptchaDisabled: Bool {
		get { defaults.bool(forKey: Keys.noAutoCaptcha) }
		set { defaults.set(newValue, forKey: Keys.noAutoCaptcha) }
	}

	public var isSlowdownEnabled: Bool {
		get { defaults.bool(forKey: Keys.slowdown) }
		set { defaults.set(newValue, forKey: Keys.slowdown) }
	}

	public var sortOrder: SortOrder? {
		get {
			defaults.string(forKey: Keys.sortOrder).flatMap(SortOrder.init(rawValue:))
		}
		set {
			defaults.set(newValue?.rawValue, forKey: Keys.sortOrder)
		}
	}

	public var cloudFlareUserAgent: String? {
		get { defaults.string(forKey: Keys.cfUserAgent) }
		set { defaults.set(newValue, forKey: Keys.cfUserAgent) }
	}
}
