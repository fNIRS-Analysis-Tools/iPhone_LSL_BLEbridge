import Combine
import Foundation

let maximumMarkerBytes = 2048

enum ButtonKind: String, Codable, CaseIterable, Identifiable {
    case pushbutton = "Pushbutton"
    case toggle = "Toggle button"
    case event = "Event button"
    var id: String { rawValue }
    // Keep the stored values so saved profiles remain readable.
    var title: String {
        switch self {
        case .pushbutton: return "Marker button"
        case .toggle: return "Event Block Toggle"
        case .event: return "Event Button"
        }
    }
}

enum ButtonColor: String, Codable, CaseIterable, Identifiable {
    case blue, green, orange, red, purple, gray
    var id: String { rawValue }
}

struct StudyButton: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var color: ButtonColor = .blue
    var kind: ButtonKind = .pushbutton
    var dynamicMessage = false
    var message = ""
    var taskName: String?
    var duration: TimeInterval?
}

struct StudyProfile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var buttons: [StudyButton] = []

    func validationError() -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter a profile name."
        }
        if buttons.isEmpty { return "Add at least one button." }
        for button in buttons {
            if button.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Every button needs a display name."
            }
            let messages: [String]
            switch button.kind {
            case .pushbutton: messages = button.dynamicMessage ? [] : [button.message]
            case .toggle, .event:
                if button.kind == .event {
                    guard let duration = button.duration, duration.isFinite, duration > 0 else {
                        return "Enter a positive duration in seconds for \(button.name)."
                    }
                    if button.taskName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                        return "Enter a task name for \(button.name)."
                    }
                }
                do {
                    let marker = try ToggleBlocks.message(
                        name: button.name, eventID: UUID(), flag: "start", taskName: button.taskName
                    )
                    if marker.utf8.count > maximumMarkerBytes {
                        return "The name and task for \(button.name) are too long for a toggle event."
                    }
                } catch {
                    return "Could not encode the event for \(button.name)."
                }
                messages = []
            }
            for message in messages {
                if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return "Enter each fixed message for \(button.name)."
                }
                if message.utf8.count > maximumMarkerBytes {
                    return "Messages must be at most \(maximumMarkerBytes) UTF-8 bytes."
                }
            }
        }
        return nil
    }
}

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [StudyProfile] = []
    @Published private(set) var loadError: String?
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0].appendingPathComponent("study-profiles.json")
        do {
            if FileManager.default.fileExists(atPath: self.fileURL.path) {
                profiles = try JSONDecoder().decode([StudyProfile].self, from: Data(contentsOf: self.fileURL))
            }
        } catch {
            loadError = "Could not load saved profiles: \(error.localizedDescription). Editing is disabled to protect your data."
        }
    }

    func save(_ profile: StudyProfile) throws {
        if let loadError { throw StoreError.message(loadError) }
        if let error = profile.validationError() { throw StoreError.message(error) }
        let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if profiles.contains(where: {
            $0.id != profile.id && $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(name) == .orderedSame
        }) {
            throw StoreError.message("A profile with this name already exists.")
        }
        var updated = profiles
        if let index = updated.firstIndex(where: { $0.id == profile.id }) {
            updated[index] = profile
        } else {
            updated.append(profile)
        }
        try write(updated)
    }

    func delete(_ profile: StudyProfile) throws {
        if let loadError { throw StoreError.message(loadError) }
        try write(profiles.filter { $0.id != profile.id })
    }

    private func write(_ updated: [StudyProfile]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try JSONEncoder().encode(updated).write(to: fileURL, options: .atomic)
        profiles = updated
    }

    private enum StoreError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let text): return text }
        }
    }
}
