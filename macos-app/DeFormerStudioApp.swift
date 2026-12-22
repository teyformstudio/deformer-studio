import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import AppKit

// MARK: - Models & Constants

struct StemInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
}

let ALL_STEMS: [StemInfo] = [
    StemInfo(id: "vocals", title: "Vocals", icon: "mic.fill"),
    StemInfo(id: "drums", title: "Drums", icon: "drum.fill"),
    StemInfo(id: "bass", title: "Bass", icon: "waveform.path.ecg"),
    StemInfo(id: "piano", title: "Piano", icon: "pianokeys"),
    StemInfo(id: "ac_guitar", title: "Acoustic Guitar", icon: "guitars"),
    StemInfo(id: "e_guitar", title: "Electric Guitar", icon: "guitars.fill"),
    StemInfo(id: "keys", title: "Keys / Synth", icon: "slider.horizontal.3"),
    StemInfo(id: "strings", title: "Strings", icon: "music.quarternote.3"),
    StemInfo(id: "wind", title: "Wind / Brass", icon: "wind"),
    StemInfo(id: "pitched_perc", title: "Pitched Perc", icon: "bell.fill"),
    StemInfo(id: "sitar", title: "Sitar", icon: "sparkles"),
    StemInfo(id: "sfx", title: "SFX", icon: "waveform")
]

struct StemPresetOption: Identifiable, Hashable {
    let id: String
    let title: String
    let stems: [String]
    let includeInstrumental: Bool
}

let STEM_PRESET_OPTIONS: [StemPresetOption] = [
    StemPresetOption(
        id: "all_plus_inst",
        title: "All 12 Stems + Instrumental",
        stems: ALL_STEMS.map(\.id),
        includeInstrumental: true
    ),
    StemPresetOption(
        id: "all_12",
        title: "All 12 Stems",
        stems: ALL_STEMS.map(\.id),
        includeInstrumental: false
    ),
    StemPresetOption(
        id: "vocals_inst",
        title: "Vocals + Instrumental (2 Stems)",
        stems: ["vocals"],
        includeInstrumental: true
    ),
    StemPresetOption(
        id: "core_band",
        title: "Core Band (Vocals, Drums, Bass, Piano, Guitars)",
        stems: ["vocals", "drums", "bass", "piano", "ac_guitar", "e_guitar"],
        includeInstrumental: false
    ),
    StemPresetOption(id: "only_vocals", title: "Vocals Only", stems: ["vocals"], includeInstrumental: false),
    StemPresetOption(id: "only_drums", title: "Drums Only", stems: ["drums"], includeInstrumental: false),
    StemPresetOption(id: "only_bass", title: "Bass Only", stems: ["bass"], includeInstrumental: false),
    StemPresetOption(id: "only_piano", title: "Piano Only", stems: ["piano"], includeInstrumental: false),
    StemPresetOption(id: "only_guitars", title: "Guitars Only (Ac + El)", stems: ["ac_guitar", "e_guitar"], includeInstrumental: false),
    StemPresetOption(id: "only_strings", title: "Strings Only", stems: ["strings"], includeInstrumental: false)
]

struct ModelOption: Identifiable, Hashable {
    let id: String
    let title: String
}

let MODEL_OPTIONS: [ModelOption] = [
    ModelOption(id: "deformer_m.pt", title: "DeFormer-M (Best Quality · 152.5M)"),
    ModelOption(id: "deformer_s.pt", title: "DeFormer-S (Fast · 46.0M)")
]

struct OverlapOption: Identifiable, Hashable {
    let id: Double
    let title: String
}

let OVERLAP_OPTIONS: [OverlapOption] = [
    OverlapOption(id: 0.25, title: "0.25 · Fast"),
    OverlapOption(id: 0.50, title: "0.50 · Standard"),
    OverlapOption(id: 0.75, title: "0.75 · High"),
    OverlapOption(id: 0.875, title: "0.875 · Ultra")
]

struct FormatOption: Identifiable, Hashable {
    let id: String
    let title: String
}

let FORMAT_OPTIONS: [FormatOption] = [
    FormatOption(id: "wav16", title: "WAV 16-bit"),
    FormatOption(id: "wav24", title: "WAV 24-bit"),
    FormatOption(id: "wav32", title: "WAV 32-bit Float"),
    FormatOption(id: "flac", title: "FLAC 16-bit"),
    FormatOption(id: "mp3", title: "MP3 320 kbps")
]

struct DeviceOption: Identifiable, Hashable {
    let id: String
    let title: String
}

let DEVICE_OPTIONS: [DeviceOption] = [
    DeviceOption(id: "auto", title: "Auto (Apple GPU)"),
    DeviceOption(id: "mps", title: "MPS (Apple GPU)"),
    DeviceOption(id: "cpu", title: "CPU")
]

struct OutputStemFile: Identifiable {
    let id = UUID()
    let stem: String
    let path: String
}

// MARK: - Process Cleanup Registry

@MainActor
final class AppLifecycleRegistry {
    static let shared = AppLifecycleRegistry()
    weak var activeProcess: Process?
    weak var activePlayer: StemAudioPlayer?

