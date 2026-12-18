import Foundation

struct ToggleBlocks {
    struct Transition {
        let buttonID: UUID
        let eventID: UUID
        let isStarting: Bool
        let message: String
    }

    private(set) var active: [UUID: UUID] = [:]

    func prepare(button: StudyButton) throws -> Transition {
        let existing = active[button.id]
        let eventID = existing ?? UUID()
        let starting = existing == nil
        return Transition(
            buttonID: button.id,
            eventID: eventID,
            isStarting: starting,
            message: try Self.message(name: button.name, eventID: eventID, flag: starting ? "start" : "end")
        )
    }

    mutating func commit(_ transition: Transition) {
        if transition.isStarting {
            active[transition.buttonID] = transition.eventID
        } else {
            active.removeValue(forKey: transition.buttonID)
        }
    }

    static func message(name: String, eventID: UUID, flag: String) throws -> String {
        struct Marker: Encodable {
            let v = 1
            let eventClass: String
            let uuid: String
            let flag: String

            enum CodingKeys: String, CodingKey {
                case v, uuid, flag
                case eventClass = "class"
            }
        }
        let marker = Marker(
            eventClass: name,
            uuid: eventID.uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            flag: flag
        )
        let data = try JSONEncoder().encode(marker)
        return String(decoding: data, as: UTF8.self)
    }
}
