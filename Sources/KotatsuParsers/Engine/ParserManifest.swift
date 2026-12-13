import CryptoKit
import Foundation
import KotatsuCore

public struct ParserManifestEntry: Codable, Equatable, Sendable {
	public let id: String
	public let name: String
	public let title: String
	public let version: Int
	public let localeIdentifier: String?
	public let contentType: ContentType
	public let domains: [String]
	public let scriptPath: String
	public let sha256: String

	public init(
		id: String,
		name: String,
		title: String,
		version: Int,
		localeIdentifier: String? = nil,
		contentType: ContentType = .manga,
		domains: [String],
		scriptPath: String,
		sha256: String
	) {
		self.id = id
		self.name = name
		self.title = title
		self.version = version
		self.localeIdentifier = localeIdentifier
		self.contentType = contentType
		self.domains = domains
		self.scriptPath = scriptPath
		self.sha256 = sha256
	}
}

public struct ParserManifest: Codable, Equatable, Sendable {
	public static let supportedFormat = 1
	public static let currentApiVersion = 1

	public let format: Int
	public let apiVersion: Int
	public let bundleVersion: Int
	public let parsers: [ParserManifestEntry]

	public init(
		format: Int = ParserManifest.supportedFormat,
		apiVersion: Int = ParserManifest.currentApiVersion,
		bundleVersion: Int,
		parsers: [ParserManifestEntry]
	) {
		self.format = format
		self.apiVersion = apiVersion
		self.bundleVersion = bundleVersion
		self.parsers = parsers
	}
}

public struct SignedParserEnvelope: Codable, Sendable {
	/// Base64-encoded JSON payload of `ParserManifest`.
	public let payload: String
	/// Base64-encoded DER or raw P-256 ECDSA signature over the UTF-8 payload bytes.
	public let signature: String

	public init(payload: String, signature: String) {
		self.payload = payload
		self.signature = signature
	}
}

public enum ParserManifestVerifier {
	public static func verifyAndDecode(
		envelopeData: Data,
		publicKeyDERBase64: String
	) throws -> ParserManifest {
		let envelope: SignedParserEnvelope
		do {
			envelope = try JSONDecoder().decode(SignedParserEnvelope.self, from: envelopeData)
		} catch {
			throw AppError.parser(sourceName: "manifest", message: "Invalid signed envelope JSON: \(error.localizedDescription)")
		}

		guard let payloadData = Data(base64Encoded: envelope.payload),
		      let signatureData = Data(base64Encoded: envelope.signature),
		      let keyData = Data(base64Encoded: publicKeyDERBase64) else {
			throw AppError.parser(sourceName: "manifest", message: "Malformed base64 in manifest or public key")
		}

		let publicKey: P256.Signing.PublicKey
		do {
			publicKey = try P256.Signing.PublicKey(derRepresentation: keyData)
		} catch {
			throw AppError.parser(sourceName: "manifest", message: "Invalid P-256 public key: \(error.localizedDescription)")
		}

		let ecdsaSignature: P256.Signing.ECDSASignature
		do {
			ecdsaSignature = try P256.Signing.ECDSASignature(derRepresentation: signatureData)
		} catch {
			do {
				ecdsaSignature = try P256.Signing.ECDSASignature(rawRepresentation: signatureData)
			} catch {
				throw AppError.parser(sourceName: "manifest", message: "Invalid ECDSA signature encoding")
			}
		}

		guard publicKey.isValidSignature(ecdsaSignature, for: payloadData) else {
			throw AppError.parser(sourceName: "manifest", message: "Manifest ECDSA signature verification failed")
		}

		let manifest: ParserManifest
		do {
			manifest = try JSONDecoder().decode(ParserManifest.self, from: payloadData)
		} catch {
			throw AppError.parser(sourceName: "manifest", message: "Invalid manifest payload JSON: \(error.localizedDescription)")
		}

		guard manifest.format == ParserManifest.supportedFormat else {
			throw AppError.parser(sourceName: "manifest", message: "Unsupported manifest format \(manifest.format)")
		}
		guard manifest.apiVersion == ParserManifest.currentApiVersion else {
			throw AppError.parser(sourceName: "manifest", message: "Incompatible parser API version \(manifest.apiVersion)")
		}

		return manifest
	}

	public static func verifyScriptSHA256(scriptData: Data, expectedHex: String) -> Bool {
		let digest = SHA256.hash(data: scriptData)
		let actualHex = digest.map { String(format: "%02x", $0) }.joined()
		return actualHex.caseInsensitiveCompare(expectedHex.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
	}
}
