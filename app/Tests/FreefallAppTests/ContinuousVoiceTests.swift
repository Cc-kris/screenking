import Foundation
import FreefallClient
import FreefallCore
import Testing
@testable import FreefallApp

@MainActor
@Test func cloudSpeechSwitchDoesNotReuseAnotherProvidersModel() {
    let state = onboardingState()
    state.speechModel = ""
    state.speechCloudProvider = "openai"
    state.speechCloudModel = "my-transcriber"
    state.speechCloudProvider = "gemini"
    #expect(state.brainArguments.contains("gemini:gemini-3.5-flash-lite"))
    #expect(state.brainAccounts.contains("GEMINI_API_KEY"))
    state.speechCloudProvider = "openai"
    #expect(state.brainArguments.contains("openai:my-transcriber"))
    state.speechModel = "whisper:turbo"
    #expect(state.brainArguments.contains("whisper:turbo"))
    #expect(!state.brainArguments.contains("openai:my-transcriber"))
}

@MainActor
@Test func continuousVoiceRequiresLocalModelAndConsent() {
    let state = onboardingState()
    state.setContinuousVoice(true)
    #expect(!state.wantsContinuous && !state.continuousVoice)
    state.speechModel = "whisper:small"
    state.brainURL = "wss://remote.example/v1/session"
    state.setContinuousVoice(true)
    #expect(!state.wantsContinuous && state.session == nil)
    state.brainURL = Freefall.defaultBrainURL
    state.consent = Disclosure.Consent(accepted: [])
    state.setContinuousVoice(true)
    #expect(state.needsDisclosure && !state.wantsContinuous && state.session == nil)
}

@MainActor
@Test func continuousVoicePendingConnectionCanBeCancelled() {
    let state = onboardingState()
    state.speechModel = "whisper:small"
    state.status = .connecting
    state.setContinuousVoice(true)
    #expect(state.wantsContinuous && !state.menuBarActivity.microphoneOpen)
    state.stop()
    #expect(!state.wantsContinuous && !state.continuousVoice)
    state.setContinuousVoice(true)
    state.speechModel = ""
    #expect(!state.wantsContinuous && !state.continuousVoice)
}

@MainActor
@Test func continuousVoiceFailsClosedOnOlderBrainOrConnectionFailure() {
    let state = onboardingState()
    state.speechModel = "whisper:small"
    state.session = ClientSession(config: SessionConfig())
    state.status = .connected
    state.brainReportsVoiceLocal = true
    state.setContinuousVoice(true)
    #expect(!state.wantsContinuous && state.continuousNote != nil)
    state.status = .off
    state.autoStartBrain = true
    state.ensureBrain = { _, done in done(.failed("offline")) }
    state.setContinuousVoice(true)
    #expect(state.status == .unreachable("offline"))
    #expect(!state.wantsContinuous && !state.menuBarActivity.microphoneOpen)
}
