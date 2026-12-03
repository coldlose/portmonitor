// PortMonitor 테스트. 실행: ./test.sh
// 외부 프레임워크 없이 Sources/*.swift(main.swift 제외)와 함께 컴파일된다.

import Foundation
import Darwin

// MARK: - 아주 작은 테스트 도구

var failures = 0
var passed = 0
var currentTest = ""

func test(_ name: String, _ body: () throws -> Void) {
    currentTest = name
    let before = failures
    do { try body() } catch { fail("threw \(error)") }
    if failures == before { passed += 1; print("  ok  \(name)") }
}

func fail(_ message: String, file: StaticString = #file, line: UInt = #line) {
    failures += 1
    print("FAIL  \(currentTest): \(message) (\(file):\(line))")
}

func expect<T: Equatable>(_ actual: T, _ expected: T, _ note: String = "", file: StaticString = #file, line: UInt = #line) {
    if actual != expected { fail("\(note) expected \(expected), got \(actual)", file: file, line: line) }
}

func expect(_ condition: Bool, _ note: String, file: StaticString = #file, line: UInt = #line) {
    if !condition { fail(note, file: file, line: line) }
}

// MARK: - 프로세스 헬퍼

/// 새 프로세스 그룹의 리더로 실행 (터미널이 작업을 띄우는 방식과 같음)
func spawnInNewGroup(_ args: [String]) -> pid_t {
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
    posix_spawnattr_setpgroup(&attr, 0)
    var pid: pid_t = 0
    let cArgs = args.map { strdup($0) } + [nil]
    defer { cArgs.forEach { free($0) } }
    let status = posix_spawn(&pid, args[0], nil, &attr, cArgs, environ)
    posix_spawnattr_destroy(&attr)
    precondition(status == 0, "spawn failed: \(status)")
    return pid
}

/// 같은 그룹(테스트 실행기의 그룹)에서 실행
func spawnInOwnGroup(_ args: [String]) -> pid_t {
    var pid: pid_t = 0
    let cArgs = args.map { strdup($0) } + [nil]
    defer { cArgs.forEach { free($0) } }
    precondition(posix_spawn(&pid, args[0], nil, nil, cArgs, environ) == 0)
    return pid
}

func children(of pid: pid_t) -> [pid_t] {
    var buffer = [pid_t](repeating: 0, count: 64)
    let count = proc_listchildpids(pid, &buffer, Int32(buffer.count * MemoryLayout<pid_t>.size))
    return Array(buffer.prefix(Int(max(count, 0)))).filter { $0 > 0 }
}

/// 조건이 참이 될 때까지 최대 timeout 초 기다린다
func eventually(_ timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        usleep(50_000)
    }
    return condition()
}

func reap(_ pids: [pid_t]) {
    for pid in pids {
        kill(pid, SIGKILL)
        var status: Int32 = 0
        waitpid(pid, &status, WNOHANG)
    }
}

/// 자식 프로세스를 정리해 좀비가 남지 않게 한다
func reapZombies() {
    var status: Int32 = 0
    while waitpid(-1, &status, WNOHANG) > 0 {}
}

// MARK: - 파서

print("Parsers")

test("kubectl port-forward with namespace") {
    expect(Tunnels.kubectlDetail("kubectl port-forward -n prod svc/api 8080:80"), "svc/api · prod")
    expect(Tunnels.kubectlDetail("kubectl --namespace=dev port-forward pod/web-1 3000"), "pod/web-1 · dev")
    expect(Tunnels.kubectlDetail("kubectl proxy --port 8001"), "proxy")
}

test("ssh -L / -D tunnels") {
    expect(Tunnels.sshDetail("ssh -N -L 5432:db.internal:5432 bastion", localPort: 5432).0, "→ db.internal:5432 via bastion")
    expect(Tunnels.sshDetail("ssh -fNL127.0.0.1:8080:web:80 -p 2222 user@host", localPort: 8080).0, "→ web:80 via user@host")
    expect(Tunnels.sshDetail("ssh -D 1080 -N proxyhost", localPort: 1080).0, "SOCKS via proxyhost")
}

test("cloudflared --url and trailing ports") {
    expect(Tunnels.cloudflaredTarget("cloudflared tunnel --url http://localhost:3000"), 3000)
    expect(Tunnels.cloudflaredTarget("cloudflared tunnel --url=localhost:8080"), 8080)
    expect(Tunnels.trailingPort("http://localhost:3000/path"), 3000)
    expect(Tunnels.trailingPort("3000"), 3000)
}