    func cleanup() {
        activePlayer?.stop()
        if let proc = activeProcess, proc.isRunning {
            proc.terminate()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        Task { @MainActor in
            AppLifecycleRegistry.shared.cleanup()
        }
    }
}

// MARK: - Audio Player Manager

@MainActor
final class StemAudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var playingPath: String? = nil
    @Published var isPlaying: Bool = false
    @Published var progress: Double = 0.0
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(path: String) {
        AppLifecycleRegistry.shared.activePlayer = self
        if playingPath == path, let p = player {
            if p.isPlaying {
                p.pause()
                isPlaying = false
                timer?.invalidate()
            } else {
                p.play()
                isPlaying = true
                startTimer()
            }
            return
        }
        stop()
        let url = URL(fileURLWithPath: path)
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.prepareToPlay()
            p.play()
            player = p
            playingPath = path
            duration = p.duration
            currentTime = 0
            progress = 0
            isPlaying = true
            startTimer()
        } catch {
            print("Audio playback error: \(error)")
        }
    }

    func seek(to fraction: Double) {
        guard let p = player, p.duration > 0 else { return }
        let clamped = max(0.0, min(1.0, fraction))
        p.currentTime = clamped * p.duration
        currentTime = p.currentTime
        progress = clamped
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        playingPath = nil
        isPlaying = false
        progress = 0.0
        currentTime = 0
        duration = 0
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let p = self.player, p.duration > 0 else { return }
                self.currentTime = p.currentTime
                self.duration = p.duration
                self.progress = p.currentTime / p.duration
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.stop()
        }
    }
}

// MARK: - Backend ViewModel

