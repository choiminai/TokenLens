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

    static var shortcutsMenuItem: String {
        isKorean ? "단축키 설정..." : "Shortcuts..."
    }

    static var shortcutWindowTitle: String {
        isKorean ? "TokenLens 단축키 설정" : "TokenLens Shortcuts"
    }

    static var shortcutActiveWindowLabel: String {
        isKorean ? "활성 창 OCR" : "Active Window OCR"
    }

    static var shortcutFullScreenLabel: String {
        isKorean ? "전체 화면 OCR" : "Full Screen OCR"
    }

    static var shortcutRecordingButton: String {
        isKorean ? "입력 대기..." : "Press keys..."
    }

    static var shortcutHintDefault: String {
        isKorean
            ? "버튼을 클릭한 뒤 원하는 단축키를 누르세요 (ESC 취소)."
            : "Click a button, then press your desired shortcut (ESC to cancel)."
    }

    static var shortcutHintRecording: String {
        isKorean
            ? "⌃ / ⌥ / ⌘ 중 하나 이상과 함께 키를 누르세요 (ESC 취소)..."
            : "Press a key with ⌃, ⌥, or ⌘ (ESC to cancel)..."
    }

    static var shortcutNeedModifier: String {
        isKorean
            ? "⌃, ⌥, ⌘ 중 최소 1개 수식키와 함께 입력해야 합니다."
            : "Include at least one modifier key (⌃, ⌥, or ⌘)."
    }

    static var shortcutDuplicateError: String {
        isKorean
            ? "다른 모드와 중복된 단축키입니다. 다른 조합을 입력하세요."
            : "Shortcut already assigned to the other mode."
    }

    static var shortcutResetDefaults: String {
        isKorean ? "기본값 복원" : "Reset Defaults"
    }

    static var shortcutResetCompleted: String {
        isKorean ? "기본 단축키(⌥X / ⌥Z)로 복원되었습니다." : "Reset to default shortcuts (⌥X / ⌥Z)."
    }

    static var shortcutDone: String {
        isKorean ? "닫기" : "Done"
    }

    static func shortcutSaved(_ display: String) -> String {
        isKorean ? "단축키가 \(display)(으)로 저장되었습니다." : "Shortcut saved as \(display)."
    }

    static var includeCoordinates: String {
        isKorean ? "좌표 포함 ([x,y])" : "Include Coordinates ([x,y])"
    }

    static var hudCoordsEnabled: String {
        isKorean ? "좌표 포함 켜짐 ([x,y])" : "Coordinates enabled ([x,y])"
    }

    static var hudCoordsDisabled: String {
        isKorean ? "좌표 포함 꺼짐 (최소 토큰 모드)" : "Coordinates disabled (minimal token mode)"
    }

    static var statusCoordsEnabled: String {
        isKorean ? "상태: 출력에 [x,y] 좌표 포함" : "Status: [x,y] coordinates enabled"
    }

    static var statusCoordsDisabled: String {
        isKorean ? "상태: [x,y] 좌표 생략 (최소 토큰)" : "Status: [x,y] coordinates omitted (minimal tokens)"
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

    static func statusReady(
        activeLabel: String,
        fullScreenLabel: String,
        activeWindowOK: Bool,
        fullScreenOK: Bool
    ) -> String {
        switch (activeWindowOK, fullScreenOK) {
        case (true, true):
            return isKorean
                ? "상태: 대기 중 (\(activeLabel) 창 · \(fullScreenLabel) 전체)"
                : "Status: Ready (\(activeLabel) Window · \(fullScreenLabel) Full)"
        case (true, false):
            return isKorean
                ? "상태: \(activeLabel) 활성 · \(fullScreenLabel) 등록 실패"
                : "Status: \(activeLabel) Ready · \(fullScreenLabel) Failed"
        case (false, true):
            return isKorean
                ? "상태: \(activeLabel) 등록 실패 · \(fullScreenLabel) 활성"
                : "Status: \(activeLabel) Failed · \(fullScreenLabel) Ready"
        case (false, false):
            return isKorean
                ? "상태: 단축키 등록 실패 (\(activeLabel) / \(fullScreenLabel) 충돌 확인)"
                : "Status: Hotkey registration failed (check \(activeLabel) / \(fullScreenLabel))"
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
