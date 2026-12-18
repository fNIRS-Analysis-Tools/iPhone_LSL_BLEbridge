import Foundation

@main
struct ProfileTests {
    @MainActor
    static func main() throws {
        if CommandLine.arguments.contains("--emit-compat-markers") {
            let eventID = UUID(uuidString: "97BB1C40-F915-41B4-8FE9-D1B84C3668F2")!
            print(try ToggleBlocks.message(name: "Gait \"café\"", eventID: eventID, flag: "start", taskName: "Walking"))
            print(try ToggleBlocks.message(name: "Gait \"café\"", eventID: eventID, flag: "end", taskName: "Walking"))
            let event = RunEvent(
                id: eventID, buttonID: UUID(), name: "Gait \"café\"", color: .blue,
                isBlock: true, start: Date(), scheduledEnd: nil
            )
            print(try event.modification(tag: .notes, notes: "Subject paused \"briefly\"."))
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
            StudyButton(name: "Random", kind: .toggle, taskName: "Walking"),
            StudyButton(name: "Timed", kind: .event, taskName: "Walking", duration: 2.5)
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
        precondition(restored.buttons[0].taskName == nil)
        precondition(restored.validationError() == nil)
        try reloaded.save(restored)
        precondition(ProfileStore(fileURL: url).profiles == [restored])

        var blocks = ToggleBlocks()
        let first = StudyButton(name: "Gait \"café\"", kind: .toggle, taskName: "Walking \"slowly\"")
        let second = StudyButton(name: first.name, kind: .toggle)
        let start = try blocks.prepare(button: first)
        let json = try JSONSerialization.jsonObject(with: Data(start.message.utf8)) as! [String: Any]
        precondition(json.count == 5 && json["v"] as? Int == 1)
        precondition(json["class"] as? String == first.name && json["flag"] as? String == "start")
        precondition((json["task"] as? [String: String]) == ["name": "Walking \"slowly\""])
        precondition(json["uuid"] as? String == start.eventID.uuidString.replacingOccurrences(of: "-", with: "").lowercased())
        precondition(blocks.active.isEmpty)
        blocks.commit(start)
        let otherStart = try blocks.prepare(button: second)
        let otherJSON = try JSONSerialization.jsonObject(with: Data(otherStart.message.utf8)) as! [String: Any]
        precondition(otherJSON["task"] == nil)
        let blankTask = try ToggleBlocks.message(name: "Gait", eventID: UUID(), flag: "start", taskName: " \n")
        let blankJSON = try JSONSerialization.jsonObject(with: Data(blankTask.utf8)) as! [String: Any]
        precondition(blankJSON["task"] == nil)
        blocks.commit(otherStart)
        precondition(otherStart.eventID != start.eventID && blocks.active.count == 2)
        let end = try blocks.prepare(button: first)
        precondition(!end.isStarting && end.eventID == start.eventID)
        let endJSON = try JSONSerialization.jsonObject(with: Data(end.message.utf8)) as! [String: Any]
        precondition(endJSON["flag"] as? String == "end" && endJSON["uuid"] as? String == json["uuid"] as? String)
        precondition(endJSON["task"] == nil)
        precondition(blocks.active[first.id] == start.eventID)
        blocks.commit(end)
        let nextStart = try blocks.prepare(button: first)
        precondition(nextStart.eventID != start.eventID && blocks.active[second.id] == otherStart.eventID)
        let tooLong = StudyProfile(name: "Long", buttons: [StudyButton(name: String(repeating: "é", count: 1024), kind: .toggle)])
        precondition(tooLong.validationError() != nil)
        let longTask = StudyProfile(name: "Long task", buttons: [
            StudyButton(name: "Gait", kind: .toggle, taskName: String(repeating: "é", count: 1024))
        ])
        precondition(longTask.validationError() != nil)
        try testTimedEventsAndReview()
        testTimelineMinimumWidths()
        print("Profile persistence, toggle events, and BLE framing tests passed.")
    }

    static func testTimedEventsAndReview() throws {
        let button = StudyButton(name: "Walk", color: .green, kind: .event, taskName: "Gait", duration: 2.5)
        precondition(StudyProfile(name: "Timed", buttons: [button]).validationError() == nil)
        for duration in [0, -1, Double.infinity, Double.nan] {
            var invalid = button
            invalid.duration = duration
            precondition(StudyProfile(name: "Invalid", buttons: [invalid]).validationError() != nil)
        }
        var invalid = button
        invalid.duration = nil
        precondition(StudyProfile(name: "Missing duration", buttons: [invalid]).validationError() != nil)
        invalid = button
        invalid.taskName = " \n"
        precondition(StudyProfile(name: "Missing task", buttons: [invalid]).validationError() != nil)

        var blocks = ToggleBlocks()
        var history = RunHistory()
        let time = Date(timeIntervalSince1970: 1000)
        let start = try blocks.prepare(button: button)
        blocks.commit(start)
        history.record(button: button, transition: start, at: time)
        precondition(history.events[0].taskName == "Gait")
        precondition(history.events[0].scheduledEnd == time.addingTimeInterval(2.5))
        precondition(history.overdue(at: time.addingTimeInterval(2.49)) == nil)
        precondition(history.overdue(at: time.addingTimeInterval(2.5))?.id == start.eventID)
        // A failed/disconnected send does not commit: the same end remains due for retry.
        let end = try blocks.prepare(button: button)
        precondition(!end.isStarting && end.eventID == start.eventID)
        precondition(history.overdue(at: time.addingTimeInterval(30))?.id == start.eventID)
        blocks.commit(end)
        history.record(button: button, transition: end, at: time.addingTimeInterval(30))
        precondition(history.overdue(at: time.addingTimeInterval(30)) == nil)
        precondition(history.events[0].end == time.addingTimeInterval(30))
        let next = try blocks.prepare(button: button)
        precondition(next.eventID != start.eventID)

        let event = history.events[0]
        for tag in ReviewTag.allCases {
            let payload = try event.modification(tag: tag, notes: "Gait \"café\"")
            let json = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as! [String: Any]
            precondition(json["flag"] as? String == "mod" && json["class"] as? String == button.name)
            precondition(json["uuid"] as? String == start.eventID.uuidString.replacingOccurrences(of: "-", with: "").lowercased())
            let response = json["resp"] as! [String: String]
            precondition(response["review_tag"] == tag.rawValue)
            precondition(response["notes"] == (tag == .notes ? "Gait \"café\"" : nil))
            precondition(json["task"] == nil)
        }
        do {
            _ = try event.modification(tag: .notes, notes: " \n")
            fatalError("Empty note accepted")
        } catch {}
        do {
            _ = try event.modification(tag: .notes, notes: String(repeating: "é", count: 1024))
            fatalError("Oversized note accepted")
        } catch {}
        history.tag(event.id, with: .notes, notes: "Review gait")
        precondition(history.events[0].notes == "Review gait")
        history.tag(event.id, with: .mistake)
        precondition(history.events[0].lastTag == .mistake)
        precondition(history.events[0].notes == "Review gait")
        let nextStart = try blocks.prepare(button: button)
        blocks.commit(nextStart)
        history.record(button: button, transition: nextStart, at: time.addingTimeInterval(31))
        history.recordMarker(button: StudyButton(name: "Marker"), at: time)
        history.prune(at: time.addingTimeInterval(631))
        precondition(history.events.count == 1 && history.events[0].id == nextStart.eventID)
        precondition(history.overdue(at: time.addingTimeInterval(631))?.id == nextStart.eventID)
    }

    static func testTimelineMinimumWidths() {
        let now = Date(timeIntervalSince1970: 1000)
        func event(start: Double, end: Double?, isBlock: Bool = true) -> RunEvent {
            RunEvent(
                id: UUID(), buttonID: UUID(), name: "Short event", color: .green,
                isBlock: isBlock, start: now.addingTimeInterval(start),
                end: end.map { now.addingTimeInterval($0) }, scheduledEnd: nil
            )
        }
        for window in [30.0, 60, 120, 300, 600] {
            for block in [
                event(start: -0.1, end: 0),
                event(start: 0, end: nil),
                event(start: -window, end: -window + 0.1)
            ] {
                let span = block.plotSpan(now: now, window: window, width: 240)!
                precondition(span.upperBound - span.lowerBound >= 12)
                precondition(span.lowerBound >= 0 && span.upperBound <= 240)
            }
            let marker = event(start: 0, end: 0, isBlock: false)
            precondition(marker.plotSpan(now: now, window: window, width: 240) == 237...240)
        }
        let long = event(start: -120, end: 0)
        precondition(long.plotSpan(now: now, window: 600, width: 240) == 192...240)
        precondition(event(start: -700, end: -601).plotSpan(now: now, window: 600, width: 240) == nil)
        precondition(event(start: 1, end: nil).plotSpan(now: now, window: 600, width: 240) == nil)
        precondition(event(start: -700, end: nil).plotSpan(now: now, window: 600, width: 240) == 0...240)
    }
}
