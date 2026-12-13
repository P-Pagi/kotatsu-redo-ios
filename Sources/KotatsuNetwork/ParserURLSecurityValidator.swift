import Foundation
import Network
import KotatsuCore

public enum URLSecurityError: Error, LocalizedError, Equatable, Sendable {
	case unsupportedScheme
	case invalidHostname
	case invalidPort
	case insecureURLCredentials
	case blockedIPAddress
	case privateNetworkAccessDenied
	case dnsResolutionFailed
	case redirectRejected
	case tooManyRedirects

	public var errorDescription: String? {
		switch self {
		case .unsupportedScheme:
			return "Only HTTP and HTTPS URLs are permitted."
		case .invalidHostname:
			return "The target URL does not contain a valid public hostname."
		case .invalidPort:
			return "The target URL specifies an invalid network port."
		case .insecureURLCredentials:
			return "Embedded URL credentials are not permitted."
		case .blockedIPAddress:
			return "Access to non-public IP addresses is blocked."
		case .privateNetworkAccessDenied:
			return "Access to private or local network addresses is denied."
		case .dnsResolutionFailed:
			return "Failed to resolve target hostname."
		case .redirectRejected:
			return "A network redirect to an unsafe destination was blocked."
		case .tooManyRedirects:
			return "Too many network redirects."
		}
	}
}

public enum ResolvedIPAddress: Equatable, Sendable {
	case ipv4(Data)
	case ipv6(Data)

	public init?(parsing string: String) {
		if let v4 = IPv4Address(string) {
			self = .ipv4(v4.rawValue)
			return
		}
		if let v6 = IPv6Address(string) {
			self = .ipv6(v6.rawValue)
			return
		}
		return nil
	}
}

public protocol DNSResolving: Sendable {
	func resolveAddresses(for hostname: String) async throws -> [ResolvedIPAddress]
}

public struct SystemDNSResolver: DNSResolving {
	public init() {}

	public func resolveAddresses(for hostname: String) async throws -> [ResolvedIPAddress] {
		try await Task.detached(priority: .userInitiated) {
			var hints = addrinfo(
				ai_flags: AI_ADDRCONFIG,
				ai_family: AF_UNSPEC,
				ai_socktype: SOCK_STREAM,
				ai_protocol: 0,
				ai_addrlen: 0,
				ai_canonname: nil,
				ai_addr: nil,
				ai_next: nil
			)
			var resultPtr: UnsafeMutablePointer<addrinfo>?
			let status = getaddrinfo(hostname, nil, &hints, &resultPtr)
			guard status == 0, let first = resultPtr else {
				throw URLSecurityError.dnsResolutionFailed
			}
			defer { freeaddrinfo(first) }

			var addresses: [ResolvedIPAddress] = []
			var cursor: UnsafeMutablePointer<addrinfo>? = first
			while let current = cursor {
				if let sa = current.pointee.ai_addr {
					if sa.pointee.sa_family == sa_family_t(AF_INET) {
						let sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
						var addr = sin.sin_addr
						let data = Data(bytes: &addr, count: 4)
						addresses.append(.ipv4(data))
					} else if sa.pointee.sa_family == sa_family_t(AF_INET6) {
						let sin6 = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
						var addr6 = sin6.sin6_addr
						let data = Data(bytes: &addr6, count: 16)
						addresses.append(.ipv6(data))
					}
				}
				cursor = current.pointee.ai_next
			}
			guard !addresses.isEmpty else {
				throw URLSecurityError.dnsResolutionFailed
			}
			return addresses
		}.value
	}
}

public enum RequestSecurityPolicy: Sendable {
	case parserRestricted
	case trustedInternal
}

public final class ParserURLSecurityValidator: Sendable {
	private static let blockedHostnames: Set<String> = [
		"localhost",
		"localhost.localdomain",
		"ip6-localhost",
		"ip6-loopback",
	]

	private static let blockedSuffixes: [String] = [
		".localhost",
		".local",
		".internal",
		".localdomain",
		".home.arpa",
		".in-addr.arpa",
		".ip6.arpa",
	]

	private let dnsResolver: any DNSResolving

