import DerbyCore
import DerbyEngine
import SwiftUI

struct JudgingScreen: View {
    @State private var model: JudgingModel

    init(engine: RaceEngine) {
        _model = State(initialValue: JudgingModel(engine: engine))
    }

    var body: some View {
        let board = model.board
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("DESIGN JUDGING")
                        .font(CondensedFont.font(size: 48, weight: 800))
                    Spacer()
                    Button("Print ballots") { BallotPDF.printBallots(model.ballotPages) }
                        .buttonStyle(RosterButtonStyle())
                        .disabled(model.ballotBlocker != nil)
                        .help(
                            model.ballotBlocker
                                ?? "Print one ballot sheet per judge for each award group"
                        )
                        .accessibilityLabel("Print ballots")
                }
                if let warning = board.judgeWarning {
                    JudgingBanner(text: warning, isError: false)
                }
                if let message = model.message {
                    JudgingBanner(text: message.text, isError: message.isError)
                }
                if board.levelTabs.isEmpty {
                    JudgingBanner(
                        text: "No design awards yet. Awards appear once an Official car is in an enabled level.",
                        isError: false)
                } else {
                    JudgingPickers(model: model, board: board)
                    if let group = model.group {
                        JudgingGroupView(model: model, group: group, judges: board.judges)
                    }
                }
                JudgesCard(model: model, judges: board.judges)
                if !board.flags.isEmpty { FlaggedCard(model: model, flags: board.flags) }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
        .navigationTitle("Design Judging")
        .alert(
            "Remove judge?",
            isPresented: Binding(
                get: { model.pendingRemoval != nil }, set: { if !$0 { model.cancelRemoval() } })
        ) {
            Button("Remove Judge", role: .destructive) { model.confirmRemoval() }
            Button("Cancel", role: .cancel) { model.cancelRemoval() }
        } message: {
            Text(model.removalPrompt ?? "")
        }
    }
}

struct JudgingBanner: View {
    let text: String
    let isError: Bool

    var body: some View {
        Text(text)
            .font(Theme.font(size: 16, weight: .semibold))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Theme.color(isError ? .chipFailedText : .chipAttentionText))
            .background(
                Theme.color(isError ? .chipFailedBackground : .chipAttentionBackground),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .accessibilityLabel(isError ? "Error: \(text)" : text)
    }
}

