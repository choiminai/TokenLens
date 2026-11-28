import Foundation

enum AppStrings {
    static var isKorean: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("ko") ?? false
    }

    static var statusInitializing: String {
        isKorean ? "상태: 초기화 중..." : "Status: Initializing..."
    }

    static var openPermissionSettings: String {
        isKorean ? "화면 기록 권한 설정 열기..." : "Open Screen Recording Settings..."
    }

    static var copyMCPCommand: String {
        isKorean ? "MCP 명령어 복사" : "Copy MCP Command"
    }

    static var launchAtLogin: String {
        isKorean ? "로그인 시 자동 실행" : "Launch at Login"
    }

    static var quit: String {
        isKorean ? "종료 (Quit)" : "Quit TokenLens"
    }

    static func statusReady(activeWindowOK: Bool, fullScreenOK: Bool) -> String {
        switch (activeWindowOK, fullScreenOK) {
        case (true, true):
            return isKorean ? "상태: 대기 중 (⌥X 창 · ⌥Z 전체)" : "Status: Ready (⌥X Window · ⌥Z Full)"
        case (true, false):
            return isKorean ? "상태: ⌥X 활성 · ⌥Z 등록 실패" : "Status: ⌥X Ready · ⌥Z Failed"
        case (false, true):
            return isKorean ? "상태: ⌥X 등록 실패 · ⌥Z 활성" : "Status: ⌥X Failed · ⌥Z Ready"
        case (false, false):
            return isKorean ? "상태: 단축키 등록 실패 (⌥X / ⌥Z 충돌 확인)" : "Status: Hotkey registration failed (check ⌥X / ⌥Z)"
        }
    }

    static func modeLabel(isActiveWindow: Bool) -> String {
        if isKorean {
            return isActiveWindow ? "활성 창" : "전체 화면"
        } else {
            return isActiveWindow ? "Active Window" : "Full Screen"
        }
    }

    static func statusProcessing(modeLabel: String) -> String {
        isKorean ? "상태: \(modeLabel) 캡처 및 OCR 처리 중..." : "Status: Capturing & running OCR (\(modeLabel))..."
    }

    static func hudCopied(modeLabel: String, lines: Int, chars: Int) -> String {
        isKorean
            ? "\(modeLabel) 복사 완료 (\(lines)줄 / \(chars)자)"
            : "\(modeLabel) copied (\(lines) lines / \(chars) chars)"
    }

    static func statusCopied(modeLabel: String, time: String, lines: Int, chars: Int) -> String {
        isKorean
            ? "상태: \(modeLabel) 복사 완료 (\(time) · \(lines)줄 / \(chars)자)"
            : "Status: \(modeLabel) copied (\(time) · \(lines) lines / \(chars) chars)"
    }

    static var hudPermissionRequired: String {
        isKorean ? "화면 기록 권한 필요" : "Screen Recording permission required"
    }

    static var statusPermissionRequired: String {
        isKorean ? "상태: 화면 기록 권한 필요 (시스템 설정에서 허용)" : "Status: Screen Recording permission required"
    }

    static func hudCaptureFailed(modeLabel: String) -> String {
        isKorean ? "\(modeLabel) 캡처/OCR 실패" : "\(modeLabel) capture/OCR failed"
    }

    static func statusCaptureFailed(_ detail: String) -> String {
        isKorean ? "상태: 처리 실패 (\(detail))" : "Status: Failed (\(detail))"
    }

    static var hudMCPCopied: String {
        isKorean ? "MCP 명령어 복사 완료" : "MCP command copied"
    }

    static var statusMCPCopied: String {
        isKorean ? "상태: MCP 명령어 복사 완료" : "Status: MCP command copied"
    }

    static var hudLoginEnabled: String {
        isKorean ? "로그인 시 자동 실행 켜짐" : "Launch at Login enabled"
    }

    static var statusLoginEnabled: String {
        isKorean ? "상태: 로그인 시 자동 실행 등록됨" : "Status: Launch at Login enabled"
    }

    static var hudLoginDisabled: String {
        isKorean ? "로그인 시 자동 실행 꺼짐" : "Launch at Login disabled"
    }

    static var statusLoginDisabled: String {
        isKorean ? "상태: 로그인 시 자동 실행 해제됨" : "Status: Launch at Login disabled"
    }

    static var hudLoginApproval: String {
        isKorean ? "시스템 설정에서 로그인 항목 승인 필요" : "Approval required in Login Items settings"
    }

    static var statusLoginApproval: String {
        isKorean ? "상태: 자동 실행 승인 대기 (시스템 설정 → 로그인 항목)" : "Status: Pending approval in Login Items"
    }

    static var hudLoginFailed: String {
        isKorean ? "자동 실행 등록 실패 (응용 프로그램 폴더에서 실행 권장)" : "Launch at Login failed (move app to Applications)"
    }

    static func statusLoginFailed(_ detail: String) -> String {
        isKorean ? "상태: 자동 실행 설정 실패 (\(detail))" : "Status: Launch at Login failed (\(detail))"
    }
}
