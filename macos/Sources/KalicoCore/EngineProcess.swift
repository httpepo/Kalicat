import Foundation

struct EngineProcess: Sendable {
    private static let searchPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    private static let killDelay = Duration.seconds(5)

    let executable: URL
    let home: URL
    let arguments: [String]
    var input = Data()
    let timeout: Duration

    @concurrent
    func run() async throws(EngineError) -> Data {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw .binaryMissing(path: executable.path)
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = home
        process.environment = ProcessInfo.processInfo.environment.merging(["PATH": Self.searchPath]) { _, new in new }
        let supply = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = supply
        process.standardOutput = output
        process.standardError = errors
        let (exits, exit) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { finished in
            exit.yield(finished.terminationStatus)
            exit.finish()
        }
        do {
            try process.run()
        } catch {
            throw .launchFailed(error.localizedDescription)
        }
        Self.write(input, to: supply)
        async let outputData = Self.readToEnd(output)
        async let errorData = Self.readToEnd(errors)
        let watchdog = stopWhenLate(process)
        let exitCode = await Task { await exits.reduce(0) { _, code in code } }.value
        watchdog.cancel()
        let (printed, complained) = await (outputData, errorData)
        if await watchdog.value {
            throw .timedOut(seconds: timeout / .seconds(1))
        }
        guard exitCode == 0 else {
            let message = [complained, printed].map(Self.text).filter { !$0.isEmpty }.joined(separator: "\n")
            throw .failed(exitCode: exitCode, output: message)
        }
        return printed
    }

    static func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stopWhenLate(_ process: Process) -> Task<Bool, Never> {
        Task { [timeout] in
            guard (try? await Task.sleep(for: timeout)) != nil else { return false }
            process.terminate()
            if (try? await Task.sleep(for: Self.killDelay)) != nil {
                kill(-process.processIdentifier, SIGKILL)
            }
            return true
        }
    }

    private static func write(_ input: Data, to pipe: Pipe) {
        let file = pipe.fileHandleForWriting
        _ = fcntl(file.fileDescriptor, F_SETNOSIGPIPE, 1)
        DispatchQueue.global(qos: .userInitiated).async {
            try? file.write(contentsOf: input)
            try? file.close()
        }
    }

    private static func readToEnd(_ pipe: Pipe) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: pipe.fileHandleForReading.readDataToEndOfFile())
            }
        }
    }
}