@MainActor
final class SeparatorViewModel: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var inputFileURL: URL? = nil
    @Published var outputDirURL: URL {
        didSet { defaults.set(outputDirURL.path, forKey: "deformer.outputDir") }
    }
    @Published var selectedModel: String {
        didSet { defaults.set(selectedModel, forKey: "deformer.model") }
    }
    @Published var selectedPresetId: String {
        didSet { defaults.set(selectedPresetId, forKey: "deformer.preset") }
    }
    @Published var overlap: Double {
        didSet { defaults.set(overlap, forKey: "deformer.overlap") }
    }
    @Published var outputFormat: String {
        didSet { defaults.set(outputFormat, forKey: "deformer.format") }
    }
    @Published var device: String {
        didSet { defaults.set(device, forKey: "deformer.device") }
    }

    @Published var isRunning: Bool = false
    @Published var progressPercent: Int = 0
    @Published var stageText: String = "Ready"
    @Published var elapsedText: String = ""
    @Published var etaText: String = ""
    @Published var errorMessage: String? = nil
    @Published var showTokenSheet: Bool = false
    @Published var hfTokenInput: String = ""

    @Published var hasHFToken: Bool = false
    @Published var mpsAvailable: Bool = false
    @Published var downloadedModels: [String: Bool] = [:]
    @Published var outputFiles: [OutputStemFile] = []
    @Published var lastOutputFolder: URL? = nil
    @Published var elapsedSeconds: Double? = nil

    private var currentProcess: Process? = nil
    private var separationStartDate: Date? = nil
    private var elapsedTimer: Timer? = nil

    let pythonPath: String
    let workerPath: String

    init() {
        let defaultOut = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/DeFormer Stems")
        if let savedOut = defaults.string(forKey: "deformer.outputDir"), !savedOut.isEmpty {
            self.outputDirURL = URL(fileURLWithPath: savedOut)
        } else {
            self.outputDirURL = defaultOut
        }
        self.selectedModel = defaults.string(forKey: "deformer.model") ?? "deformer_m.pt"
        self.selectedPresetId = defaults.string(forKey: "deformer.preset") ?? "all_plus_inst"
        let savedOverlap = defaults.double(forKey: "deformer.overlap")
        self.overlap = savedOverlap > 0 ? savedOverlap : 0.50
        self.outputFormat = defaults.string(forKey: "deformer.format") ?? "wav24"
        self.device = defaults.string(forKey: "deformer.device") ?? "auto"
        let bundleRes = Bundle.main.resourceURL
        let bundleParent = Bundle.main.bundleURL.deletingLastPathComponent()
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        let workerCandidates: [String?] = [
            bundleRes?.appendingPathComponent("backend/separate_worker.py").path,
            bundleParent.appendingPathComponent("backend/separate_worker.py").path,
            FileManager.default.currentDirectoryPath + "/backend/separate_worker.py"
        ]
        self.workerPath = workerCandidates.compactMap { $0 }.first(where: { FileManager.default.fileExists(atPath: $0) })
            ?? (bundleRes?.appendingPathComponent("backend/separate_worker.py").path ?? "backend/separate_worker.py")

        let pyCandidates: [String?] = [
            bundleRes?.appendingPathComponent("runtime/bin/python3").path,
            bundleRes?.appendingPathComponent("venv/bin/python3").path,
            bundleParent.appendingPathComponent(".venv/bin/python3").path,
            "\(home)/Library/Application Support/DeFormerStudio/venv/bin/python3",
            "\(home)/.pyenv/shims/python3",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3"
        ]
        self.pythonPath = pyCandidates.compactMap { $0 }.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? "/usr/bin/python3"

        refreshStatus()
        checkModelUpdatesInBackground()
    }

    func checkModelUpdatesInBackground() {
        Task.detached(priority: .background) { [pythonPath, workerPath] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: pythonPath)
            proc.arguments = [workerPath, "check-updates"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
        }
    }

    func refreshStatus() {
        Task.detached { [pythonPath, workerPath] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: pythonPath)
            proc.arguments = [workerPath, "status"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let line = String(data: data, encoding: .utf8)?.split(separator: "\n").last,
                  let jsonData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else { return }

            let hasToken = (obj["has_hf_token"] as? Bool) ?? false
            let mps = (obj["mps_available"] as? Bool) ?? false
            var dlMap: [String: Bool] = [:]
            if let models = obj["models"] as? [String: [String: Any]] {
                for (k, v) in models {
                    dlMap[k] = (v["downloaded"] as? Bool) ?? false
                }
            }
            let finalMap = dlMap
            await MainActor.run {
                self.hasHFToken = hasToken
                self.mpsAvailable = mps
                self.downloadedModels = finalMap
            }
        }
    }

    func saveHFToken() {
        let token = hfTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        Task.detached { [pythonPath, workerPath] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: pythonPath)
            proc.arguments = [workerPath, "set-token", "--token", token]
            try? proc.run()
            proc.waitUntilExit()
            await MainActor.run {
                self.hfTokenInput = ""
                self.showTokenSheet = false
                self.errorMessage = nil
                self.refreshStatus()
            }
        }
    }

    func startSeparation() {
        guard let inputURL = inputFileURL else {
            errorMessage = "Select or drop an audio file first."
            return
        }
        let preset = STEM_PRESET_OPTIONS.first(where: { $0.id == selectedPresetId }) ?? STEM_PRESET_OPTIONS[0]

        errorMessage = nil
        outputFiles = []
        elapsedSeconds = nil
        etaText = ""
        elapsedText = "00:00"
        progressPercent = 0
        isRunning = true
        separationStartDate = Date()
        startElapsedTimer()
        stageText = "Starting DeFormer engine..."

        var args = [
            workerPath, "separate",
            "--input", inputURL.path,
            "--out-dir", outputDirURL.path,
            "--model", selectedModel,
            "--stems", preset.stems.joined(separator: ","),
            "--overlap", String(overlap),
            "--device", device,
            "--format", outputFormat
        ]
        if preset.includeInstrumental {
            args.append("--include-instrumental")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pythonPath)
        proc.arguments = args

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var env = ProcessInfo.processInfo.environment
        env["PYTORCH_ENABLE_MPS_FALLBACK"] = "1"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(home)/.pyenv/shims:" + (env["PATH"] ?? "")
        proc.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        self.currentProcess = proc
        AppLifecycleRegistry.shared.activeProcess = proc

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            for rawLine in chunk.split(separator: "\n") {
                guard let jsonData = rawLine.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                      let type = obj["type"] as? String else { continue }

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch type {
                    case "stage":
                        if let msg = obj["message"] as? String {
                            self.stageText = msg
                        }
                    case "progress":
                        if let pct = obj["percent"] as? Int {
                            self.progressPercent = pct
                        }
                        if let done = obj["done"] as? Int, let total = obj["total"] as? Int {
                            self.stageText = "Processing chunk \(done) of \(total)"
                            if done >= 1, total > done, let start = self.separationStartDate {
                                let elapsed = Date().timeIntervalSince(start)
                                let avgPerChunk = elapsed / Double(done)
                                let remaining = Int(round(avgPerChunk * Double(total - done)))
                                let mins = remaining / 60
                                let secs = remaining % 60
                                self.etaText = mins > 0 ? "ETA ~\(mins)m \(secs)s" : "ETA ~\(secs)s"
                            }
                        }
                    case "done":
                        self.progressPercent = 100
                        self.etaText = ""
                        self.elapsedSeconds = obj["elapsed_seconds"] as? Double
                        if let outDir = obj["output_dir"] as? String {
                            self.lastOutputFolder = URL(fileURLWithPath: outDir)
                        }
                        if let files = obj["files"] as? [[String: String]] {
                            self.outputFiles = files.compactMap { item in
                                guard let s = item["stem"], let p = item["path"] else { return nil }
                                return OutputStemFile(stem: s, path: p)
                            }
                        }
                        let secStr = self.elapsedSeconds.map { String(format: " in %.1fs", $0) } ?? ""
                        self.stageText = "Done\(secStr) — stems saved."
                        self.refreshStatus()
                    case "error":
                        let code = obj["code"] as? String
                        let msg = (obj["message"] as? String) ?? "Unknown error"
                        self.errorMessage = msg
                        if code == "GATED_REPO" {
                            self.showTokenSheet = true
                        }
                    default:
                        break
                    }
                }
            }
        }

        proc.terminationHandler = { [weak self] p in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8) ?? ""
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.stopElapsedTimer()
                self.isRunning = false
                self.currentProcess = nil
                if p.terminationStatus != 0 && self.errorMessage == nil {
                    self.errorMessage = errText.isEmpty ? "Process exited with code \(p.terminationStatus)" : String(errText.suffix(400))
                }
            }
        }

        do {
            try proc.run()
        } catch {
            stopElapsedTimer()
            isRunning = false
            errorMessage = "Failed to launch Python: \(error.localizedDescription)"
        }
    }

    func cancelSeparation() {
        stopElapsedTimer()
        if let proc = currentProcess, proc.isRunning {
            proc.terminate()
        }
        currentProcess = nil
        isRunning = false
        progressPercent = 0
        elapsedSeconds = nil
        etaText = ""
        stageText = "Cancelled."
    }

    private func startElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.separationStartDate else { return }
                let secs = max(0, Int(Date().timeIntervalSince(start)))
                self.elapsedText = String(format: "%02d:%02d", secs / 60, secs % 60)
            }
        }
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
    }
}

