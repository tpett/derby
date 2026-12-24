import DerbyEngine
import SwiftUI

struct RosterScreen: View {
    @State private var model: RosterModel
    @State private var saveError: String?
    @State private var departure: ExitRegistration?
    @Environment(\.departureRegistry) private var departures
    let navigation: AppNavigation

    init(engine: RaceEngine, navigation: AppNavigation) {
        self.init(model: RosterModel(engine: engine), navigation: navigation)
    }

    init(model: RosterModel, navigation: AppNavigation) {
        self.navigation = navigation
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                RosterTilesView(tiles: model.tiles)
                RosterFormView(model: model)
                RosterListView(model: model)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
        .navigationTitle("Roster & Check-in")
        .onAppear {
            let screenModel = model
            navigation.departureGuard = { [weak screenModel, navigation] target in
                guard let screenModel, screenModel.isDirty else { return true }
                screenModel.requestExit { if $0 { navigation.leave(to: target) } }
                return false
            }
            departure = departures?.register(model)
        }
        .onDisappear {
            navigation.departureGuard = nil
            departure.map { departures?.unregister($0) }
            departure = nil
        }
        .background(ExitGuardInstaller(model: model))
        .alert(
            "Save changes to this racer?",
            isPresented: Binding(
                get: { model.pendingChange != nil }, set: { if !$0 { model.cancelPendingChange() } })
        ) {
            if model.canSaveBeforeLeaving { Button("Save") { _ = model.saveAndContinue() } }
            Button("Discard", role: .destructive) { model.discardAndContinue() }
            Button("Cancel", role: .cancel) { model.cancelPendingChange() }
        } message: {
            Text(
                model.canSaveBeforeLeaving
                    ? "The form has changes that are not saved yet, including any photo taken."
                    : "The form has problems, so it cannot be saved. Discard the changes or go back and fix them.")
        }
        .alert(
            "Check-in sheet", isPresented: Binding(get: { saveError != nil }, set: { _ in saveError = nil })
        ) {
            Button("OK") {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("ROSTER & CHECK-IN")
                .font(CondensedFont.font(size: 48, weight: 800))
                .fixedSize()
            Spacer()
            TargetMenu {
                Button("Print check-in sheet") {
                    CheckInSheetPrinter.printSheet(model.checkInSheetPages)
                }
                .help("Print the check-in sheet (also in the File menu, Command-P)")
                Button("Save sheet as PDF…") {
                    saveError = CheckInSheetPrinter.savePDF(model.checkInSheetPages)
                }
                .help("Save the check-in sheet as a PDF file")
            } label: {
                Text("Check-in sheet")
            }
            Button("Assign numbers") { model.assignNumbers() }
                .buttonStyle(RosterButtonStyle())
                .disabled(model.assignNumbersBlocker != nil || model.busyReason != nil)
                .help(
                    model.busyReason ?? model.assignNumbersBlocker
                        ?? "Give every car without a number the lowest unused number, from 1")
            Button("Add racer") { model.newRacer() }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut(AppShortcut.rosterNew)
                .disabled(model.busyReason != nil)
                .help(model.busyReason ?? "Start a blank racer form (Shift-Command-N)")
        }
    }
}

struct RosterTilesView: View {
    let tiles: RosterTiles

    var body: some View {
        HStack(spacing: 16) {
            tile("Registered", tiles.registered)
            tile("Checked in", tiles.checkedIn)
            tile("Passed weigh-in", tiles.passedWeighIn)
            tile("Still to arrive", tiles.stillToArrive)
        }
    }

    private func tile(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.font(size: 15, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
            Text("\(value)")
                .font(CondensedFont.font(size: 48, weight: 800))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.color(.card), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.color(.cardLine)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }
}
