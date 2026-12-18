import Foundation

@main
struct ProfileTests {
    @MainActor
    static func main() throws {
        if CommandLine.arguments.contains("--emit-compat-markers") {
            let eventID = UUID(uuidString: "97BB1C40-F915-41B4-8FE9-D1B84C3668F2")!
            print(try ToggleBlocks.message(name: "Gait \"café\"", eventID: eventID, flag: "start"))
            print(try ToggleBlocks.message(name: "Gait \"café\"", eventID: eventID, flag: "end"))
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("profiles.json")
        let store = ProfileStore(fileURL: url)
        var profile = StudyProfile(name: "Gait")
        profile.buttons = [
            StudyButton(name: "Start", message: "1"),
            StudyButton(name: "Note", dynamicMessage: true),
            StudyButton(name: "Random", kind: .toggle)
        ]
        try store.save(profile)
        let reloaded = ProfileStore(fileURL: url)
        precondition(reloaded.profiles == [profile])

        profile.buttons[0].message = "2"
        try reloaded.save(profile)
        precondition(ProfileStore(fileURL: url).profiles == [profile])
        var duplicate = profile
        duplicate.id = UUID()
        do {
            try reloaded.save(duplicate)
            fatalError("Duplicate profile name was accepted")
        } catch {}

        profile.buttons[0].message = String(repeating: "é", count: 1025)
        precondition(profile.validationError() != nil)
        try reloaded.delete(profile)
        precondition(ProfileStore(fileURL: url).profiles.isEmpty)

        try Data("invalid".utf8).write(to: url)
        let corrupt = ProfileStore(fileURL: url)
        precondition(corrupt.loadError != nil)
        do {
            try corrupt.save(StudyProfile(name: "Test", buttons: [StudyButton(name: "Test", message: "1")]))
            fatalError("Corrupt store was overwritten")
        } catch {}

        let message = String(repeating: "é", count: 40)
        let frames = MarkerFrames.encode(message, sequence: 7, maximumLength: 20)!
        precondition(frames.count == 5 && frames.allSatisfy { $0.count <= 20 })
        precondition(frames.enumerated().allSatisfy { index, frame in
            Array(frame.prefix(4)) == [0xA7, 7, UInt8(index), 5]
        })
        precondition(frames.reduce(into: Data()) { $0.append($1.dropFirst(4)) } == Data(message.utf8))
        precondition(MarkerFrames.encode("", sequence: 1, maximumLength: 20) == nil)
        precondition(MarkerFrames.encode(String(repeating: "x", count: 2049), sequence: 1, maximumLength: 20) == nil)

        let legacy = """
        {"id":"11111111-1111-4111-8111-111111111111","name":"Old","buttons":[{"id":"22222222-2222-4222-8222-222222222222","name":"Gait","color":"blue","kind":"Toggle button","dynamicMessage":false,"message":"","onMessage":"3","offMessage":"4"}]}
        """
        let restored = try JSONDecoder().decode(StudyProfile.self, from: Data(legacy.utf8))
        precondition(restored.validationError() == nil)
        try reloaded.save(restored)
        precondition(ProfileStore(fileURL: url).profiles == [restored])

        var blocks = ToggleBlocks()
        let first = StudyButton(name: "Gait \"café\"", kind: .toggle)
        let second = StudyButton(name: first.name, kind: .toggle)
        let start = try blocks.prepare(button: first)
        let json = try JSONSerialization.jsonObject(with: Data(start.message.utf8)) as! [String: Any]
        precondition(json.count == 4 && json["v"] as? Int == 1)
        precondition(json["class"] as? String == first.name && json["flag"] as? String == "start")
        precondition(json["uuid"] as? String == start.eventID.uuidString.replacingOccurrences(of: "-", with: "").lowercased())
        precondition(blocks.active.isEmpty)
        blocks.commit(start)
        let otherStart = try blocks.prepare(button: second)
        blocks.commit(otherStart)
        precondition(otherStart.eventID != start.eventID && blocks.active.count == 2)
        let end = try blocks.prepare(button: first)
        precondition(!end.isStarting && end.eventID == start.eventID)
        let endJSON = try JSONSerialization.jsonObject(with: Data(end.message.utf8)) as! [String: Any]
        precondition(endJSON["flag"] as? String == "end" && endJSON["uuid"] as? String == json["uuid"] as? String)
        precondition(blocks.active[first.id] == start.eventID)
        blocks.commit(end)
        let nextStart = try blocks.prepare(button: first)
        precondition(nextStart.eventID != start.eventID && blocks.active[second.id] == otherStart.eventID)
        let tooLong = StudyProfile(name: "Long", buttons: [StudyButton(name: String(repeating: "é", count: 1024), kind: .toggle)])
        precondition(tooLong.validationError() != nil)
        print("Profile persistence, toggle events, and BLE framing tests passed.")
    }
}
