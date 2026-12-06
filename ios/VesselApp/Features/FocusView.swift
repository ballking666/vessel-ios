import SwiftUI
import SwiftData

@MainActor struct FocusView: View {
    @Query(sort: \VesselStage.sortOrder) private var stages: [VesselStage]
    @Query(sort: \VesselContainer.sortOrder) private var containers: [VesselContainer]
    @Query private var deposits: [VesselDeposit]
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
    @State private var showingPicker = false

    private var orderedChoices: [VesselContainer] {
        VesselContainer.orderedForSelection(containers: containers, stages: stages)
            .filter { $0.statusRaw == "active" }
    }

    private var sessionRow: VesselContainer? {
        guard timer.snapshot.active else { return nil }
        return containers.first { $0.isVisible && $0.id == timer.snapshot.containerId }
    }

    private var row: VesselContainer? {
        sessionRow ?? orderedChoices.first { $0.id == selected } ?? orderedChoices.first
    }

    private var activeAccent: VesselAccent {
        VesselAccent(tone: row?.accentRaw ?? "cyan")
    }

    private var validMinutes: Int? {
        Int(minutes).flatMap { (1...(Int.max / 60)).contains($0) ? $0 : nil }
    }

    private var isCountdown: Bool {
        sessionRow == nil ? countdown : timer.snapshot.targetDurationSec != nil
    }

