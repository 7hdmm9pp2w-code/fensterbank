import AppKit
import Carbon
import Foundation

public struct AppleScriptFailure: Error, Equatable, Sendable {
    public var number: Int?
    public var message: String

    public init(number: Int?, message: String) {
        self.number = number
        self.message = message
    }
}

/// Serializes script loading and executes `NSAppleScript` on the main actor.
public actor AppleScriptRunner {
    public init() {}

    public func runBundledScript(named name: String) async throws -> String {
        try await loadAndExecute(named: name, handler: nil, arguments: [])
    }

    public func runBundledScript(
        named name: String,
        handler: String,
        arguments: [String]
    ) async throws -> String {
        try await loadAndExecute(named: name, handler: handler, arguments: arguments)
    }

    /// Compiles a bundled script into the cache without running it.
    func compileBundledScript(named name: String) async throws {
        try await Self.prepareScript(at: try scriptURL(named: name))
    }

    @MainActor
    private static func prepareScript(at url: URL) throws {
        _ = try compiledScript(at: url)
    }

    private func loadAndExecute(
        named name: String,
        handler: String?,
        arguments: [String]
    ) async throws -> String {
        try await Self.execute(
            scriptURL: try scriptURL(named: name),
            handler: handler,
            arguments: arguments
        )
    }

    private func scriptURL(named name: String) throws -> URL {
        let scriptURL = Bundle.main.url(
            forResource: name,
            withExtension: "applescript",
            subdirectory: "Scripts"
        ) ?? Bundle.module.url(
            forResource: name,
            withExtension: "applescript"
        )
        guard let scriptURL else {
            throw AppleScriptFailure(number: nil, message: "Missing script resource: \(name)")
        }
        return scriptURL
    }

    /// Compiled scripts by resource URL. Reading and compiling a Finder script costs far
    /// more than running it, and a tab restore runs several handlers per tab.
    @MainActor
    private static var compiledScripts: [URL: NSAppleScript] = [:]

    @MainActor
    private static func compiledScript(at url: URL) throws -> NSAppleScript {
        if let script = compiledScripts[url] {
            return script
        }
        let source: String
        do {
            source = try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw AppleScriptFailure(number: nil, message: error.localizedDescription)
        }
        guard let script = NSAppleScript(source: source) else {
            throw AppleScriptFailure(number: nil, message: "The script could not be compiled.")
        }
        var errorInfo: NSDictionary?
        guard script.compileAndReturnError(&errorInfo) else {
            throw AppleScriptFailure(
                number: (errorInfo?[NSAppleScript.errorNumber] as? NSNumber)?.intValue,
                message: (errorInfo?[NSAppleScript.errorMessage] as? String)
                    ?? "The script could not be compiled."
            )
        }
        compiledScripts[url] = script
        return script
    }

    @MainActor
    private static func execute(
        scriptURL: URL,
        handler: String?,
        arguments: [String]
    ) throws -> String {
        let script = try compiledScript(at: scriptURL)

        var errorInfo: NSDictionary?
        let result: NSAppleEventDescriptor
        if let handler {
            let event = NSAppleEventDescriptor(
                eventClass: AEEventClass(kASAppleScriptSuite),
                eventID: AEEventID(kASSubroutineEvent),
                targetDescriptor: nil,
                returnID: AEReturnID(kAutoGenerateReturnID),
                transactionID: AETransactionID(kAnyTransactionID)
            )
            event.setParam(
                NSAppleEventDescriptor(string: handler),
                forKeyword: AEKeyword(keyASSubroutineName)
            )
            let argumentList = NSAppleEventDescriptor.list()
            for (offset, argument) in arguments.enumerated() {
                argumentList.insert(
                    NSAppleEventDescriptor(string: argument),
                    at: offset + 1
                )
            }
            event.setParam(argumentList, forKeyword: AEKeyword(keyDirectObject))
            result = script.executeAppleEvent(event, error: &errorInfo)
        } else {
            result = script.executeAndReturnError(&errorInfo)
        }
        if let errorInfo {
            let number = (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue
            let message = (errorInfo[NSAppleScript.errorMessage] as? String)
                ?? "AppleScript execution failed."
            throw AppleScriptFailure(number: number, message: message)
        }

        guard let output = result.stringValue else {
            throw AppleScriptFailure(number: nil, message: "The script returned no text result.")
        }
        return output
    }
}
