import Foundation
import JavaScriptCore
import KotatsuCore
import KotatsuNetwork

/// Executes sandboxed manga parser scripts in an isolated `JavaScriptCore` context.
///
/// Security model & documented limitations:
/// - Each `JavaScriptParserSession` owns an isolated `JSVirtualMachine` and `JSContext` with no filesystem APIs,
///   no `XMLHttpRequest`/`fetch`, and no native code loading.
/// - All network requests are routed through `MangaLoaderContextProtocol` (`KotatsuNetwork`) and restricted to `http`/`https`.
/// - HTML parsing and CSS selector queries are executed in Swift via `SwiftSoup` (`HTMLDocument`) rather than a DOM/WebView.
/// - Limitation: `JavaScriptCore` public iOS API does not expose a mid-instruction preemptive interrupt for tight synchronous
///   `while(true){}` loops without private C SPI (`JSContextGroupSetExecutionTimeLimit`). Async operations and script calls
///   are bounded by a Swift `Task` timeout (`executionTimeoutSeconds`).
private final class JSHTMLHandleStore: @unchecked Sendable {
	private let lock = NSLock()
	private var documents: [Int: HTMLDocument] = [:]
	private var elements: [Int: HTMLElement] = [:]
	private var nextHandleId: Int = 1
	private let maxElementHandles: Int

	init(maxElementHandles: Int) {
		self.maxElementHandles = maxElementHandles
	}

	func reset() {
		lock.lock()
		defer { lock.unlock() }
		documents.removeAll()
		elements.removeAll()
		nextHandleId = 1
	}

	func parseHTML(_ html: String, base: String?, defaultBaseURL: String) -> Int {
		let resolvedBase = (base?.isEmpty == false) ? base! : defaultBaseURL
		guard let doc = try? HTMLDocument.parse(html: html, baseURL: resolvedBase) else { return -1 }
		lock.lock()
		defer { lock.unlock() }
		guard nextHandleId < maxElementHandles else { return -1 }
		let id = nextHandleId
		nextHandleId += 1
		documents[id] = doc
		return id
	}

	func selectDoc(_ docId: Int, css: String) -> [Int] {
		lock.lock()
		let doc = documents[docId]
		lock.unlock()
		guard let doc, let found = try? doc.select(css) else { return [] }
		lock.lock()
		defer { lock.unlock() }
		return found.prefix(max(0, maxElementHandles - nextHandleId)).map { el in
			let id = nextHandleId
			nextHandleId += 1
			elements[id] = el
			return id
		}
	}

	func selectElement(_ elId: Int, css: String) -> [Int] {
		lock.lock()
		let el = elements[elId]
		lock.unlock()
		guard let el, let found = try? el.select(css) else { return [] }
		lock.lock()
		defer { lock.unlock() }
		return found.prefix(max(0, maxElementHandles - nextHandleId)).map { child in
			let id = nextHandleId
			nextHandleId += 1
			elements[id] = child
			return id
		}
	}

	func elementText(_ elId: Int) -> String {
		lock.lock()
		let el = elements[elId]
		lock.unlock()
		return el?.text() ?? ""
	}

	func elementAttr(_ elId: Int, name: String) -> String {
		lock.lock()
		let el = elements[elId]
		lock.unlock()
		return el?.attr(name) ?? ""
	}

	func elementAbsUrl(_ elId: Int, name: String) -> String {
		lock.lock()
		let el = elements[elId]
		lock.unlock()
		return el?.absUrl(name) ?? ""
	}
}

