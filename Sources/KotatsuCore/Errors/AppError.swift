import Foundation

public enum AppError: Error, LocalizedError, Sendable {
	case network(underlying: String, statusCode: Int?)
	case cloudFlareProtected(url: String, sourceName: String)
	case authRequired(sourceName: String)
	case notFound(url: String)
	case proxyConfig(message: String)
	case unsupportedSource(sourceName: String)
	case scrobblerAuthRequired(serviceId: Int)
	case database(operation: String, message: String)
	case storage(message: String)
	case parser(sourceName: String, message: String)
	case cancelled

	public var errorDescription: String? {
		switch self {
		case .network(let underlying, let statusCode):
			if let statusCode {
				return "Network error (\(statusCode)): \(underlying)"
			}
			return "Network error: \(underlying)"
		case .cloudFlareProtected(_, let sourceName):
			return "Cloudflare protection requires verification for \(sourceName)."
		case .authRequired(let sourceName):
			return "Sign-in is required for \(sourceName)."
		case .notFound(let url):
			return "Resource not found: \(url)"
		case .proxyConfig(let message):
			return "Proxy configuration error: \(message)"
		case .unsupportedSource(let sourceName):
			return "Source is not supported: \(sourceName)"
		case .scrobblerAuthRequired(let serviceId):
			return "Tracker authentication required (service #\(serviceId))."
		case .database(let operation, let message):
			return "Database failure during \(operation): \(message)"
		case .storage(let message):
			return "Storage error: \(message)"
		case .parser(let sourceName, let message):
			return "Parser error (\(sourceName)): \(message)"
		case .cancelled:
			return "Operation was cancelled."
		}
	}
}
