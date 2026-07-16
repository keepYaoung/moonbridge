import Foundation

/// Makes moonbridge feel like a single install: on first run it checks
/// for the pieces it drives (Sunshine host, Moonlight client, headscale
/// networking) and installs the missing ones via Homebrew. We don't
/// bundle the GPL binaries inside the .app — brew keeps them updatable
/// and license-clean — but the user only ever launches moonbridge.
enum DependencyManager {

    struct Dependency {
        let name: String
        let present: () -> Bool
        let brewArgs: [String]   // arguments to `brew`
        let note: String
    }

    static let all: [Dependency] = [
        Dependency(name: "Sunshine (호스트)",
                   present: { FileManager.default.isExecutableFile(atPath: SunshineService.binaryPath) },
                   brewArgs: ["install", "lizardbyte/homebrew/sunshine"],
                   note: "이 Mac을 스트리밍 호스트로 만듭니다."),
        Dependency(name: "Moonlight (클라이언트)",
                   present: { MoonlightClient.isInstalled },
                   brewArgs: ["install", "--cask", "moonlight"],
                   note: "다른 기기의 화면을 이 Mac에서 받습니다."),
        Dependency(name: "headscale (네트워크)",
                   present: { FileManager.default.isExecutableFile(atPath: HeadscaleManager.binaryPath) },
                   brewArgs: ["install", "headscale-cli"],
                   note: "기기 간 보안 네트워크를 구성합니다."),
    ]

    static var missing: [Dependency] { all.filter { !$0.present() } }

    static let brewPath = "/opt/homebrew/bin/brew"
    static var brewAvailable: Bool { FileManager.default.isExecutableFile(atPath: brewPath) }

    /// Install one dependency; returns (success, output) for UI feedback.
    static func install(_ dependency: Dependency) -> (ok: Bool, output: String) {
        guard brewAvailable else {
            return (false, "Homebrew가 필요합니다: https://brew.sh 에서 설치 후 다시 시도하세요.")
        }
        // Casks may require trusting the LizardByte tap first (Sunshine).
        if dependency.brewArgs.contains("lizardbyte/homebrew/sunshine") {
            _ = SunshineService.run(brewPath, ["tap", "lizardbyte/homebrew"])
        }
        let result = SunshineService.run(brewPath, dependency.brewArgs)
        return (result.ok, result.ok ? "설치 완료" : (result.stderr.isEmpty ? result.stdout : result.stderr))
    }
}
