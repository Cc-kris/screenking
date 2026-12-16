import Foundation
import FreefallCore
import Testing
@testable import FreefallClient

@MainActor
@Test func continuousAudioNeedsLocalHandshakeAndStopsOnEscape() {
    let created = Envelope(type: EventType.sessionCreated, ts: 0,
                           data: ["session": "s", "brain": "freefall/0.2", "voice_local": true,
                                  "continuous_voice": "whisper:small"])
    let ack = Envelope(type: EventType.continuousState, ts: 0, data: ["on": true])
    let s = ClientSession(config: SessionConfig())
    var states: [Bool] = []
    s.events.continuousState = { states.append($0) }
    s.handle(created)
    s.requestContinuous(true)
    s.sendContinuousAudio(Data(count: 1920), seq: 1)
    #expect(s.connection.sentFrames == 0)
    s.handle(ack)
    s.sendContinuousAudio(Data(count: 1920), seq: 2)
    #expect(s.connection.sentFrames == 1)
    s.userInput(.killAll)
    s.handle(ack)
    s.sendContinuousAudio(Data(count: 1920), seq: 3)
    #expect(states == [true, false] && s.connection.sentFrames == 1)
    var remote = SessionConfig()
    remote.brainURL = URL(string: "wss://remote.example/v1/session")!
    let r = ClientSession(config: remote)
    r.handle(created)
    r.requestContinuous(true)
    r.handle(ack)
    r.sendContinuousAudio(Data(count: 1920), seq: 4)
    #expect(r.continuousModel == nil && r.connection.sentFrames == 0)
}