	public init(dnsResolver: any DNSResolving = SystemDNSResolver()) {
		self.dnsResolver = dnsResolver
	}

	/// Validates URL syntax, credentials, hostname/IP literal, and resolves all DNS A/AAAA records
	/// to ensure no resolved IP points to loopback, private, link-local, or reserved networks.
	public func validateURL(_ url: URL) async throws {
		guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
			throw URLSecurityError.unsupportedScheme
		}

		if url.user != nil || url.password != nil {
			throw URLSecurityError.insecureURLCredentials
		}

		if let port = url.port, port < 1 || port > 65535 {
			throw URLSecurityError.invalidPort
		}

		guard let rawHost = url.host, !rawHost.isEmpty else {
			throw URLSecurityError.invalidHostname
		}

		// Reject IPv6 zone identifiers (e.g. fe80::1%en0)
		if rawHost.contains("%") {
			throw URLSecurityError.blockedIPAddress
		}

		let normalizedHost = normalizeHostname(rawHost)
		guard !normalizedHost.isEmpty else {
			throw URLSecurityError.invalidHostname
		}

		if isBlockedHostname(normalizedHost) {
			throw URLSecurityError.privateNetworkAccessDenied
		}

		// Reject non-canonical integer/hex/octal IPv4 encodings (e.g. 0x7f000001, 2130706433, 0177.0.0.1)
		if isAmbiguousNumericHost(normalizedHost) {
			throw URLSecurityError.blockedIPAddress
		}

		// Direct IP literal check
		if let literalIP = ResolvedIPAddress(parsing: normalizedHost) {
			try validateResolvedIP(literalIP)
			return
		}

