import Foundation
import Darwin

/// 프로세스 식별과 안전한 종료.
///
/// 1. 종료 직전에 PID와 시작 시각이 스캔 때와 같은지 확인한다. 그 사이 프로세스가 끝나고
///    PID가 재사용됐다면 엉뚱한 프로세스를 죽이지 않도록 아무것도 하지 않는다.
/// 2. 터미널에서 `npm run dev`처럼 띄운 서버는 Ctrl+C와 같이 프로세스 그룹 전체에 SIGINT를 보낸다.
///    포트를 잡은 자식만 죽이면 npm, nodemon, `uvicorn --reload` 같은 부모가 남거나 서버를 다시 띄우기 때문이다.
///    단, 그룹이 "리더 → … → 서버 → 서버의 자식" 한 줄기로만 이뤄졌을 때만 그렇게 한다.
///    줄기 밖의 프로세스가 섞여 있으면(에이전트, IDE, GUI 앱이 띄운 경우 등) 서버 프로세스 하나만 종료한다.
enum ProcessControl {
    struct Info {
        let pid: pid_t
        let ppid: pid_t
        let pgid: pid_t
        /// 시작 시각 (마이크로초). PID와 함께 프로세스를 유일하게 식별한다.
        let startTime: UInt64
        let isZombie: Bool
    }

    enum Outcome: Equatable {
        case stoppedProcess
        case stoppedGroup(pid_t)
        /// 스캔 이후 프로세스가 바뀌었거나 이미 없어서 아무것도 하지 않음
        case skipped
    }

    private static let zombieStatus: UInt32 = 5   // SZOMB
    private static let maxGroupSize = 32

    static func info(_ pid: pid_t) -> Info? {
        guard pid > 0 else { return nil }
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        return Info(pid: pid,
                    ppid: pid_t(bsd.pbi_ppid),
                    pgid: pid_t(bsd.pbi_pgid),
                    startTime: UInt64(bsd.pbi_start_tvsec) * 1_000_000 + UInt64(bsd.pbi_start_tvusec),
                    isZombie: bsd.pbi_status == zombieStatus)
    }

    static func startTime(of pid: pid_t) -> UInt64? { info(pid)?.startTime }

    /// 같은 PID + 같은 시작 시각 + 아직 살아 있음
    static func isSameProcess(_ pid: pid_t, startTime: UInt64) -> Bool {
        guard let current = info(pid) else { return false }
        return current.startTime == startTime && !current.isZombie
    }

    static func isAlive(_ pid: pid_t) -> Bool {
        guard let current = info(pid) else { return false }
        return !current.isZombie
    }

    static func groupMembers(_ pgid: pid_t) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 1024)
        let bytes = proc_listpids(UInt32(PROC_PGRP_ONLY), UInt32(pgid), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard bytes > 0 else { return [] }
        return Array(pids.prefix(Int(bytes) / MemoryLayout<pid_t>.size)).filter { $0 > 0 }
    }

    /// Ctrl+C처럼 그룹째 종료해도 안전하면 그 그룹 ID, 아니면 nil
    static func safeGroup(for pid: pid_t) -> pid_t? {
        guard let target = info(pid) else { return nil }
        let pgid = target.pgid
        // launchd, 이 앱 자신의 그룹은 제외
        guard pgid > 1, pgid != getpgrp() else { return nil }
        guard let leader = info(pgid), leader.pgid == pgid else { return nil }
        // 리더의 부모는 다른 그룹이어야 한다 (셸이 작업을 새 그룹으로 띄운 경우)
        guard let leaderParent = info(leader.ppid), leaderParent.pgid != pgid else { return nil }
        // 리더가 다른 앱 번들 안의 실행 파일이면(GUI 앱) 제외
        if let path = ProcessScanner.executablePath(of: pgid),
           let bundle = ProcessScanner.innermostAppBundle(in: path),
           !Defaults.allowedAppBundles.contains(bundle.lowercased()) {
            return nil
        }

        let members = groupMembers(pgid)
        guard !members.isEmpty, members.count <= maxGroupSize, members.contains(pid) else { return nil }

        // 서버에서 리더까지의 줄기
        var chain: Set<pid_t> = [pid]
        var current = target
        while current.pid != pgid {
            guard let parent = info(current.ppid), parent.pgid == pgid else { return nil }
            chain.insert(parent.pid)
            current = parent
        }

        // 나머지 구성원은 모두 서버의 자손이어야 한다 (줄기에서 갈라진 형제가 있으면 안 됨)
        for member in members where !chain.contains(member) {
            guard var node = info(member) else { continue }   // 그 사이 끝난 프로세스
            var reachedTarget = false
            for _ in 0..<64 {
                if node.ppid == pid { reachedTarget = true; break }
                if chain.contains(node.ppid) { return nil }
                guard let parent = info(node.ppid), parent.pgid == pgid else { return nil }
                node = parent
            }
            if !reachedTarget { return nil }
        }
        return pgid
    }

    /// 확인 후 종료. 그룹이면 SIGINT(Ctrl+C), 아니면 SIGTERM. timeout 안에 안 끝나면 SIGKILL.
    @discardableResult
    static func stop(_ pid: pid_t, startTime: UInt64, timeout: TimeInterval) -> Outcome {
        guard isSameProcess(pid, startTime: startTime) else { return .skipped }

        if let pgid = safeGroup(for: pid), let leaderStart = self.startTime(of: pgid) {
            killpg(pgid, SIGINT)
            if waitUntil(timeout: timeout, { !isAlive(pid) && !isAlive(pgid) }) { return .stoppedGroup(pgid) }
            killpg(pgid, SIGTERM)
            if waitUntil(timeout: 1, { !isAlive(pid) && !isAlive(pgid) }) { return .stoppedGroup(pgid) }
            // 그룹 리더가 그대로일 때만 강제 종료
            if isSameProcess(pgid, startTime: leaderStart) { killpg(pgid, SIGKILL) }
            if isSameProcess(pid, startTime: startTime) { kill(pid, SIGKILL) }
            _ = waitUntil(timeout: 1) { !isAlive(pid) }
            return .stoppedGroup(pgid)
        }

        kill(pid, SIGTERM)
        if !waitUntil(timeout: timeout, { !isAlive(pid) }), isSameProcess(pid, startTime: startTime) {
            kill(pid, SIGKILL)
            _ = waitUntil(timeout: 1) { !isAlive(pid) }
        }
        return .stoppedProcess
    }

    private static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(50_000)
        }
        return condition()
    }
}
