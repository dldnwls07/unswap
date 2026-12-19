import Foundation
import Testing
import UnswapCore
@testable import UnswapSystem

@Test func diagnosticReportSharesScanSchemaAndOmitsPrivateValues() throws {
    let user = "unswap-report-fixture-user"
    let home = "/Users/\(user)"
    let process = ProcessSnapshot(
        id: ProcessIdentity(pid: 42, startMicros: 1), parentPID: 2,
        executablePath: "\(home)/bin/python-\(user)",
        arguments: ["\(home)/private.py", "UNSWAP_ENV_SECRET=ignored", "UNSWAP_FIXTURE_SERIAL"],
        cpuTime: .seconds(1), diskIOBytes: 0, physFootprint: 500,
        listeningPorts: [], establishedConnections: 0, workingDirectory: home
    )
    let diagnosis = ProcessDiagnosis(
        match: ToolMatch(tool: .python, version: "1.2.3-\(user)", detail: process.arguments.joined(separator: " ")),
        support: .detectOnly, state: .observing, evidence: []
    )
    let sample = ScanSample(
        tree: ProcessTree([process]), baseline: [:], capturedAt: Date(timeIntervalSince1970: 1),
        wallSec: 3, awakeSec: 3, diagnoses: [process.id: diagnosis]
    )
    let settings = CoreSettings(protectedTools: [.gradle, ToolID(rawValue: user)], disabledRules: [.mcp])
    let report = DiagnosticReport(
        appVersion: "0.1.0-beta.1", settings: settings, autoCleanEnabled: true,
        updateCadence: .never, launchAtLogin: false, backgroundMode: "closeWindowOnly"
    )
    let memory = MemoryStats(totalBytes: 10, usedBytes: 8, swapUsedBytes: 0, pressure: .normal)
    let hardware = HardwareInfoReader.read()
    let bootTime = try #require(hardware.bootTime)
    let earliestUptime = Int64(max(0, Date().timeIntervalSince(bootTime)))
    let data = try report.encode(scan: sample, memory: memory)
    let latestUptime = Int64(max(0, Date().timeIntervalSince(bootTime)))
    let text = try #require(String(bytes: data, encoding: .utf8))
    let forbidden = [user, home, "UNSWAP_ENV_SECRET", "UNSWAP_FIXTURE_SERIAL",
                     "\"argv\"", "\"cwd\"", "\"environment\"", "\"serialNumber\"", "\"username\""]
    for token in forbidden { #expect(!text.contains(token)) }

    let payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(payload["appVersion"] as? String == "0.1.0-beta.1")
    let scan = try #require(payload["scan"] as? [String: Any])
    let cli = sample.jsonObject(memory: memory, mode: .standard)
    #expect(Set(scan.keys) == Set(cli.keys))
    let reportSettings = try #require(payload["settings"] as? [String: Any])
    #expect(reportSettings["protectedTools"] as? [String] == ["gradle"])
    #expect(reportSettings["autoCleanEnabled"] as? Bool == true)
    let uptime = try #require(payload["uptimeSeconds"] as? Int64)
    #expect((earliestUptime...latestUptime).contains(uptime))
    #expect(payload["modelIdentifier"] as? String == hardware.modelIdentifier)
    #expect(payload["macOSVersion"] as? String == hardware.osVersion)
    let row = try #require((scan["processes"] as? [[String: Any]])?.first)
    let cliRow = try #require((cli["processes"] as? [[String: Any]])?.first)
    #expect(Set(row.keys) == Set(cliRow.keys))
    #expect(row["exe"] as? String == "python")
    #expect(row["detail"] is NSNull)
    #expect(row["version"] is NSNull)
}

@Test func diagnosticReportEncodesAutoCleanDisabled() throws {
    let process = ProcessSnapshot(
        id: ProcessIdentity(pid: 99, startMicros: 2), parentPID: 1,
        executablePath: "/usr/bin/python3",
        arguments: ["/tmp/sample.py", "UNSWAP_DISABLED_SECRET"],
        cpuTime: .seconds(1), diskIOBytes: 0, physFootprint: 256,
        listeningPorts: [], establishedConnections: 0, workingDirectory: "/tmp"
    )
    let sample = ScanSample(
        tree: ProcessTree([process]), baseline: [:], capturedAt: Date(timeIntervalSince1970: 1),
        wallSec: 3, awakeSec: 3, diagnoses: [:]
    )
    let report = DiagnosticReport(
        appVersion: "0.1.0-beta.1", settings: CoreSettings(), autoCleanEnabled: false,
        updateCadence: .weekly, launchAtLogin: false, backgroundMode: "alwaysKeepRunning"
    )
    let memory = MemoryStats(totalBytes: 10, usedBytes: 5, swapUsedBytes: 0, pressure: .normal)
    let data = try report.encode(scan: sample, memory: memory)
    let text = try #require(String(bytes: data, encoding: .utf8))
    #expect(!text.contains("UNSWAP_DISABLED_SECRET"))
    let payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let reportSettings = try #require(payload["settings"] as? [String: Any])
    #expect(reportSettings["autoCleanEnabled"] as? Bool == false)
}