		// Public hostname: resolve all A & AAAA records and reject if any is non-global
		let resolved = try await dnsResolver.resolveAddresses(for: normalizedHost)
		guard !resolved.isEmpty else {
			throw URLSecurityError.dnsResolutionFailed
		}
		for ip in resolved {
			try validateResolvedIP(ip)
		}
	}

	/// Validates a redirect transition from `previousURL` to `nextURL`.
	public func validateRedirect(
		from previousURL: URL,
		to nextURL: URL,
		redirectCount: Int,
		maxRedirects: Int = 10,
		visitedURLs: Set<String>
	) async throws {
		guard redirectCount <= maxRedirects else {
			throw URLSecurityError.tooManyRedirects
		}
		if visitedURLs.contains(nextURL.absoluteString) {
			throw URLSecurityError.redirectRejected
		}
		// Reject HTTPS -> HTTP downgrade
		if previousURL.scheme?.lowercased() == "https",
		   nextURL.scheme?.lowercased() == "http" {
			throw URLSecurityError.redirectRejected
		}
		do {
			try await validateURL(nextURL)
		} catch is URLSecurityError {
			throw URLSecurityError.redirectRejected
		}
	}

	public func validateResolvedIP(_ ip: ResolvedIPAddress) throws {
		switch ip {
		case .ipv4(let data):
			guard data.count == 4 else { throw URLSecurityError.blockedIPAddress }
			let b0 = data[data.startIndex]
			let b1 = data[data.startIndex + 1]
			let b2 = data[data.startIndex + 2]

			// 0.0.0.0/8 (unspecified / this network)
			if b0 == 0 { throw URLSecurityError.blockedIPAddress }
			// 127.0.0.0/8 (loopback)
			if b0 == 127 { throw URLSecurityError.privateNetworkAccessDenied }
			// 10.0.0.0/8 (RFC 1918 private)
			if b0 == 10 { throw URLSecurityError.privateNetworkAccessDenied }
			// 172.16.0.0/12 (RFC 1918 private)
			if b0 == 172 && (b1 & 0xF0) == 16 { throw URLSecurityError.privateNetworkAccessDenied }
			// 192.168.0.0/16 (RFC 1918 private)
			if b0 == 192 && b1 == 168 { throw URLSecurityError.privateNetworkAccessDenied }
			// 169.254.0.0/16 (link-local / cloud metadata)
			if b0 == 169 && b1 == 254 { throw URLSecurityError.privateNetworkAccessDenied }
			// 100.64.0.0/10 (CGNAT / shared address space)
			if b0 == 100 && (b1 & 0xC0) == 64 { throw URLSecurityError.privateNetworkAccessDenied }
			// 192.0.0.0/24 & 192.0.2.0/24
			if b0 == 192 && b1 == 0 && (b2 == 0 || b2 == 2) { throw URLSecurityError.blockedIPAddress }
			// 198.18.0.0/15 (benchmarking)
			if b0 == 198 && (b1 == 18 || b1 == 19) { throw URLSecurityError.blockedIPAddress }
			// 198.51.100.0/24 & 203.0.113.0/24 (TEST-NET)
			if (b0 == 198 && b1 == 51 && b2 == 100) || (b0 == 203 && b1 == 0 && b2 == 113) {
				throw URLSecurityError.blockedIPAddress
			}
			// 224.0.0.0/4 (multicast) and 240.0.0.0/4 (reserved / broadcast 255.255.255.255)
			if b0 >= 224 { throw URLSecurityError.blockedIPAddress }

		case .ipv6(let data):
			guard data.count == 16 else { throw URLSecurityError.blockedIPAddress }
			let bytes = [UInt8](data)

			// :: (unspecified)
			if bytes.allSatisfy({ $0 == 0 }) {
				throw URLSecurityError.blockedIPAddress
			}
			// ::1 (loopback)
			if bytes[0..<15].allSatisfy({ $0 == 0 }) && bytes[15] == 1 {
				throw URLSecurityError.privateNetworkAccessDenied
			}
			// IPv4-mapped IPv6 (::ffff:0:0/96)
			if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF {
				try validateResolvedIP(.ipv4(Data(bytes[12..<16])))
				return
			}
			// IPv4-compatible IPv6 (::a.b.c.d)
			if bytes[0..<12].allSatisfy({ $0 == 0 }) {
				try validateResolvedIP(.ipv4(Data(bytes[12..<16])))
				return
			}
			// fe80::/10 (link-local)
			if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 {
				throw URLSecurityError.privateNetworkAccessDenied
			}
			// fec0::/10 (site-local)
			if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0xC0 {
				throw URLSecurityError.privateNetworkAccessDenied
			}
			// fc00::/7 (unique local address)
			if (bytes[0] & 0xFE) == 0xFC {
				throw URLSecurityError.privateNetworkAccessDenied
			}
			// ff00::/8 (multicast)
			if bytes[0] == 0xFF {
				throw URLSecurityError.blockedIPAddress
			}
			// 2001:db8::/32 (documentation)
			if bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0x0D && bytes[3] == 0xB8 {
				throw URLSecurityError.blockedIPAddress
			}
		}
	}

	private func normalizeHostname(_ rawHost: String) -> String {
		var host = rawHost
		if host.hasPrefix("[") && host.hasSuffix("]") {
			host = String(host.dropFirst().dropLast())
		}
		while host.hasSuffix(".") {
			host.removeLast()
		}
		return host.lowercased()
	}

	private func isBlockedHostname(_ host: String) -> Bool {
		if Self.blockedHostnames.contains(host) {
			return true
		}
		return Self.blockedSuffixes.contains { host.hasSuffix($0) }
	}

	private func isAmbiguousNumericHost(_ host: String) -> Bool {
		// Single decimal or hex integer (e.g. 2130706433 or 0x7f000001)
		if host.hasPrefix("0x") || CharacterSet.decimalDigits.isSuperset(of: CharacterSet(charactersIn: host)) {
			return true
		}
		// Dotted numeric/hex/octal segments (e.g. 0177.0.0.1, 0x7f.0.0.1, 127.1)
		let parts = host.split(separator: ".", omittingEmptySubsequences: false)
		let hexNumericSet = CharacterSet(charactersIn: "0123456789abcdefx")
		if parts.count >= 2 && parts.allSatisfy({ !$0.isEmpty && CharacterSet(charactersIn: String($0)).isSubset(of: hexNumericSet) }) {
			if parts.count != 4 {
				return true
			}
			if parts.contains(where: { $0.hasPrefix("0x") || ($0.count > 1 && $0.hasPrefix("0")) }) {
				return true
			}
		}
		return false
	}
}
