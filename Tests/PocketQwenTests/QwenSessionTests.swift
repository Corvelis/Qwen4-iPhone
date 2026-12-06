// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing
@testable import PocketQwen

private let textModel = URL(fileURLWithPath: "model.gguf")
private let photo = URL(fileURLWithPath: "photo.jpg")

@Test func modelFilesMustBeLocalAndDistinct() throws {
    #expect(throws: QwenSessionError.invalidModelFiles) {
        try QwenModelFiles(textShards: [])
    }
    #expect(throws: QwenSessionError.invalidModelFiles) {
        try QwenModelFiles(textShards: [textModel, textModel])
    }
    #expect(throws: QwenSessionError.invalidModelFiles) {
        try QwenModelFiles(textShards: [#require(URL(string: "https://example.com/model.gguf"))])
    }
    let model = try QwenModelFiles(textShards: [textModel])
    #expect(model.textShards == [textModel])
}

@Test func generationValidatesPhotoAndOptions() async throws {
    let session = QwenSession(model: try QwenModelFiles(textShards: [textModel]))
    await #expect(throws: QwenSessionError.emptyConversation) {
        try await session.generate([])
    }
    await #expect(throws: QwenSessionError.missingVisionProjector) {
        try await session.generate([.user("Describe this photo.", image: photo)])
    }
    await #expect(throws: QwenSessionError.multipleImages) {
        try await session.generate([
            .user("Describe the first photo.", image: photo),
            .user("Describe the second photo.", image: photo),
        ])
    }
    await #expect(throws: QwenSessionError.invalidOptions) {
        try await session.generate([.user("Hello")], options: .init(temperature: .nan))
    }
}

@Test func cancelledTaskStopsBeforeLoadingTheModel() async throws {
    let session = QwenSession(model: try QwenModelFiles(textShards: [textModel]))
    let task = Task {
        while !Task.isCancelled { await Task.yield() }
        try await session.prepare()
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    await session.release()
}

@Test func responseConvertsTimingsAndRetainsContextLength() throws {
    let response = try QwenResponse(text: "42", metrics: [
        "inputTokens": 55,
        "cachedTokens": 34,
        "outputTokens": 2,
        "context": 131072,
        "prefillMs": 350.0,
        "firstTokenMs": 450.0,
        "decodeMs": 500.0,
        "limitReached": false,
    ])
    #expect(response.text == "42")
    #expect(response.contextLength == 131072)
    #expect(response.prefillSeconds == 0.35)
    #expect(response.firstTokenSeconds == 0.45)
    #expect(response.decodeTokensPerSecond == 4)
}

#if targetEnvironment(simulator)
@Test func simulatorLoadsThePackageAndReportsThatInferenceRequiresAnIPhone() async throws {
    let session = QwenSession(model: try QwenModelFiles(textShards: [textModel]))
    do {
        try await session.prepare()
        Issue.record("The simulator should reject model loading.")
    } catch {
        #expect(error.localizedDescription.contains("physical iPhone"))
    }
}
#endif