    private var modeBinding: Binding<String> {
        Binding(
            get: { sessionRow == nil ? mode : timer.snapshot.involvementModeRaw },
            set: {
                mode = $0
                if sessionRow != nil { timer.setInvolvement($0) }
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                headerBar

                if let row {
                    containerSelector(row)

                    DuskSegmentedControl(
                        options: [(false, "正计时"), (true, "番茄倒计时")],
                        selection: Binding(get: { isCountdown }, set: { countdown = $0 }),
                        disabled: sessionRow != nil
                    )

                    if isCountdown, sessionRow == nil {
                        countdownPresets
                    }

                    zenClockDial(row)

                    controlDeck(row)
                } else if containers.contains(where: \.isVisible) {
                    VStack(spacing: 14) {
                        Image(systemName: "timer")
                            .font(.largeTitle)
                            .foregroundStyle(VesselTheme.mint)
                        Text("暂无进行中的容器")
                            .font(.headline)
                            .foregroundStyle(VesselTheme.butter)
                        Button("查看容器") { nav.tab = .containers }
                            .buttonStyle(DuskButton(primary: true))
                    }
                    .frame(maxWidth: .infinity)
                    .vesselCard()
                } else {
                    EmptyVessels(
                        connected: sync.config.lastSyncAt != nil,
                        create: { nav.sheet = .editor(nil) },
                        settings: { nav.sheet = .settings }
                    )
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 30)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
        }
        .background(DuskBackdrop(accentTint: activeAccent.primary))
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingPicker) {
            FocusContainerPickerSheet(
                stages: stages.filter { $0.deletedAt == nil },
                containers: orderedChoices,
                deposits: deposits,
                selectedId: row?.id ?? ""
            ) { picked in
                selected = picked.id
                showingPicker = false
                VesselHaptics.shared.play(.tab)
            }
            .preferredColorScheme(.dark)
        }
        .confirmationDialog("重置本次计时？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("重置", role: .destructive) {
                timer.reset()
                VesselHaptics.shared.play(.pause)
            }
        } message: {
            Text("尚未存入的时长将被清除。")
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("FOCUS")
                    .font(.caption2.monospaced().bold())
                    .tracking(2.2)
                    .foregroundStyle(activeAccent.primary)
                Text("专注计时")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundStyle(VesselTheme.butter)
            }
            Spacer()
            SyncIndicator()
        }
    }

    private func containerSelector(_ row: VesselContainer) -> some View {
        let stats = VesselStats(containers: [row], deposits: deposits)
        let accent = VesselAccent(tone: row.accentRaw)
        return Button {
            guard sessionRow == nil else { return }
            showingPicker = true
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(accent.primary)
                    .frame(width: 10, height: 10)
                    .shadow(color: accent.primary.opacity(0.75), radius: 5)

                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(VesselTheme.ink)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(row.code ?? VesselLabels.name(row.categoryRaw))
                            .font(.caption2.monospaced())
                        Text("·")
                        Text("已有 \(VesselStats.duration(stats.effectiveMinutes))")
                            .font(.caption2.monospacedDigit())
                        if let budget = row.softBudgetMinutes, budget > 0 {
                            Text("/ \(VesselStats.duration(budget))")
                                .font(.caption2.monospacedDigit())
                        }
                    }
                    .foregroundStyle(VesselTheme.muted)
                }

                Spacer()

                if sessionRow == nil {
                    HStack(spacing: 3) {
                        Text("切换")
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .foregroundStyle(accent.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(accent.primary.opacity(0.14), in: Capsule())
                } else {
                    Text("锁定中")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(VesselTheme.mint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(VesselTheme.mint.opacity(0.14), in: Capsule())
                }
            }
            .vesselCard(accent: accent.primary, padding: 14)
        }
        .buttonStyle(.plain)
        .disabled(sessionRow != nil)
    }

    private var countdownPresets: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach([25, 45, 60], id: \.self) { value in
                    let active = !custom && validMinutes == value
                    Button("\(value) 分钟") {
                        minutes = String(value)
                        custom = false
                        VesselHaptics.shared.play(.tab)
                    }
                    .buttonStyle(DuskButton(primary: active, accent: activeAccent.primary, fullWidth: true))
                }
                Button("自定") {
                    custom = true
                    VesselHaptics.shared.play(.tab)
                }
                .buttonStyle(DuskButton(primary: custom, accent: activeAccent.primary, fullWidth: true))
            }

            if custom {
                HStack {
                    Text("倒计时分钟")
                        .font(.subheadline)
                        .foregroundStyle(VesselTheme.muted)
                    Spacer()
                    TextField("25", text: $minutes)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(VesselTheme.butter)
                        .frame(width: 90)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(VesselTheme.glassDark, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(VesselTheme.hairline))
                        .accessibilityLabel("自定分钟数")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(VesselTheme.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(VesselTheme.hairlineSoft))
            }
        }
    }

    private func zenClockDial(_ row: VesselContainer) -> some View {
        let accent = VesselAccent(tone: row.accentRaw)
        let session = sessionRow != nil
        return TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 12,
                                       paused: !session || !timer.snapshot.running)) { t in
            let elapsed = session ? timer.snapshot.elapsed(at: t.date) : 0
            let remaining = session ? timer.snapshot.remaining(at: t.date) : (countdown ? (validMinutes ?? 0) * 60 : nil)
            let phase = reduceMotion ? 0 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) * .pi / 4
            let pulse = session && timer.snapshot.running ? 1 + sin(phase) * 0.022 : 1
            let progress: Double = {
                if let target = timer.snapshot.targetDurationSec, session, target > 0 {
                    return min(1, max(0, Double(elapsed) / Double(target)))
                }
                if session {
                    return Double(elapsed % 3600) / 3600.0
                }
                return 0
            }()

            ZStack {
                // Soft ambient dusk aura behind dial
                Circle()
                    .fill(RadialGradient(colors: [accent.tones[1].opacity(0.28), accent.tones[2].opacity(0.14), .clear],
                                         center: .center, startRadius: 12, endRadius: 162))
                    .scaleEffect(pulse)

                // Dark architectural dial face
                Circle()
                    .fill(RadialGradient(colors: [VesselTheme.cardTop, VesselTheme.glassDark],
                                         center: .center, startRadius: 8, endRadius: 132))
                    .padding(14)

                // Precision tick ring
                Circle()
                    .inset(by: 24)
                    .stroke(VesselTheme.hairline, style: StrokeStyle(lineWidth: 2.5, dash: [1.5, 9]))

                // Base ring track
                Circle()
                    .inset(by: 14)
                    .stroke(VesselTheme.elevated, lineWidth: 5)

                // Active luminous progress sweep
                Circle()
                    .inset(by: 14)
                    .trim(from: 0, to: session ? max(0.02, progress) : 1)
                    .stroke(
                        AngularGradient(colors: [accent.tones[2], accent.tones[1], accent.tones[0], accent.tones[1]],
                                        center: .center),
                        style: StrokeStyle(lineWidth: session ? 5.5 : 2.2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: accent.primary.opacity(session ? 0.55 : 0.25), radius: 10)

                VStack(spacing: 8) {
                    Text(session && timer.snapshot.completed(at: t.date) ? "专注时间到" : (isCountdown ? "倒计时" : "正计时"))
                        .font(.caption.weight(.semibold))
                        .tracking(2.5)
                        .foregroundStyle(session && timer.snapshot.running ? accent.primary : VesselTheme.muted)

                    Text(TimerSnapshot.clock(remaining ?? elapsed))
                        .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(VesselTheme.butter)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 26)

                    Text(VesselLabels.name(modeBinding.wrappedValue))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(VesselTheme.ink.opacity(0.75))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(VesselTheme.elevated.opacity(0.85), in: Capsule())
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 292)
        .padding(.vertical, 2)
    }

    private func controlDeck(_ row: VesselContainer) -> some View {
        let accent = VesselAccent(tone: row.accentRaw)
        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("参与方式")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(VesselTheme.muted)
                VesselPills(choices: VesselLabels.modes, selection: modeBinding)
            }

            if sessionRow != nil {
                HStack(spacing: 10) {
                    Button {
                        if timer.snapshot.running {
                            timer.pause()
                            VesselHaptics.shared.play(.pause)
                        } else {
                            timer.resume()
                            VesselHaptics.shared.play(.start)
                        }
                    } label: {
                        Label(timer.snapshot.running ? "暂停" : "继续",
                              systemImage: timer.snapshot.running ? "pause.fill" : "play.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(DuskButton(primary: true, accent: accent.primary, fullWidth: true))

                    Button {
                        nav.finish(row, timer: timer)
                    } label: {
                        Label("完成存入", systemImage: "checkmark")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(DuskButton(primary: false, fullWidth: true))
                }

                Button("重置本次计时") { confirmReset = true }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(VesselTheme.muted)
                    .padding(.top, 2)
            } else {
                Button {
                    nav.start(row, timer: timer, target: countdown ? validMinutes.map { $0 * 60 } : nil, mode: mode)
                } label: {
                    Label("开始专注", systemImage: "play.fill")
                        .font(.headline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(DuskButton(primary: true, accent: VesselTheme.butter, fullWidth: true))
                .disabled(countdown && validMinutes == nil)
            }
        }
        .vesselCard(padding: 16)
    }
}

/// Clean stage-grouped container picker sheet replacing chaotic raw dropdown menu.
@MainActor private struct FocusContainerPickerSheet: View {
    let stages: [VesselStage]
    let containers: [VesselContainer]
    let deposits: [VesselDeposit]
    let selectedId: String
    let onSelect: (VesselContainer) -> Void
    @Environment(\.dismiss) private var dismiss

    private struct GroupSection: Identifiable {
        let id: String
        let title: String
        let rows: [VesselContainer]
    }

    private var sections: [GroupSection] {
        let activeStage = stages.first { $0.id != "long-term" && $0.statusRaw == "active" }
            ?? stages.first { $0.id != "long-term" }
        var result: [GroupSection] = []
        var used = Set<String>()

        if let activeStage {
            let activeRows = containers.filter { $0.stageId == activeStage.id }
            if !activeRows.isEmpty {
                result.append(GroupSection(id: "active-\(activeStage.id)",
                                           title: "当前阶段 · \(activeStage.title)",
                                           rows: activeRows))
                activeRows.forEach { used.insert($0.id) }
            }
        }

        let pinned = containers.filter { !used.contains($0.id) && $0.stageId == "long-term" && $0.pinnedOnNow }
        if !pinned.isEmpty {
            result.append(GroupSection(id: "pinned", title: "长期置顶", rows: pinned))
            pinned.forEach { used.insert($0.id) }
        }

        for stage in stages where stage.id != activeStage?.id {
            let rows = containers.filter { !used.contains($0.id) && $0.stageId == stage.id }
            if !rows.isEmpty {
                result.append(GroupSection(id: stage.id, title: "\(stage.code) · \(stage.title)", rows: rows))
                rows.forEach { used.insert($0.id) }
            }
        }

        let leftover = containers.filter { !used.contains($0.id) }
        if !leftover.isEmpty {
            result.append(GroupSection(id: "other", title: "其他容器", rows: leftover))
        }
        return result
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(section.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(VesselTheme.flamingo)
                                .padding(.horizontal, 4)

                            VStack(spacing: 8) {
                                ForEach(section.rows, id: \.id) { item in
                                    pickerRow(item)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(DuskBackdrop())
            .navigationTitle("选择专注容器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func pickerRow(_ item: VesselContainer) -> some View {
        let accent = VesselAccent(tone: item.accentRaw)
        let stats = VesselStats(containers: [item], deposits: deposits)
        let isSelected = item.id == selectedId
        return Button {
            onSelect(item)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(accent.primary)
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? VesselTheme.butter : VesselTheme.ink)
                        .lineLimit(1)
                    Text("\(item.code ?? VesselLabels.name(item.categoryRaw)) · 已有 \(VesselStats.duration(stats.effectiveMinutes))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(VesselTheme.muted)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(VesselTheme.mint)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(isSelected ? VesselTheme.elevated : VesselTheme.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(isSelected ? VesselTheme.mint.opacity(0.55) : VesselTheme.hairlineSoft, lineWidth: 0.9)
            }
        }
        .buttonStyle(.plain)
    }
}