struct JudgingPickers: View {
    let model: JudgingModel
    let board: JudgingBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Program level").font(Theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
                ForEach(board.levelTabs) { tab in
                    let selected = tab.scope == model.selectedLevel
                    Button {
                        model.selectLevel(tab.scope)
                    } label: {
                        HStack(spacing: 6) {
                            Text(tab.title)
                            if tab.isComplete { Image(systemName: "checkmark.circle.fill") }
                        }
                    }
                    .buttonStyle(RosterButtonStyle(kind: selected ? .primary : .secondary))
                    .help("\(tab.title): \(tab.decided) of \(tab.total) awards decided")
                    .accessibilityLabel(
                        tab.isComplete ? "\(tab.title), all awards decided" : tab.title
                    )
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if let level = model.selectedLevel {
                HStack(spacing: 10) {
                    Text("Body type").font(Theme.font(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.color(.inkMuted))
                    ForEach(board.bodyTabs(level: level)) { tab in
                        let selected = tab.scope == model.selectedBody
                        Button(tab.title) { model.selectBody(tab.scope) }
                            .buttonStyle(RosterButtonStyle(kind: selected ? .primary : .secondary))
                            .help("Show \(tab.title) awards")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
    }
}

struct JudgingGroupView: View {
    let model: JudgingModel
    let group: JudgingBoard.Group
    let judges: [JudgeSummary]

    var body: some View {
        RosterCard {
            HStack {
                Text(group.label).font(Theme.font(size: 22, weight: .bold))
                Spacer()
                Text(group.summary).font(Theme.font(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            ForEach(group.rows) { row in
                AwardBlock(model: model, row: row, judges: judges)
            }
        }
    }
}

private struct AwardBlock: View {
    let model: JudgingModel
    let row: JudgingBoard.Row
    let judges: [JudgeSummary]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(row.title).font(Theme.font(size: 18, weight: .bold)).fixedSize()
                Spacer(minLength: 8)
                Text(row.result)
                    .font(Theme.font(size: 16, weight: .semibold))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .leading)],
                alignment: .leading, spacing: 8
            ) {
                ForEach(Array(row.cells.enumerated()), id: \.offset) { index, cell in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(judges[index].name)
                            .font(Theme.font(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.color(.inkMuted))
                        VoteMenu(model: model, row: row, cell: cell, judge: judges[index])
                    }
                }
            }
            RulingControls(model: model, row: row)
        }
        .padding(.vertical, 6)
    }
}

struct VoteMenu: View {
    let model: JudgingModel
    let row: JudgingBoard.Row
    let cell: JudgingBoard.Cell
    let judge: JudgeSummary

    var body: some View {
        let chosen = row.eligible.first { $0.id == cell.entry }
        Menu {
            Button("No vote") { model.vote(judge: judge.id, key: row.key, entry: nil) }
            ForEach(row.eligible) { car in
                Button(car.label) { model.vote(judge: judge.id, key: row.key, entry: car.id) }
            }
        } label: {
            Text(chosen?.label ?? "No vote")
                .frame(minWidth: 130, minHeight: RosterLayout.minControlHeight, alignment: .leading)
        }
        .menuStyle(.button)
        .help("\(judge.name)'s vote for \(row.title)")
        .accessibilityLabel("\(judge.name) vote for \(row.title)")
        .accessibilityValue(chosen?.label ?? "No vote")
    }
}

struct RulingControls: View {
    let model: JudgingModel
    let row: JudgingBoard.Row

    var body: some View {
        let rulesLabel =
            row.rulingChoices.count < row.eligible.count ? "Race Judge picks" : "Race Judge rules"
        HStack(spacing: 8) {
            Menu {
                ForEach(row.rulingChoices) { car in
                    Button(car.label) { model.rule(key: row.key, entry: car.id) }
                }
            } label: {
                Text(rulesLabel).frame(minHeight: RosterLayout.minControlHeight)
            }
            .disabled(!row.canRule)
            .help(row.ruleBlocker ?? "Record the Race Judge's decision for \(row.title)")
            .accessibilityLabel("\(rulesLabel) for \(row.title)")
            Menu {
                ForEach(row.eligible) { car in
                    Button(car.label) { model.recordWinner(key: row.key, entry: car.id) }
                }
            } label: {
                Text("Record winner directly").frame(minHeight: RosterLayout.minControlHeight)
            }
            .disabled(!row.canRule)
            .help(row.ruleBlocker ?? "Set the winner of \(row.title) without entering ballots")
            .accessibilityLabel("Record winner directly for \(row.title)")
            if row.canClearRuling {
                Button("Clear ruling") { model.clearRuling(key: row.key) }
                    .buttonStyle(RosterButtonStyle())
                    .help("Remove the recorded decision for \(row.title)")
                    .accessibilityLabel("Clear ruling for \(row.title)")
            }
        }
        .menuStyle(.button)
    }
}

struct JudgesCard: View {
    @Bindable var model: JudgingModel
    let judges: [JudgeSummary]

    var body: some View {
        RosterCard {
            Text("Judges").font(Theme.font(size: 22, weight: .bold))
            if judges.isEmpty {
                Text("No judges yet.").foregroundStyle(Theme.color(.inkMuted))
            }
            ForEach(judges, id: \.id) { judge in
                HStack {
                    Text(judge.name).font(Theme.font(size: 16, weight: .semibold))
                    Spacer()
                    Button("Remove") { model.removeJudge(judge.id) }
                        .buttonStyle(RosterButtonStyle(kind: .destructive))
                        .help("Remove \(judge.name). Asks first if they have voted.")
                        .accessibilityLabel("Remove \(judge.name)")
                }
            }
            HStack(spacing: 12) {
                TextField("Judge name", text: $model.newJudgeName)
                    .rosterField()
                    .onSubmit { model.addJudge() }
                    .accessibilityLabel("New judge name")
                Button("Add judge") { model.addJudge() }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .disabled(model.addJudgeBlocker != nil)
                    .help(model.addJudgeBlocker ?? "Add this judge to the panel")
            }
        }
    }
}

struct FlaggedCard: View {
    let model: JudgingModel
    let flags: [JudgingBoard.Flag]

    var body: some View {
        RosterCard {
            Text("Flagged votes").font(Theme.font(size: 22, weight: .bold))
            ForEach(flags) { flag in
                HStack {
                    Text(flag.message).font(Theme.font(size: 16))
                    Spacer()
                    Button("Clear") { model.clear(flag) }
                        .buttonStyle(RosterButtonStyle())
                        .help("Delete this ignored entry")
                        .accessibilityLabel("Clear: \(flag.message)")
                }
            }
        }
    }
}