// MARK: - Header Graphic Background & Micro-Animations

struct HeaderWaveBackground: View {
    var isActive: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let speed = isActive ? 1.8 : 0.55
            let ampBoost = isActive ? 1.35 : 1.0

            ZStack {
                // Deep obsidian gradient base
                LinearGradient(
                    colors: [
                        Color(red: 0.032, green: 0.044, blue: 0.078),
                        Color(red: 0.042, green: 0.068, blue: 0.118),
                        Color(red: 0.036, green: 0.042, blue: 0.082)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height

                    // Subtle slow-breathing ambient light
                    let gx = w * (0.48 + 0.18 * sin(time * 0.28))
                    let gy = h * (0.55 + 0.15 * cos(time * 0.22))
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: gx - 240, y: gy - 90, width: 480, height: 180)),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color.cyan.opacity(isActive ? 0.18 : 0.10),
                                Color(red: 0.22, green: 0.36, blue: 0.92).opacity(0.05),
                                Color.clear
                            ]),
                            center: CGPoint(x: gx, y: gy),
                            startRadius: 8,
                            endRadius: 240
                        )
                    )

                    // 4 ultra-clean, silk-smooth harmonic curves (minimalist Apple Pro style)
                    let configs: [(yFrac: Double, freq: Double, amp: Double, dir: Double, width: Double, opacity: Double)] = [
                        (0.62, 1.6, 11.0,  1.0, 1.5, 0.34),
                        (0.56, 2.1,  8.5, -0.7, 1.0, 0.20),
                        (0.48, 1.3, 13.0,  0.5, 0.85, 0.14),
                        (0.68, 2.5,  6.5, -1.1, 0.75, 0.12)
                    ]

                    let steps = 80
                    for (idx, cfg) in configs.enumerated() {
                        var strokePath = Path()
                        var fillPath = Path()
                        let baseY = h * cfg.yFrac

                        for i in 0...steps {
                            let nx = Double(i) / Double(steps)
                            let x = w * nx
                            let env = sin(nx * .pi)
                            let phase = time * speed * cfg.dir + Double(idx) * 1.25
                            let y = baseY + sin(nx * .pi * cfg.freq + phase) * cfg.amp * ampBoost * env
                            if i == 0 {
                                strokePath.move(to: CGPoint(x: x, y: y))
                                if idx == 0 {
                                    fillPath.move(to: CGPoint(x: x, y: h))
                                    fillPath.addLine(to: CGPoint(x: x, y: y))
                                }
                            } else {
                                strokePath.addLine(to: CGPoint(x: x, y: y))
                                if idx == 0 { fillPath.addLine(to: CGPoint(x: x, y: y)) }
                            }
                        }

                        if idx == 0 {
                            fillPath.addLine(to: CGPoint(x: w, y: h))
                            fillPath.closeSubpath()
                            ctx.fill(
                                fillPath,
                                with: .linearGradient(
                                    Gradient(colors: [
                                        Color.cyan.opacity(isActive ? 0.10 : 0.055),
                                        Color.clear
                                    ]),
                                    startPoint: CGPoint(x: 0, y: h * 0.35),
                                    endPoint: CGPoint(x: 0, y: h)
                                )
                            )
                        }

                        ctx.stroke(
                            strokePath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color.cyan.opacity(0.0),
                                    Color.cyan.opacity(cfg.opacity * (isActive ? 1.25 : 1.0)),
                                    Color(red: 0.42, green: 0.56, blue: 1.0).opacity(cfg.opacity * (isActive ? 1.25 : 1.0)),
                                    Color.indigo.opacity(0.0)
                                ]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: w, y: 0)
                            ),
                            lineWidth: cfg.width
                        )
                    }
                }
            }
        }
    }
}

struct DeFormer3DLogo: View {
    var isActive: Bool

