import SwiftUI

struct RunTimeline: View {
    let buttons: [StudyButton]
    let events: [RunEvent]
    let select: (RunEvent) -> Void
    @State private var window: TimeInterval = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent events").font(.headline)
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                VStack(spacing: 4) {
                    HStack {
                        Text("Button").frame(width: 90, alignment: .leading)
                        Text("-\(Int(window))s")
                        Spacer()
                        Text("Now")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    ScrollView(.vertical) {
                        VStack(spacing: 4) {
                            ForEach(buttons) { button in
                                HStack(spacing: 8) {
                                    Text(button.name)
                                        .font(.caption)
                                        .lineLimit(2)
                                        .frame(width: 90, alignment: .leading)
                                    lane(button: button, now: context.date)
                                }
                                .frame(height: 40)
                            }
                        }
                    }
                    .frame(height: CGFloat(min(buttons.count, 6)) * 44)
                }
            }
            Picker("Time window", selection: $window) {
                Text("30s").tag(30.0)
                Text("1 min").tag(60.0)
                Text("2 min").tag(120.0)
                Text("5 min").tag(300.0)
                Text("10 min").tag(600.0)
            }
            .pickerStyle(.segmented)
            Text("Tap an event block or table row to add a tag. Times show phone Bluetooth acceptance, not laptop receipt.")
                .font(.caption).foregroundStyle(.secondary)
            eventTable
        }
    }

    private func lane(button: StudyButton, now: Date) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.secondary.opacity(0.08))
                ForEach(0..<5) { tick in
                    Rectangle().fill(Color.secondary.opacity(0.2))
                        .frame(width: 1)
                        .offset(x: geometry.size.width * CGFloat(tick) / 4)
                }
                ForEach(events.filter { $0.buttonID == button.id }) { event in
                    if geometry.size.width > 0,
                       let span = event.plotSpan(now: now, window: window, width: geometry.size.width) {
                        if event.isBlock {
                            Button { select(event) } label: {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(event.color.color.opacity(event.end == nil ? 0.4 : 0.75))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4)
                                            .strokeBorder(event.color.color, style: StrokeStyle(
                                                lineWidth: 1, dash: event.end == nil ? [4, 2] : []
                                            ))
                                    }
                                    .overlay {
                                        if event.lastTag != nil {
                                            Image(systemName: "tag.fill").font(.caption2).foregroundStyle(.primary)
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(event.name), \(event.end == nil ? "open" : "completed") block")
                            .accessibilityHint("Add review metadata")
                            .frame(width: span.upperBound - span.lowerBound, height: 30)
                            .offset(x: span.lowerBound, y: 5)
                        } else {
                            Rectangle().fill(event.color.color)
                                .frame(width: span.upperBound - span.lowerBound, height: 32)
                                .offset(x: span.lowerBound, y: 4)
                        }
                    }
                }
                Rectangle().fill(Color.red)
                    .frame(width: 1)
                    .offset(x: max(0, geometry.size.width - 1))
                    .allowsHitTesting(false)
            }
            .clipped()
        }
    }

    private var eventTable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Event table").font(.headline)
            Text("Newest first. Includes the retained ten-minute history and all open blocks. Swipe sideways for more columns.")
                .font(.caption).foregroundStyle(.secondary)
            if events.isEmpty {
                Text("No events sent yet.").foregroundStyle(.secondary)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrollView([.horizontal, .vertical]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 12) {
                                Text("Event").frame(width: 130, alignment: .leading)
                                Text("Onset (phone)").frame(width: 110, alignment: .leading)
                                Text("Duration (s)").frame(width: 110, alignment: .leading)
                                Text("Task").frame(width: 120, alignment: .leading)
                                Text("Review tag").frame(width: 180, alignment: .leading)
                                Text("Notes").frame(width: 180, alignment: .leading)
                                Text("UUID").frame(width: 240, alignment: .leading)
                            }
                            .font(.caption.bold())
                            .padding(8)
                            .background(Color.secondary.opacity(0.12))
                            ForEach(events.reversed()) { event in
                                Button { select(event) } label: {
                                    HStack(spacing: 12) {
                                        Label(event.name, systemImage: event.isBlock ? "rectangle.fill" : "line.diagonal")
                                            .foregroundStyle(event.color.color)
                                            .frame(width: 130, alignment: .leading)
                                        Text(event.start, format: .dateTime.hour().minute().second())
                                            .frame(width: 110, alignment: .leading)
                                        Text(event.isBlock
                                             ? "\((event.end ?? context.date).timeIntervalSince(event.start).formatted(.number.precision(.fractionLength(2))))\(event.end == nil ? " (open)" : "")"
                                             : "-")
                                            .frame(width: 110, alignment: .leading)
                                        Text(event.taskName ?? "-").frame(width: 120, alignment: .leading)
                                        Text(event.lastTag?.rawValue ?? "-").frame(width: 180, alignment: .leading)
                                        Text(event.notes ?? "-").frame(width: 180, alignment: .leading)
                                        Text(event.isBlock ? event.id.uuidString.replacingOccurrences(of: "-", with: "").lowercased() : "-")
                                            .frame(width: 240, alignment: .leading)
                                    }
                                    .font(.caption)
                                    .lineLimit(2)
                                    .foregroundStyle(.primary)
                                    .padding(8)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(!event.isBlock)
                                .accessibilityHint(event.isBlock ? "Add review metadata" : "Raw marker; no block metadata")
                                Divider()
                            }
                        }
                    }
                    .frame(height: min(CGFloat(events.count + 1) * 52, 280))
                }
            }
        }
    }
}

struct EventReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let event: RunEvent
    let canSend: Bool
    let send: (ReviewTag, String, @escaping (String?) -> Void) -> Void
    @State private var tag: ReviewTag = .followup
    @State private var notes = ""
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Event") {
                    Text(event.name)
                    Text(event.start, style: .time)
                    if let previous = event.lastTag {
                        Text("Last tag: \(previous.rawValue)").font(.caption)
                    }
                }
                Picker("Tag", selection: $tag) {
                    ForEach(ReviewTag.allCases) { Text($0.rawValue).tag($0) }
                }
                if tag == .notes {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }
                if !canSend {
                    Text("Connect the bridge and wait for the current marker to finish before sending.")
                        .foregroundStyle(.secondary)
                }
                Text("Sends a mod marker for this block's UUID. A later tag replaces review_tag; a later note replaces notes in the viewer.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("Tag event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(sending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        sending = true
                        send(tag, notes) { message in
                            sending = false
                            if let message { error = message } else { dismiss() }
                        }
                    }
                    .disabled(!canSend || sending || (tag == .notes && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                }
            }
            .interactiveDismissDisabled(sending)
            .alert("Could not send tag", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
        }
    }
}