test("docker ps port column") {
    let ports = Containers.parseDockerPorts(
        "0.0.0.0:5432->5432/tcp, [::]:5432->5432/tcp, 127.0.0.1:8787-8788->8787-8788/tcp, 6379/tcp, 0.0.0.0:53->53/udp")
    expect(ports.keys.sorted(), [5432, 8787, 8788])
    expect(ports[5432] ?? [], ["0.0.0.0", "[::]"])
    expect(ports[8787] ?? [], ["127.0.0.1"])
}

test("docker context → runtime name") {
    expect(Containers.runtimeName(context: "orbstack\n"), "OrbStack")
    expect(Containers.runtimeName(context: "colima-dev"), "Colima")
    expect(Containers.runtimeName(context: "desktop-linux"), "Docker")
}

test("ps etime") {
    expect(ProcessScanner.parseElapsed("1-02:03:04"), 93784)
    expect(ProcessScanner.parseElapsed("02:03:04"), 7384)
    expect(ProcessScanner.parseElapsed("03:04"), 184)
}

test("tool name from command line") {
    expect(ProcessScanner.toolName(in: "node /app/node_modules/.bin/vite --port 5173"), "vite")
    expect(ProcessScanner.toolName(in: "/usr/bin/python3 -m uvicorn main:app"), "uvicorn")
    expect(ProcessScanner.toolName(in: "next-server (v15.0.0)"), "next")
    expect(ProcessScanner.toolName(in: "node server.js"), nil)
}

// MARK: - 필터

print("Filter")

test("dev runtimes are shown, apps and system services are hidden") {
    func shown(_ name: String, _ path: String?, include: Set<String> = [], exclude: Set<String> = []) -> Bool {
        ProcessScanner.isDevProcess(name: name, path: path, include: include, exclude: exclude)
    }
    expect(shown("node", "/opt/homebrew/bin/node"), "node")
    expect(shown("Python", "/Library/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python"),
           "framework Python inside Python.app")
    expect(shown("com.docker.backend", "/Applications/Docker.app/Contents/MacOS/com.docker.backend"), "Docker Desktop backend")
    expect(shown("main", "/private/var/folders/x/go-build123/b001/exe/main"), "go run binary")
    expect(!shown("node", "/Applications/Orca.app/Contents/Resources/node"), "node bundled in another app")
    expect(!shown("ControlCenter", "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"), "ControlCenter")
    expect(!shown("Google Chrome Helper", "/Applications/Google Chrome.app/Contents/MacOS/x"), "Chrome")
    expect(shown("air", "/Users/me/go/bin/air", include: ["air"]), "config include")
    expect(!shown("java", "/usr/bin/java", exclude: ["java"]), "config exclude")
}

// MARK: - 묶음

print("Grouping")

func item(_ port: Int?, _ name: String, key: String?, compose: String? = nil, kind: ItemKind = .process) -> PortItem {
    var item = PortItem(port: port, name: name, detail: name, kind: kind, stop: .none, identity: "\(name):\(port ?? 0)")
    item.groupKey = key
    item.composeProject = compose
    return item
}

test("two servers in the same repo form a group") {
    let entries = Grouping.build([item(5173, "vite", key: "/r/shop"), item(8000, "uvicorn", key: "/r/shop"),
                                  item(3000, "next", key: "/r/dashboard")])
    expect(entries.count, 2)
    if case .single(let single) = entries[0] { expect(single.name, "next") } else { fail("first entry should be next:3000") }
    if case .group(let name, _, _, let items) = entries[1] {
        expect(name, "shop")
        expect(items.map { $0.port }, [5173, 8000])
    } else { fail("second entry should be the shop group") }
}

test("a compose project is always a group, even with one container") {
    let entries = Grouping.build([item(nil, "postgres", key: "compose:artex", compose: "artex", kind: .container)])
    if case .group(let name, let detail, _, _) = entries.first { expect(name, "artex"); expect(detail, "Docker") }
    else { fail("expected a group") }
}

// MARK: - 설정

print("Config")