    private func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3.0 - 2.0 * t)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let period = isActive ? 3.0 : 5.4
            let u = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period

            // Phase timing:
            // 0.00..0.34: draw "D" along stroke route
            // 0.34..0.44: place 4-point star in center
            // 0.44..0.64: hold complete static logo
            // 0.64..0.72: remove star first (reverse order)
            // 0.72..0.94: undraw "D" back along route
            // 0.94..1.00: brief pause before next loop
            let letterProgress: Double = {
                if u < 0.34 {
                    return smoothstep(0.00, 0.34, u)
                } else if u < 0.72 {
                    return 1.0
                } else if u < 0.94 {
                    return 1.0 - smoothstep(0.72, 0.94, u)
                } else {
                    return 0.0
                }
            }()

            let starProgress: Double = {
                if u < 0.34 {
                    return 0.0
                } else if u < 0.44 {
                    return smoothstep(0.34, 0.44, u)
                } else if u < 0.64 {
                    return 1.0
                } else if u < 0.72 {
                    return 1.0 - smoothstep(0.64, 0.72, u)
                } else {
                    return 0.0
                }
            }()

            ZStack {
                // Solid opaque obsidian tile so header background never bleeds through
                RoundedRectangle(cornerRadius: 12)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.055, green: 0.075, blue: 0.130),
                                Color(red: 0.022, green: 0.032, blue: 0.062)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.cyan.opacity(0.60),
                                        Color.blue.opacity(0.32),
                                        Color.cyan.opacity(0.50)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.15
                            )
                    )
                    .shadow(color: Color.black.opacity(0.50), radius: 5, x: 0, y: 2)

                // Static vector stroke-write animation of "D" + center 4-point star
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                        CGPoint(x: x * w, y: y * h)
                    }

                    // Continuous handwritten route of stylized sculptural "D":
                    // 1) Top-left -> down curved spine -> bottom-left
                    // 2) Bottom-left -> sweeping lower curve -> right apex
                    // 3) Right apex -> sweeping upper curve -> back to top-left
                    var dPath = Path()
                    dPath.move(to: pt(0.26, 0.20))
                    dPath.addCurve(to: pt(0.26, 0.80), control1: pt(0.22, 0.40), control2: pt(0.22, 0.60))
                    dPath.addCurve(to: pt(0.84, 0.50), control1: pt(0.50, 0.86), control2: pt(0.76, 0.74))
                    dPath.addCurve(to: pt(0.26, 0.20), control1: pt(0.76, 0.26), control2: pt(0.50, 0.14))

                    if letterProgress > 0.002 {
                        let trimmed = dPath.trimmedPath(from: 0, to: CGFloat(letterProgress))

                        // Subtle outer glow
                        ctx.stroke(
                            trimmed,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color(red: 0.48, green: 0.30, blue: 1.0).opacity(0.35),
                                    Color.cyan.opacity(0.45)
                                ]),
                                startPoint: pt(0.20, 0.85),
                                endPoint: pt(0.85, 0.15)
                            ),
                            style: StrokeStyle(lineWidth: 6.2, lineCap: .round, lineJoin: .round)
                        )

                        // Crisp main gradient stroke
                        ctx.stroke(
                            trimmed,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color(red: 0.56, green: 0.96, blue: 1.0),
                                    Color(red: 0.04, green: 0.84, blue: 0.99),
                                    Color(red: 0.18, green: 0.48, blue: 1.0),
                                    Color(red: 0.52, green: 0.30, blue: 1.0)
                                ]),
                                startPoint: pt(0.24, 0.18),
                                endPoint: pt(0.80, 0.82)
                            ),
                            style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // 4-point acoustic star placed cleanly in the center after "D" finishes
                    if starProgress > 0.002 {
                        let cx: CGFloat = 0.49
                        let cy: CGFloat = 0.50
                        let r = CGFloat(0.165 * starProgress)
                        var star = Path()
                        star.move(to: pt(cx, cy - r))
                        star.addQuadCurve(to: pt(cx + r, cy), control: pt(cx + r * 0.15, cy - r * 0.15))
                        star.addQuadCurve(to: pt(cx, cy + r), control: pt(cx + r * 0.15, cy + r * 0.15))
                        star.addQuadCurve(to: pt(cx - r, cy), control: pt(cx - r * 0.15, cy + r * 0.15))
                        star.addQuadCurve(to: pt(cx, cy - r), control: pt(cx - r * 0.15, cy - r * 0.15))
                        star.closeSubpath()

                        ctx.fill(
                            star,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color.white.opacity(starProgress),
                                    Color.cyan.opacity(starProgress)
                                ]),
                                startPoint: pt(cx - r, cy - r),
                                endPoint: pt(cx + r, cy + r)
                            )
                        )
                    }
                }
                .frame(width: 44, height: 44)
            }
            .frame(width: 52, height: 52)
        }
    }
}

struct MiniEqualizerBars: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    let h = 4.0 + 9.0 * (0.5 + 0.5 * sin(t * 9.0 + Double(i) * 1.4))
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.cyan)
                        .frame(width: 2.5, height: h)
                }
            }
            .frame(height: 14)
        }
    }
}

// MARK: - Full-Width Native macOS Dropdown

struct FullWidthPopUpButton: NSViewRepresentable {
    let items: [String]
    let selectedIndex: Int
    let onSelect: (Int) -> Void

