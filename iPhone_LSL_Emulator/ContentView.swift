import SwiftUI

struct ContentView: View {
    @StateObject private var store = ProfileStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Image("WelcomeArtwork")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 200)
                        .accessibilityHidden(true)
                    Text("Study Markers").font(.largeTitle.bold())
                    Text("Create a study profile or send markers from an existing profile.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    NavigationLink("Create or edit profiles") {
                        ProfileListView(store: store, editing: true)
                    }
                    .buttonStyle(.borderedProminent)
                    NavigationLink("Run a study") {
                        ProfileListView(store: store, editing: false)
                    }
                    .buttonStyle(.bordered)
                    if let error = store.loadError {
                        Text(error).foregroundStyle(.red)
                    }
                    Text("Ted Huppert, PhD.  Stony Brook University")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding()
            }
        }
    }
}

private struct ProfileListView: View {
    @ObservedObject var store: ProfileStore
    let editing: Bool
    @State private var selectedProfile: StudyProfile?
    @State private var profileToDelete: StudyProfile?
    @State private var error: String?

    var body: some View {
        List {
            if store.profiles.isEmpty {
                Text("No profiles yet. Create one in edit mode.").foregroundStyle(.secondary)
            }
            ForEach(store.profiles) { profile in
                if editing {
                    Button(profile.name) { selectedProfile = profile }
                        .swipeActions {
                            Button("Delete", role: .destructive) { profileToDelete = profile }
                        }
                } else {
                    NavigationLink(profile.name) { RunProfileView(profile: profile) }
                }
            }
        }
        .navigationTitle(editing ? "Edit profiles" : "Choose a profile")
        .toolbar {
            if editing {
                Button("New profile", systemImage: "plus") { selectedProfile = StudyProfile() }
                    .disabled(store.loadError != nil)
            }
        }
        .sheet(item: $selectedProfile) { profile in
            ProfileEditorView(profile: profile, store: store)
        }
        .alert("Delete profile?", isPresented: Binding(
            get: { profileToDelete != nil },
            set: { if !$0 { profileToDelete = nil } }
        ), presenting: profileToDelete) { profile in
            Button("Delete", role: .destructive) {
                do { try store.delete(profile) } catch { self.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text("Delete \(profile.name)? This cannot be undone.")
        }
        .alert("Could not delete profile", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
}

private struct ProfileEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var profile: StudyProfile
    @State private var error: String?
    @ObservedObject var store: ProfileStore

    init(profile: StudyProfile, store: ProfileStore) {
        _profile = State(initialValue: profile)
        self.store = store
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Profile name", text: $profile.name)
                Section("Buttons") {
                    ForEach($profile.buttons) { $button in
                        NavigationLink {
                            ButtonEditorView(button: $button)
                        } label: {
                            Text(button.name.isEmpty ? "New button" : button.name)
                        }
                    }
                    .onDelete { profile.buttons.remove(atOffsets: $0) }
                    .onMove { profile.buttons.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add a button", systemImage: "plus") {
                        profile.buttons.append(StudyButton())
                    }
                }
                Text("Swipe a button left to delete it. Use Edit to reorder.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("Study profile")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .principal) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try store.save(profile)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
            .alert("Could not save profile", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
        }
    }
}

private struct ButtonEditorView: View {
    @Binding var button: StudyButton

    var body: some View {
        Form {
            TextField("Display name", text: $button.name)
            Picker("Type", selection: $button.kind) {
                ForEach(ButtonKind.allCases) { Text($0.title).tag($0) }
            }
            NavigationLink {
                ButtonColorPicker(selection: $button.color)
            } label: {
                HStack {
                    Text("Color")
                    Spacer()
                    Label(button.color.rawValue.capitalized, systemImage: "circle.fill")
                        .foregroundStyle(button.color.color)
                }
            }
            if button.kind == .pushbutton {
                Toggle("Use a text entry field", isOn: $button.dynamicMessage)
                if !button.dynamicMessage {
                    TextField("Message to send", text: $button.message)
                }
            } else {
                TextField(button.kind == .event ? "Task name" : "Task name (optional)", text: Binding(
                    get: { button.taskName ?? "" },
                    set: { button.taskName = $0.isEmpty ? nil : $0 }
                ))
                if button.kind == .event {
                    TextField("Duration (seconds)", value: $button.duration, format: .number)
                        .keyboardType(.decimalPad)
                    Text("Task name and a positive duration are required. The block ends automatically.")
                        .foregroundStyle(.secondary)
                }
                Text("Sends start and end event markers using the button name.")
                    .foregroundStyle(.secondary)
            }
            Text("Messages are limited to \(maximumMarkerBytes) UTF-8 bytes.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .navigationTitle("Edit button")
    }
}

private struct ButtonColorPicker: View {
    @Binding var selection: ButtonColor

    var body: some View {
        List(ButtonColor.allCases) { color in
            Button {
                selection = color
            } label: {
                HStack {
                    Label(color.rawValue.capitalized, systemImage: "circle.fill")
                        .foregroundStyle(color.color)
                    Spacer()
                    if selection == color {
                        Image(systemName: "checkmark")
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(selection == color ? .isSelected : [])
        }
        .navigationTitle("Button color")
    }
}

extension ButtonColor {
    var color: Color {
        switch self {
        case .blue: return .blue
        case .green: return .green
        case .orange: return .orange
        case .red: return .red
        case .purple: return .purple
        case .gray: return .gray
        }
    }
}

private struct RunProfileView: View {
    @Environment(\.dismiss) private var dismiss
    let profile: StudyProfile
    @StateObject private var peripheral = MarkerPeripheral()
    @State private var messages: [UUID: String] = [:]
    @State private var blocks = ToggleBlocks()
    @State private var history = RunHistory()
    @State private var selectedEvent: RunEvent?
    @State private var confirmEnd = false
    @State private var endingRun = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label(peripheral.status, systemImage: peripheral.hasSubscriber ? "checkmark.circle" : "antenna.radiowaves.left.and.right")
                    .foregroundStyle(peripheral.hasError ? Color.red : Color.secondary)
                ForEach(profile.buttons) { button in
                    VStack(alignment: .leading, spacing: 8) {
                        if button.kind == .pushbutton && button.dynamicMessage {
                            TextField("Message for \(button.name)", text: Binding(
                                get: { messages[button.id, default: ""] },
                                set: { messages[button.id] = $0 }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }
                        if button.kind != .pushbutton {
                            let isOn = blocks.active[button.id] != nil
                            Button(button.kind == .toggle ? "\(button.name): \(isOn ? "On" : "Off")"
                                   : "\(button.name)\(isOn ? " (running)" : "")") {
                                sendBlock(button)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(button.color.color)
                            .disabled(!peripheral.hasSubscriber || peripheral.isSending || endingRun
                                      || (button.kind == .event && isOn))
                            .accessibilityValue(isOn ? "On" : "Off")
                        } else {
                            Button(button.name) {
                                peripheral.sendMarker(button.dynamicMessage ? messages[button.id, default: ""] : button.message) { success in
                                    if success { history.recordMarker(button: button, at: Date()) }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(button.color.color)
                            .disabled(!peripheral.hasSubscriber || peripheral.isSending || endingRun)
                        }
                    }
                }
                if history.overdue(at: Date()) != nil {
                    Text("A timed event is overdue. Its end marker will be retried when the bridge is ready; the recorded duration will be longer.")
                        .font(.footnote).foregroundStyle(.orange)
                }
                RunTimeline(buttons: profile.buttons, events: history.events) { selectedEvent = $0 }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(profile.name)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Back", systemImage: "chevron.left") {
                    if blocks.active.isEmpty && !peripheral.isSending {
                        dismiss()
                    } else {
                        confirmEnd = true
                    }
                }
                .disabled(endingRun)
            }
        }
        .alert("End this run?", isPresented: $confirmEnd) {
            Button("End run") { endRun() }
            Button("Stay", role: .cancel) {}
        } message: {
            Text("The app will send end markers for all open events before leaving, including timed events still running. Markers in progress must finish first.")
        }
        .alert("Could not send event", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
        .safeAreaInset(edge: .bottom) {
            Text(peripheral.lastResult)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.regularMaterial)
        }
        .sheet(item: $selectedEvent) { event in
            EventReviewView(
                event: event, canSend: peripheral.hasSubscriber && !peripheral.isSending && !endingRun
            ) { tag, notes, completed in
                do {
                    let message = try event.modification(tag: tag, notes: notes)
                    peripheral.sendMarker(message) { success in
                        if success { history.tag(event.id, with: tag, notes: notes) }
                        completed(success ? nil : "The tag was not sent. Check the bridge connection and try again.")
                    }
                } catch {
                    completed(error.localizedDescription)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                history.prune(at: Date())
                sendOverdueEnd()
                do { try await Task.sleep(for: .milliseconds(100)) } catch { break }
            }
        }
        .onDisappear { peripheral.stop() }
    }

    private func sendBlock(_ button: StudyButton) {
        do {
            let transition = try blocks.prepare(button: button)
            peripheral.sendMarker(transition.message) { success in
                if success {
                    blocks.commit(transition)
                    history.record(button: button, transition: transition, at: Date())
                }
            }
        } catch {
            self.error = "Could not encode the event: \(error.localizedDescription)"
        }
    }

    private func sendOverdueEnd() {
        guard !endingRun, peripheral.hasSubscriber, !peripheral.isSending,
              let event = history.overdue(at: Date()),
              let button = profile.buttons.first(where: { $0.id == event.buttonID }),
              blocks.active[button.id] == event.id else { return }
        sendBlock(button)
    }

    private func endRun() {
        guard !peripheral.isSending else {
            error = "A marker is still sending. Wait for it to finish and try again."
            return
        }
        guard peripheral.hasSubscriber else {
            error = "The bridge is disconnected. Reconnect before ending the open blocks."
            return
        }
        endingRun = true
        closeNextBlock()
    }

    private func closeNextBlock() {
        guard let button = profile.buttons.first(where: { blocks.active[$0.id] != nil }) else {
            endingRun = false
            dismiss()
            return
        }
        do {
            let transition = try blocks.prepare(button: button)
            peripheral.sendMarker(transition.message) { success in
                if success {
                    blocks.commit(transition)
                    history.record(button: button, transition: transition, at: Date())
                    closeNextBlock()
                } else {
                    endingRun = false
                    error = "Could not send all end markers. Check the bridge connection and try again."
                }
            }
        } catch {
            endingRun = false
            self.error = "Could not encode an end marker: \(error.localizedDescription)"
        }
    }
}
