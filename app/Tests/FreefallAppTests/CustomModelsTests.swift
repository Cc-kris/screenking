import Foundation
import Testing
@testable import FreefallApp

@Test func customModelsIsolateCredentialsAndValidateTheEndpoint() throws {
    let profile = CustomModels(url: " https://models.example/v1/ ", main: " planner ", aux: "judge").normalized
    #expect(profile.valid)
    #expect(profile.spec == "custom-responses:planner")
    #expect(profile.arguments == ["--custom-base-url", "https://models.example/v1", "--decider", "structured:custom-responses:judge"])
    let data = try JSONEncoder().encode(profile)
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
    #expect(Set(json.keys) == ["url", "vendor", "main", "aux"])
    #expect(try JSONDecoder().decode(CustomModels.self, from: data) == profile)
    #expect(CustomModels(url: "http://127.0.0.1:3425/v1").validURL)
    for url in ["ftp://example.org", "https://a:b@example.org", "https://a.org/?key=x",
                "https://example.org#fragment", "http://example.org", "https://a.org:99999"] {
        #expect(!CustomModels(url: url).validURL)
    }
}

@MainActor @Test func customSettingsSwitchBothModelsAndProtectSavedKey() {
    let state = onboardingState()
    state.keyIsSaved = { $0 == CustomModels.account }
    state.applyBrainSettings = {}
    state.custom = CustomModels(url: "https://models.example/v1", vendor: "custom-chat", main: "planner", aux: "judge")
    #expect(state.applyCustom(state.custom, key: "") == nil)
    #expect(state.providerSpec == "custom-chat:planner")
    #expect(state.brainArguments.contains("structured:custom-chat:judge"))
    #expect(state.recipients(includeLive: false).contains("models.example"))
    var changed = state.custom
    changed.url = "https://other.example/v1"
    #expect(state.applyCustom(changed, key: "") != nil)
    #expect(state.custom.url == "https://models.example/v1")
    state.chooseModel("OpenAI")
    #expect(!state.brainArguments.contains("--custom-base-url"))
    state.chooseModel("Custom")
    #expect(state.model == "planner")
    let reopened = AppState(store: state.defaults)
    #expect(reopened.provider == "Custom")
    #expect(reopened.brainProviderSpec == "custom-chat:planner")
    #expect(reopened.brainArguments.contains("structured:custom-chat:judge"))
    #expect(reopened.brainAccounts.contains(CustomModels.account))
}

@MainActor @Test func ownCustomBrainOnlyNeedsTheSelectedKeyWithLocalSpeech() {
    let state = onboardingState()
    state.provider = "Custom"
    state.custom = CustomModels(url: "https://models.example/v1", vendor: "custom-chat", main: "planner", aux: "judge")
    state.speechModel = "whisper:turbo"
    state.keyIsSaved = { _ in true }
    state.brainIsRunning = { true }
    state.brainReportsSpecs = [state.custom.spec, state.custom.deciderSpec]
    #expect(state.keyAccountsForBrain == [CustomModels.account])
    #expect(state.recipients(includeLive: false) == ["models.example"])
    state.brainReportsSpecs.append("gemini:other")
    #expect(state.recipients(includeLive: false) == ["models.example", "Google"])
    state.brainIsRunning = { false }
    #expect(state.recipients(includeLive: false).contains("custom-chat"))
}