    func makeNSView(context: Context) -> NSPopUpButton {
        let btn = NSPopUpButton(frame: .zero, pullsDown: false)
        btn.isBordered = false
        btn.bezelStyle = .regularSquare
        btn.title = ""
        btn.alphaValue = 0.001 // Transparent hit-target covering 100% of the field
        btn.target = context.coordinator
        btn.action = #selector(Coordinator.changed(_:))
        btn.setContentHuggingPriority(.defaultLow, for: .horizontal)
        btn.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return btn
    }

    func updateNSView(_ nsView: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = onSelect
        nsView.removeAllItems()
        nsView.addItems(withTitles: items)
        if selectedIndex >= 0 && selectedIndex < items.count {
            nsView.selectItem(at: selectedIndex)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    final class Coordinator: NSObject {
        var onSelect: (Int) -> Void
        init(onSelect: @escaping (Int) -> Void) {
            self.onSelect = onSelect
        }
        @objc func changed(_ sender: NSPopUpButton) {
            let idx = sender.indexOfSelectedItem
            if idx >= 0 {
                onSelect(idx)
            }
        }
    }
}

// MARK: - Main UI

struct ContentView: View {
    @StateObject private var vm = SeparatorViewModel()
    @StateObject private var player = StemAudioPlayer()
    @State private var isDropTargeted = false

    private let appBg = Color(red: 0.065, green: 0.075, blue: 0.10)
    private let cardBg = Color.white.opacity(0.045)

    var body: some View {
        ZStack {
            appBg.ignoresSafeArea()

            VStack(spacing: 16) {
                headerBanner

                VStack(spacing: 15) {
                    dropZoneCard
                    outputPathRow
                    settingsPanel
                    actionBar
                    progressPanel
                    if !vm.outputFiles.isEmpty {
                        auditionPanel
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    developerFooter
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
            .animation(.easeInOut(duration: 0.25), value: vm.outputFiles.isEmpty)
        }
        .frame(width: 680)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $vm.showTokenSheet) {
            hfTokenSheet
        }
    }

    // 1. Stylized Header Banner
    private var headerBanner: some View {
        ZStack {
            HeaderWaveBackground(isActive: vm.isRunning)

            HStack(alignment: .center) {
                HStack(spacing: 12) {
                    DeFormer3DLogo(isActive: vm.isRunning)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("DeFormer Studio")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundStyle(
                                    LinearGradient(colors: [.white, Color(red: 0.72, green: 0.94, blue: 1.0)], startPoint: .leading, endPoint: .trailing)
                                )
                            Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.5))
                        }
                        HStack(spacing: 7) {
                            Text("12-STEM")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.cyan.opacity(0.22))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.cyan.opacity(0.5), lineWidth: 1))
                                .foregroundColor(.cyan)
                                .cornerRadius(4)
                            Text("Meta Research")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.58))
                        }
                    }
                }

                Spacer()

                Button {
                    vm.showTokenSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.hasHFToken ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(vm.hasHFToken ? "HF Connected" : "HF Access")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.white.opacity(0.9))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.045, green: 0.065, blue: 0.105).opacity(0.92))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.16), lineWidth: 1))
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
        }
        .frame(height: 82)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.cyan.opacity(0.2)),
            alignment: .bottom
        )
    }

    // 2. Taller Drop Zone with folder icon button & blue accepted state
    private var dropZoneCard: some View {
        let hasFile = vm.inputFileURL != nil
        return ZStack {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isDropTargeted ? Color.cyan : (hasFile ? Color.cyan.opacity(0.72) : Color.cyan.opacity(0.28)),
                    style: StrokeStyle(lineWidth: (isDropTargeted || hasFile) ? 1.8 : 1.5, dash: hasFile ? [] : [7, 5])
                )
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(
                            isDropTargeted
                                ? Color.cyan.opacity(0.20)
                                : (hasFile
                                    ? Color(red: 0.06, green: 0.20, blue: 0.28).opacity(0.85)
                                    : cardBg)
                        )
                )
                .animation(.easeInOut(duration: 0.25), value: hasFile)
                .animation(.easeInOut(duration: 0.15), value: isDropTargeted)

            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill((hasFile ? Color.cyan : Color.cyan).opacity(hasFile ? 0.25 : 0.14))
                        .frame(width: 48, height: 48)
                    Image(systemName: hasFile ? "music.note.list" : "arrow.down.doc.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.cyan)
                }

                VStack(alignment: .leading, spacing: 3) {
                    if let url = vm.inputFileURL {
                        Text(url.lastPathComponent)
                            .font(.headline)
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(url.deletingLastPathComponent().path)
                            .font(.caption)
                            .foregroundColor(Color(red: 0.65, green: 0.92, blue: 1.0))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("Drop an audio or video track here")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text("Supports WAV, FLAC, MP3, M4A, AIFF, MP4")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.5))
                    }
                }

                Spacer()

                Button {
                    pickInputFile()
                } label: {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.cyan)
                        .frame(width: 38, height: 38)
                        .background(Color.white.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.cyan.opacity(0.35), lineWidth: 1))
                        .cornerRadius(9)
                }
                .buttonStyle(.plain)
                .help("Choose audio or video file")
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 102)
        .scaleEffect(isDropTargeted ? 1.01 : 1.0)
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    Task { @MainActor in
                        withAnimation(.easeInOut(duration: 0.25)) {
                            vm.inputFileURL = url
                            vm.errorMessage = nil
                        }
                    }
                }
            }
            return true
        }
    }

    // 3. Standard-height Output Path Row with open folder icon
    private var outputPathRow: some View {
        HStack(spacing: 8) {
            Text("Output Folder")
                .font(.caption.weight(.medium))
                .foregroundColor(.white.opacity(0.65))
                .frame(width: 90, alignment: .leading)

            HStack {
                Text(vm.outputDirURL.path)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(cardBg)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .cornerRadius(8)

            Button {
                pickOutputFolder()
            } label: {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 15))
                    .foregroundColor(.cyan)
                    .frame(width: 34, height: 32)
                    .background(cardBg)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .help("Choose output folder")
        }
    }

    // 4. Compact Settings Panel (aligned 2-col + 3-col grid with full-width Menu dropdowns)
    private var settingsPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Model")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white.opacity(0.75))
                        Spacer()
                        let isReady = vm.downloadedModels[vm.selectedModel] ?? false
                        HStack(spacing: 4) {
                            Circle()
                                .fill(isReady ? Color.green : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(isReady ? "Ready" : "Auto-DL")
                                .font(.caption2)
                                .foregroundColor(isReady ? .green : .orange)
                        }
                    }
                    nativeDropdown(
                        items: MODEL_OPTIONS.map(\.title),
                        selectedIndex: MODEL_OPTIONS.firstIndex(where: { $0.id == vm.selectedModel }) ?? 0
                    ) { idx in
                        vm.selectedModel = MODEL_OPTIONS[idx].id
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Stems")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.75))
                    nativeDropdown(
                        items: STEM_PRESET_OPTIONS.map(\.title),
                        selectedIndex: STEM_PRESET_OPTIONS.firstIndex(where: { $0.id == vm.selectedPresetId }) ?? 0
                    ) { idx in
                        vm.selectedPresetId = STEM_PRESET_OPTIONS[idx].id
                    }
                }
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Quality (Overlap)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.75))
                    nativeDropdown(
                        items: OVERLAP_OPTIONS.map(\.title),
                        selectedIndex: OVERLAP_OPTIONS.firstIndex(where: { $0.id == vm.overlap }) ?? 1
                    ) { idx in
                        vm.overlap = OVERLAP_OPTIONS[idx].id
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Format")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.75))
                    nativeDropdown(
                        items: FORMAT_OPTIONS.map(\.title),
                        selectedIndex: FORMAT_OPTIONS.firstIndex(where: { $0.id == vm.outputFormat }) ?? 0
                    ) { idx in
                        vm.outputFormat = FORMAT_OPTIONS[idx].id
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Device")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.75))
                    nativeDropdown(
                        items: DEVICE_OPTIONS.map(\.title),
                        selectedIndex: DEVICE_OPTIONS.firstIndex(where: { $0.id == vm.device }) ?? 0
                    ) { idx in
                        vm.device = DEVICE_OPTIONS[idx].id
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.42))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cyan.opacity(0.18), lineWidth: 1))
        .cornerRadius(10)
    }

    private func nativeDropdown(items: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void) -> some View {
        let currentTitle = (selectedIndex >= 0 && selectedIndex < items.count) ? items[selectedIndex] : ""
        return ZStack {
            HStack {
                Text(currentTitle)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.55))
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32)
            .background(Color(red: 0.08, green: 0.10, blue: 0.135))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.14), lineWidth: 1))
            .cornerRadius(7)
            .allowsHitTesting(false)

            FullWidthPopUpButton(items: items, selectedIndex: selectedIndex, onSelect: onSelect)
                .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32)
        }
    }

    // 5. Action Bar (clear disabled vs active gradient button)
    private var actionBar: some View {
        let canRun = vm.inputFileURL != nil && !vm.isRunning
        return HStack(spacing: 10) {
            Button {
                vm.startSeparation()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: vm.isRunning ? "waveform" : "waveform.and.magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                    Text(vm.isRunning ? "Separating... \(vm.progressPercent)%" : "Separate Track")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundColor(canRun ? .white : .white.opacity(0.42))
                .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
                .background(
                    Group {
                        if canRun {
                            LinearGradient(
                                colors: [Color(red: 0.04, green: 0.72, blue: 0.84), Color(red: 0.14, green: 0.48, blue: 0.94)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        } else if vm.isRunning {
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.28), Color.blue.opacity(0.28)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        } else {
                            Color.white.opacity(0.06)
                        }
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(canRun ? Color.cyan.opacity(0.8) : Color.white.opacity(0.10), lineWidth: 1)
                )
                .cornerRadius(10)
                .shadow(color: canRun ? Color.cyan.opacity(0.25) : .clear, radius: 8, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .disabled(!canRun)
            .animation(.easeInOut(duration: 0.2), value: canRun)

            if vm.isRunning {
                Button {
                    vm.cancelSeparation()
                } label: {
                    Text("Stop")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.red.opacity(0.95))
                        .frame(width: 78, height: 40)
                        .background(Color.red.opacity(0.14))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.45), lineWidth: 1))
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // 6. Dedicated Progress & Status Bar with custom sleek capsule bar
    private var progressPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(vm.stageText)
                    .font(.caption.weight(.medium))
                    .foregroundColor(vm.errorMessage != nil ? .orange : .white.opacity(0.9))
                    .lineLimit(1)
                Spacer()
                if vm.isRunning {
                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.caption2)
                            Text(vm.elapsedText)
                                .font(.caption2.monospacedDigit().weight(.semibold))
                        }
                        .foregroundColor(.white.opacity(0.8))

                        if !vm.etaText.isEmpty {
                            Text("· \(vm.etaText)")
                                .font(.caption2)
                                .foregroundColor(.cyan.opacity(0.9))
                        }
                    }
                } else if let sec = vm.elapsedSeconds {
                    let s = Int(round(sec))
                    Text(String(format: "Time: %02d:%02d", s / 60, s % 60))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundColor(.green)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                    if vm.progressPercent > 0 {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.cyan, Color(red: 0.24, green: 0.56, blue: 0.98)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(6, geo.size.width * CGFloat(vm.progressPercent) / 100.0))
                            .animation(.easeOut(duration: 0.25), value: vm.progressPercent)
                    }
                }
            }
            .frame(height: 6)

            if let err = vm.errorMessage {
                Text(err)
                    .font(.caption2)
                    .foregroundColor(.red.opacity(0.95))
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(cardBg)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .cornerRadius(10)
    }

    // 7. Bottom Audition Player Panel (shown only when stems are ready)
    private var auditionPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Stems & Preview")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                if let folder = vm.lastOutputFolder {
                    Button {
                        NSWorkspace.shared.open(folder)
                    } label: {
                        Label("Open Folder", systemImage: "folder.fill")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(vm.outputFiles) { item in
                    stemRow(item)
                }
            }
        }
        .padding(.top, 2)
    }

    private func stemRow(_ item: OutputStemFile) -> some View {
        let isCurrent = player.playingPath == item.path
        let isPlaying = isCurrent && player.isPlaying
        let meta = ALL_STEMS.first(where: { $0.id == item.stem })

        return HStack(spacing: 8) {
            Button {
                player.toggle(path: item.path)
            } label: {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundColor(isPlaying ? .cyan : .white.opacity(0.85))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(meta?.title ?? item.stem.capitalized)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if isPlaying {
                        MiniEqualizerBars()
                    }
                    Spacer(minLength: 0)
                    if isCurrent && player.duration > 0 {
                        let cur = Int(player.currentTime)
                        let dur = Int(player.duration)
                        Text(String(format: "%d:%02d/%d:%02d", cur / 60, cur % 60, dur / 60, dur % 60))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundColor(.cyan.opacity(0.85))
                    }
                }
                if isCurrent {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.14))
                                .frame(height: 5)
                            Capsule()
                                .fill(
                                    LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing)
                                )
                                .frame(width: max(4, geo.size.width * CGFloat(player.progress)), height: 5)
                        }
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let frac = Double(value.location.x / max(1, geo.size.width))
                                    player.seek(to: frac)
                                }
                        )
                    }
                    .frame(height: 12)
                }
            }

            Spacer(minLength: 0)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
            } label: {
                Image(systemName: "magnifyingglass.circle")
                    .font(.body)
                    .foregroundColor(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .help("Reveal in Finder")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isCurrent ? Color.cyan.opacity(0.14) : cardBg)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isCurrent ? Color.cyan.opacity(0.6) : Color.clear, lineWidth: 1))
        .cornerRadius(8)
    }

    // 8. Developer Footer (Teyform Studio)
    private var developerFooter: some View {
        HStack {
            Spacer()
            HStack(spacing: 4) {
                Text("© 2027 · Built by")
                    .foregroundColor(.white.opacity(0.38))
                Button {
                    if let url = URL(string: "https://teyform.studio") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text("Teyform Studio")
                        .fontWeight(.medium)
                        .foregroundColor(.cyan.opacity(0.78))
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside {
                        NSCursor.pointingHand.set()
                    } else {
                        NSCursor.arrow.set()
                    }
                }
                .help("Open teyform.studio")
            }
            .font(.caption2)
            Spacer()
        }
        .padding(.top, 2)
    }

    private var hfTokenSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hugging Face Model Access")
                .font(.headline)
            Text("facebook/DeFormer is released under the CC-BY-NC 4.0 license.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack {
                Button("Open facebook/DeFormer") {
                    if let url = URL(string: "https://huggingface.co/facebook/DeFormer") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("HF Access Tokens") {
                    if let url = URL(string: "https://huggingface.co/settings/tokens") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            SecureField("hf_...", text: $vm.hfTokenInput)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("Close") { vm.showTokenSheet = false }
                Button("Save Token") { vm.saveHFToken() }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.hfTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func pickInputFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio, .movie]
        if panel.runModal() == .OK, let url = panel.url {
            vm.inputFileURL = url
            vm.errorMessage = nil
        }
    }

    private func pickOutputFolder() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            vm.outputDirURL = url
        }
    }
}

@main
struct DeFormerStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.titleBar)
    }
}