public actor JavaScriptParserSession {
	private let sourceName: String
	private let loaderContext: any MangaLoaderContextProtocol
	private let executionTimeoutSeconds: TimeInterval
	private let vm: JSVirtualMachine
	private let context: JSContext
	private let handleStore = JSHTMLHandleStore(maxElementHandles: JavaScriptParserSession.maxElementHandles)
	private static let maxScriptBytes = 2 * 1024 * 1024
	private static let maxElementHandles = 50_000

	public init(
		sourceName: String,
		script: String,
		loaderContext: any MangaLoaderContextProtocol,
		executionTimeoutSeconds: TimeInterval = 15.0
	) throws {
		guard script.utf8.count <= Self.maxScriptBytes else {
			throw AppError.parser(sourceName: sourceName, message: "Parser script exceeds maximum allowed size")
		}
		self.sourceName = sourceName
		self.loaderContext = loaderContext
		self.executionTimeoutSeconds = executionTimeoutSeconds
		self.vm = JSVirtualMachine()
		guard let ctx = JSContext(virtualMachine: vm) else {
			throw AppError.parser(sourceName: sourceName, message: "Failed to allocate JSContext")
		}
		self.context = ctx
		self.context.name = "KotatsuParser.\(sourceName)"

		var capturedError: String?
		ctx.exceptionHandler = { _, exception in
			capturedError = exception?.toString() ?? "Unknown JS exception"
		}

		Self.installStandardBridge(into: ctx)
		ctx.evaluateScript(script)

		if let capturedError {
			throw AppError.parser(sourceName: sourceName, message: "Script load failed: \(capturedError)")
		}
	}

	public func callFunction(
		_ name: String,
		arguments: [Any] = [],
		domain: String
	) async throws -> Any? {
		handleStore.reset()

		installHTMLBridge(into: context, defaultBaseURL: "https://\(domain)")

		let timeout = executionTimeoutSeconds
		let source = sourceName

		return try await withThrowingTaskGroup(of: Any?.self) { group in
			group.addTask { [self] in
				try await self.invokeJS(functionName: name, arguments: arguments)
			}
			group.addTask {
				try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
				throw AppError.parser(sourceName: source, message: "Parser execution timed out after \(Int(timeout))s")
			}

			guard let first = try await group.next() else {
				throw AppError.parser(sourceName: source, message: "Parser execution produced no result")
			}
			group.cancelAll()
			return first
		}
	}

	private func invokeJS(functionName: String, arguments: [Any]) async throws -> Any? {
		try Task.checkCancellation()

		// Pre-fetch support: if the JS parser exposes a `buildRequest(op, args)` or direct synchronous/HTML-string API,
		// we support both direct `fn(args)` on preloaded payloads and `kotatsuFetch` synchronous-bridged requests
		// via a dedicated async preflight if `fn` returns a `{ __kotatsuRequest: ... }` descriptor.
		let result = try evaluateFunction(functionName, arguments: arguments)

		if let dict = result as? [String: Any],
		   let requestSpec = dict["__kotatsuRequest"] as? [String: Any],
		   let urlString = requestSpec["url"] as? String,
		   let url = URL(string: urlString) {
			let methodRaw = (requestSpec["method"] as? String)?.uppercased() ?? "GET"
			let headers = requestSpec["headers"] as? [String: String] ?? [:]
			let bodyString = requestSpec["body"] as? String

			let response: HTTPResponse
			if methodRaw == "POST" {
				response = try await loaderContext.httpPost(
					url: url,
					headers: headers,
					body: bodyString?.data(using: .utf8),
					sourceName: sourceName
				)
			} else {
				response = try await loaderContext.httpGet(
					url: url,
					headers: headers,
					sourceName: sourceName
				)
			}

			try Task.checkCancellation()
			let callbackName = (requestSpec["then"] as? String) ?? "\(functionName)Parse"
			let payload: [String: Any] = [
				"statusCode": response.statusCode,
				"url": response.finalURL.absoluteString,
				"body": try response.asString(),
				"headers": response.headers,
			]
			return try evaluateFunction(callbackName, arguments: [payload] + arguments)
		}

		return result
	}

	private func evaluateFunction(_ name: String, arguments: [Any]) throws -> Any? {
		guard let fn = context.objectForKeyedSubscript(name), !fn.isUndefined else {
			throw AppError.parser(sourceName: sourceName, message: "Missing JS function '\(name)'")
		}

		var jsException: String?
		context.exceptionHandler = { _, exc in
			jsException = exc?.toString() ?? "Unknown JS error"
		}

		let value = fn.call(withArguments: arguments)
		if let jsException {
			throw AppError.parser(sourceName: sourceName, message: "JS error in '\(name)': \(jsException)")
		}
		if value?.isUndefined == true || value?.isNull == true {
			return nil
		}
		return value?.toObject()
	}

	private static func installStandardBridge(into context: JSContext) {
		let resolveURLBlock: @convention(block) (String, String) -> String = { path, base in
			URLResolver.resolve(path, against: base)
		}
		context.setObject(resolveURLBlock, forKeyedSubscript: "__kotatsuResolveUrl" as NSString)

		let bootstrapJS = """
		var Kotatsu = {
			resolveUrl: function(path, base) {
				return __kotatsuResolveUrl(String(path || ""), String(base || ""));
			},
			request: function(url, thenFn, options) {
				options = options || {};
				return {
					__kotatsuRequest: {
						url: String(url),
						method: String(options.method || "GET"),
						headers: options.headers || {},
						body: options.body ? String(options.body) : null,
						then: String(thenFn)
					}
				};
			}
		};
		"""
		context.evaluateScript(bootstrapJS)
	}

	private func installHTMLBridge(into context: JSContext, defaultBaseURL: String) {
		let store = handleStore
		let parseBlock: @convention(block) (String, String?) -> Int = { [weak store] html, base in
			store?.parseHTML(html, base: base, defaultBaseURL: defaultBaseURL) ?? -1
		}

		let selectDocBlock: @convention(block) (Int, String) -> [Int] = { [weak store] docId, css in
			store?.selectDoc(docId, css: css) ?? []
		}

		let selectElBlock: @convention(block) (Int, String) -> [Int] = { [weak store] elId, css in
			store?.selectElement(elId, css: css) ?? []
		}

		let textBlock: @convention(block) (Int) -> String = { [weak store] elId in
			store?.elementText(elId) ?? ""
		}

		let attrBlock: @convention(block) (Int, String) -> String = { [weak store] elId, attrName in
			store?.elementAttr(elId, name: attrName) ?? ""
		}

		let absUrlBlock: @convention(block) (Int, String) -> String = { [weak store] elId, attrName in
			store?.elementAbsUrl(elId, name: attrName) ?? ""
		}

		context.setObject(parseBlock, forKeyedSubscript: "__htmlParse" as NSString)
		context.setObject(selectDocBlock, forKeyedSubscript: "__htmlDocSelect" as NSString)
		context.setObject(selectElBlock, forKeyedSubscript: "__htmlElSelect" as NSString)
		context.setObject(textBlock, forKeyedSubscript: "__htmlElText" as NSString)
		context.setObject(attrBlock, forKeyedSubscript: "__htmlElAttr" as NSString)
		context.setObject(absUrlBlock, forKeyedSubscript: "__htmlElAbsUrl" as NSString)

		let htmlWrapperJS = """
		function __El(id) { this._id = id; }
		__El.prototype.select = function(css) {
			return __htmlElSelect(this._id, String(css)).map(function(id) { return new __El(id); });
		};
		__El.prototype.selectFirst = function(css) {
			var list = this.select(css);
			return list.length > 0 ? list[0] : null;
		};
		__El.prototype.text = function() { return __htmlElText(this._id); };
		__El.prototype.attr = function(name) { return __htmlElAttr(this._id, String(name)); };
		__El.prototype.absUrl = function(name) { return __htmlElAbsUrl(this._id, String(name)); };

		var Html = {
			parse: function(html, baseUrl) {
				var docId = __htmlParse(String(html || ""), baseUrl ? String(baseUrl) : null);
				return {
					select: function(css) {
						if (docId < 0) return [];
						return __htmlDocSelect(docId, String(css)).map(function(id) { return new __El(id); });
					},
					selectFirst: function(css) {
						var list = this.select(css);
						return list.length > 0 ? list[0] : null;
					}
				};
			}
		};
		"""
		context.evaluateScript(htmlWrapperJS)
	}
}
