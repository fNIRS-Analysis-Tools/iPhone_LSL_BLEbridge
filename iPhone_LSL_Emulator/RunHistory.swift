import Foundation

enum ReviewTag: String, CaseIterable, Identifiable {
    case followup = "Mark block for followup"
    case missed = "Mark as missed block"
    case mistake = "Mark as mistake"
    case notes = "Mark with notes"

    var id: String { rawValue }
}

struct RunEvent: Identifiable {
    let id: UUID
    let buttonID: UUID
    let name: String
    let color: ButtonColor
    let isBlock: Bool
    let start: Date
    var end: Date?
    let scheduledEnd: Date?
    var lastTag: ReviewTag?
    var taskName: String?
    var notes: String?

    func plotSpan(now: Date, window: TimeInterval, width: Double) -> ClosedRange<Double>? {
        precondition(window > 0 && width > 0)
        let cutoff = now.addingTimeInterval(-window)
        guard start <= now, (end ?? now) >= cutoff else { return nil }
        let startX = max(0, start.timeIntervalSince(cutoff) / window) * width
        let endX = min(1, (end ?? now).timeIntervalSince(cutoff) / window) * width
        let drawingWidth = min(width, max(isBlock ? 12 : 3, endX - startX))
        // Shift short marks left at "now" so clipping cannot erase their minimum width.
        let x = min(startX, width - drawingWidth)
        return x...(x + drawingWidth)
    }

    func modification(tag: ReviewTag, notes: String) throws -> String {
        if tag == .notes && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ReviewError.message("Enter a note before sending.")
        }
        var response = ["review_tag": tag.rawValue]
        if tag == .notes { response["notes"] = notes }
        let message = try ToggleBlocks.message(name: name, eventID: id, flag: "mod", response: response)
        guard message.utf8.count <= maximumMarkerBytes else {
            throw ReviewError.message("The tag and note exceed \(maximumMarkerBytes) UTF-8 bytes.")
        }
        return message
    }

    private enum ReviewError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let text): return text }
        }
    }
}

struct RunHistory {
    private(set) var events: [RunEvent] = []

    mutating func record(button: StudyButton, transition: ToggleBlocks.Transition, at time: Date) {
        if transition.isStarting {
            events.append(RunEvent(
                id: transition.eventID, buttonID: button.id, name: button.name, color: button.color,
                isBlock: true, start: time,
                scheduledEnd: button.kind == .event ? button.duration.map { time.addingTimeInterval($0) } : nil,
                taskName: button.taskName
            ))
        } else if let index = events.firstIndex(where: { $0.id == transition.eventID }) {
            events[index].end = time
        }
    }

    mutating func recordMarker(button: StudyButton, at time: Date) {
        events.append(RunEvent(
            id: UUID(), buttonID: button.id, name: button.name, color: button.color,
            isBlock: false, start: time, end: time, scheduledEnd: nil
        ))
    }

    func overdue(at time: Date) -> RunEvent? {
        events.first { event in
            event.end == nil && event.scheduledEnd.map { $0 <= time } == true
        }
    }

    mutating func tag(_ id: UUID, with tag: ReviewTag, notes: String = "") {
        if let index = events.firstIndex(where: { $0.id == id }) {
            events[index].lastTag = tag
            if tag == .notes { events[index].notes = notes }
        }
    }

    mutating func prune(at time: Date) {
        let cutoff = time.addingTimeInterval(-600)
        events.removeAll { $0.end.map { $0 < cutoff } == true }
    }
}
