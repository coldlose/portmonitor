import Foundation

struct CommandResult {
    let output: String
    let status: Int32
    var succeeded: Bool { status == 0 }
}

/// 외부 명령 실행. timeout이 지나면 강제로 끝낸다.
@discardableResult
func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 10) -> CommandResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return CommandResult(output: "", status: -1) }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if process.isRunning { process.terminate() }
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return CommandResult(output: String(decoding: data, as: UTF8.self), status: process.terminationStatus)
}

/// 후보 경로 중 실행 가능한 첫 번째. (Finder에서 실행된 앱은 PATH가 최소라 절대 경로로 찾는다)
func findExecutable(_ candidates: [String]) -> String? {
    candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
}

let homeDirectory = NSHomeDirectory()

/// 로컬 HTTP JSON 조회 (ngrok/cloudflared API). 실패하면 nil.
func fetchLocalJSON(_ urlString: String, timeout: TimeInterval = 1) -> Any? {
    guard let url = URL(string: urlString) else { return nil }
    var request = URLRequest(url: url)
    request.timeoutInterval = timeout
    let semaphore = DispatchSemaphore(value: 0)
    var result: Any?
    URLSession.shared.dataTask(with: request) { data, _, _ in
        if let data = data { result = try? JSONSerialization.jsonObject(with: data) }
        semaphore.signal()
    }.resume()
    _ = semaphore.wait(timeout: .now() + timeout + 0.5)
    return result
}
