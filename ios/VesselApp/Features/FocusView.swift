import SwiftUI
import SwiftData

@MainActor struct FocusView: View {
    @Query(sort: \VesselContainer.sortOrder) private var containers: [VesselContainer]
    @EnvironmentObject private var nav: VesselNavigation
    @EnvironmentObject private var timer: FocusTimerEngine
    @EnvironmentObject private var sync: VesselSyncClient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected = ""
    @State private var countdown = false
    @State private var custom = false
    @State private var minutes = "25"
    @State private var mode = "solo"
    @State private var confirmReset = false

    private var choices: [VesselContainer] { containers.filter { $0.isVisible && $0.statusRaw == "active" } }
    private var sessionRow: VesselContainer? {
        guard timer.snapshot.active else { return nil }
        return containers.first { $0.isVisible && $0.id == timer.snapshot.containerId }
    }
    private var row: VesselContainer? { sessionRow ?? choices.first { $0.id == selected } ?? choices.first }
    private var validMinutes: Int? { Int(minutes).flatMap { (1...(Int.max / 60)).contains($0) ? $0 : nil } }
    private var isCountdown: Bool { sessionRow == nil ? countdown : timer.snapshot.targetDurationSec != nil }
    private var modeBinding: Binding<String> {
        Binding(get: { sessionRow == nil ? mode : timer.snapshot.involvementModeRaw }, set: {
            mode = $0
            if sessionRow != nil { timer.setInvolvement($0) }
        })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if let row {
                    Menu {
                        ForEach(choices, id: \.id) { choice in
                            Button(choice.title) { selected = choice.id }
                        }
                    } label: {
                        Label(row.title, systemImage: "cylinder").lineLimit(1)
                            .padding(.horizontal, 16).padding(.vertical, 9).background(VesselTheme.elevated, in: Capsule())
                    }.disabled(sessionRow != nil)
                    Picker("计时模式", selection: Binding(get: { isCountdown }, set: { countdown = $0 })) {
                        Text("正计时").tag(false)
                        Text("倒计时").tag(true)
                    }.pickerStyle(.segmented).disabled(sessionRow != nil)
                    if isCountdown, sessionRow == nil { presets }
                    clockFace(row)
                    VesselPills(choices: VesselLabels.modes, selection: modeBinding)
                    controls(row)
                } else if containers.contains(where: \.isVisible) {
                    ContentUnavailableView {
                        Label("暂无可计时的容器", systemImage: "timer")
                    } actions: { Button("查看容器") { nav.tab = .containers } }
                } else {
                    EmptyVessels(connected: sync.config.lastSyncAt != nil, create: { nav.sheet = .editor(nil) }, settings: { nav.sheet = .settings })
                }
            }.padding(20).frame(maxWidth: 540).frame(maxWidth: .infinity)
        }.background(VesselTheme.canvas).navigationTitle("计时")
            .confirmationDialog("重置本次计时？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("重置", role: .destructive) { timer.reset(); VesselHaptics.shared.play(.pause) }
            } message: { Text("尚未存入的时长将被清除。") }
    }

    private var presets: some View {
        VStack(spacing: 10) {
            HStack {
                ForEach([25, 45, 60], id: \.self) { value in
                    Button("\(value)m") { minutes = String(value); custom = false }
                        .buttonStyle(DuskButton(primary: !custom && validMinutes == value))
                }
                Button("自定") { custom = true }.buttonStyle(DuskButton(primary: custom))
            }
            if custom {
                    TextField("自定分钟数", text: $minutes).keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder).accessibilityLabel("自定分钟数")
            }
        }
    }

    private func clockFace(_ row: VesselContainer) -> some View {
        let accent = VesselAccent(tone: row.accentRaw)
        let session = sessionRow != nil
        return TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 12,
                                       paused: !session || !timer.snapshot.running)) { t in
            let elapsed = session ? timer.snapshot.elapsed(at: t.date) : 0
            let remaining = session ? timer.snapshot.remaining(at: t.date) : (countdown ? (validMinutes ?? 0) * 60 : nil)
            let phase = reduceMotion ? 0 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) * .pi / 4
            let scale = session && timer.snapshot.running ? 1 + sin(phase) * 0.025 : 1
            ZStack {
                Circle().fill(RadialGradient(colors: [accent.tones[2].opacity(0.38), VesselTheme.canvas],
                                             center: .center, startRadius: 3, endRadius: 158))
                Circle().stroke(AngularGradient(colors: accent.tones + [accent.tones[0]], center: .center),
                                lineWidth: 6).blur(radius: 9).opacity(0.8).scaleEffect(scale)
                Circle().stroke(AngularGradient(colors: accent.tones + [accent.tones[0]], center: .center), lineWidth: 2.5)
                Circle().inset(by: 11).stroke(VesselTheme.hairline, style: StrokeStyle(lineWidth: 3, dash: [1, 8]))
                VStack(spacing: 6) {
                    Text(session && timer.snapshot.completed(at: t.date) ? "专注时间到" : (isCountdown ? "倒计时" : "正计时"))
                        .font(.caption).tracking(2).foregroundStyle(VesselTheme.muted)
                    Text(TimerSnapshot.clock(remaining ?? elapsed))
                        .font(.system(size: 46, weight: .light, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(VesselTheme.butter).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 22)
                }
            }
        }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 300).padding(.vertical, 8)
    }

    @ViewBuilder private func controls(_ row: VesselContainer) -> some View {
        if sessionRow != nil {
            HStack {
                Button(timer.snapshot.running ? "暂停" : "继续") {
                    if timer.snapshot.running { timer.pause(); VesselHaptics.shared.play(.pause) }
                    else { timer.resume(); VesselHaptics.shared.play(.start) }
                }.buttonStyle(DuskButton(primary: true))
                Button("完成并存入") {
                    nav.finish(row, timer: timer)
                }.buttonStyle(DuskButton())
            }
            Button("重置") { confirmReset = true }.font(.subheadline).foregroundStyle(VesselTheme.muted)
        } else {
            Button {
                nav.start(row, timer: timer, target: countdown ? validMinutes.map { $0 * 60 } : nil, mode: mode)
            } label: { Label("开始专注", systemImage: "play.fill") }
                .buttonStyle(DuskButton(primary: true)).disabled(countdown && validMinutes == nil)
        }
    }
}