test("partial config uses defaults for missing keys") {
    let config = try JSONDecoder().decode(Config.self, from: Data(#"{"hidePorts":[5432],"editor":"Zed"}"#.utf8))
    expect(config.hidePorts, [5432])
    expect(config.editor, "Zed")
    expect(config.refreshInterval, 5)
    expect(config.staleAfterHours, 24)
}

// MARK: - 프로세스 종료

print("Process control")

test("start time identifies a process; a stale start time is never killed") {
    let pid = spawnInOwnGroup(["/bin/sleep", "30"])
    defer { reap([pid]) }
    guard let start = ProcessControl.startTime(of: pid) else { return fail("no start time") }
    expect(ProcessControl.isSameProcess(pid, startTime: start), "same process")
    expect(!ProcessControl.isSameProcess(pid, startTime: start + 1), "different start time")
    expect(ProcessControl.stop(pid, startTime: start + 1, timeout: 1), .skipped, "PID reuse guard")
    expect(ProcessControl.isAlive(pid), "process must survive a stale stop request")
    expect(ProcessControl.stop(pid, startTime: start, timeout: 1), .stoppedProcess, "own group → single process")
    expect(eventually { !ProcessControl.isAlive(pid) }, "process stopped")
}

test("npm-like job (leader → server): whole group is stopped like Ctrl+C") {
    // sh(리더) → sleep(서버). '; true'는 sh가 exec하지 않고 자식으로 띄우게 한다.
    let leader = spawnInNewGroup(["/bin/sh", "-c", "/bin/sleep 60; true"])
    defer { reap([leader]); reapZombies() }
    expect(eventually { children(of: leader).count == 1 }, "server started")
    guard let server = children(of: leader).first, let start = ProcessControl.startTime(of: server) else {
        return fail("no server")
    }
    expect(ProcessControl.safeGroup(for: server), leader, "safe group")
    expect(ProcessControl.stop(server, startTime: start, timeout: 2), .stoppedGroup(leader))
    expect(eventually { !ProcessControl.isAlive(server) && !ProcessControl.isAlive(leader) }, "leader and server gone")
}

test("server with its own child processes: still one chain, group stopped") {
    // sh(리더) → sh(서버) → sleep(서버의 자식 2개)
    let leader = spawnInNewGroup(["/bin/sh", "-c", "/bin/sh -c '/bin/sleep 61 & /bin/sleep 62; true'; true"])
    defer { reap([leader]); reapZombies() }
    expect(eventually { children(of: leader).count == 1 }, "server started")
    guard let server = children(of: leader).first else { return fail("no server") }
    expect(eventually { children(of: server).count == 2 }, "server children started")
    expect(ProcessControl.safeGroup(for: server), leader, "descendants of the server are allowed")
}

test("group with an unrelated sibling: only the server is stopped") {
    // sh(리더) → sleep 61(형제) + sleep 60(서버). 에이전트나 IDE가 여러 프로세스를 띄운 상황.
    // 서버가 끝난 뒤에도 리더가 계속 살아 있도록 마지막에 sleep 63을 둔다.
    let leader = spawnInNewGroup(["/bin/sh", "-c", "/bin/sleep 61 & /bin/sleep 60; /bin/sleep 63"])
    defer { killpg(leader, SIGKILL); reap([leader]); reapZombies() }
    expect(eventually { children(of: leader).count == 2 }, "both children started")
    let kids = children(of: leader)
    guard kids.count == 2 else { return fail("expected 2 children") }
    // 어느 쪽이 서버인지는 상관없다. 하나를 서버로 보고 나머지를 형제로 본다.
    let server = kids[0], sibling = kids[1]
    guard let start = ProcessControl.startTime(of: server) else { return fail("no start time") }
    expect(ProcessControl.safeGroup(for: server), nil, "sibling must block group stop")
    expect(ProcessControl.stop(server, startTime: start, timeout: 2), .stoppedProcess)
    expect(eventually { !ProcessControl.isAlive(server) }, "server stopped")
    expect(ProcessControl.isAlive(sibling), "sibling must survive")
    expect(ProcessControl.isAlive(leader), "leader must survive")
}

test("never stops the test runner's own process group") {
    let pid = spawnInOwnGroup(["/bin/sleep", "30"])
    defer { reap([pid]) }
    expect(ProcessControl.safeGroup(for: pid), nil)
}

// MARK: - 결과

print("\n\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
