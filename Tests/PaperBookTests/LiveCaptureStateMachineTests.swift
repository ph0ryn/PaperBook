@testable import PaperBook
import Testing

struct LiveCaptureStateMachineTests {
    @Test func `no document returns the workflow to searching`() throws {
        var machine = try LiveCaptureStateMachine(parameters: makeParameters())

        machine.handle(.start)
        let generation = machine.currentGeneration
        let command = machine.handle(
            .analysis(
                LiveCaptureAnalysisSample(
                    generation: generation,
                    observedAtMilliseconds: 100,
                    result: .noDocument,
                ),
            ),
        )

        #expect(command == nil)
        #expect(machine.state == .searching)
        #expect(machine.qualifyingSampleCount == 0)
        #expect(machine.latestAnalysisResult == .noDocument)
    }

    @Test func `moving or poor quality breaks the qualifying sequence`() throws {
        let parameters = try makeParameters(
            minimumConsecutiveQualifyingSamples: 2,
        )
        var machine = LiveCaptureStateMachine(parameters: parameters)
        let readyObservation = try makeObservation()
        let adjustingObservation = try makeObservation(
            sharpness: 0.2,
            cornerMotion: 0.2,
            areaChangeRatio: 0.2,
            intersectionOverUnion: 0.5,
        )
        let adjusting = LiveCaptureAnalysisResult.classify(
            observation: adjustingObservation,
            using: parameters,
        )

        machine.handle(.start)
        let generation = machine.currentGeneration
        #expect(
            machine.handle(
                sample(
                    generation: generation,
                    time: 100,
                    result: .ready(observation: readyObservation),
                ),
            ) == nil,
        )
        #expect(machine.state == .stabilizing)
        #expect(machine.qualifyingSampleCount == 1)

        #expect(
            machine.handle(
                sample(
                    generation: generation,
                    time: 200,
                    result: adjusting,
                ),
            ) == nil,
        )
        #expect(machine.state == .adjusting)
        #expect(machine.qualifyingSampleCount == 0)

        #expect(
            machine.handle(
                sample(
                    generation: generation,
                    time: 300,
                    result: .ready(observation: readyObservation),
                ),
            ) == nil,
        )
        #expect(machine.state == .stabilizing)
    }

    @Test func `consecutive ready samples issue exactly one capture`() throws {
        let parameters = try makeParameters(
            minimumConsecutiveQualifyingSamples: 3,
            minimumStableDurationMilliseconds: 500,
        )
        var machine = LiveCaptureStateMachine(parameters: parameters)
        let ready = try LiveCaptureAnalysisResult.ready(
            observation: makeObservation(),
        )

        machine.handle(.start)
        let generation = machine.currentGeneration
        #expect(machine.handle(sample(generation: generation, time: 100, result: ready)) == nil)
        #expect(machine.handle(sample(generation: generation, time: 200, result: ready)) == nil)
        #expect(machine.handle(sample(generation: generation, time: 300, result: ready)) == nil)
        #expect(
            machine.handle(
                sample(generation: generation, time: 600, result: ready),
            ) == .captureOriginal(generation: generation),
        )
        #expect(machine.state == .captureRequested)
        #expect(
            machine.handle(
                sample(generation: generation, time: 700, result: ready),
            ) == nil,
        )
        #expect(machine.state == .captureRequested)
    }

    @Test func `stable duration cannot trigger before the sample threshold`() throws {
        let parameters = try makeParameters(
            minimumConsecutiveQualifyingSamples: 3,
            minimumStableDurationMilliseconds: 500,
        )
        var machine = LiveCaptureStateMachine(parameters: parameters)
        let ready = try LiveCaptureAnalysisResult.ready(
            observation: makeObservation(),
        )

        machine.handle(.start)
        let generation = machine.currentGeneration
        #expect(
            machine.handle(
                sample(generation: generation, time: 1000, result: ready),
            ) == nil,
        )
        #expect(
            machine.handle(
                sample(generation: generation, time: 1500, result: ready),
            ) == nil,
        )
        #expect(
            machine.handle(
                sample(generation: generation, time: 1600, result: ready),
            ) == .captureOriginal(generation: generation),
        )
    }

    @Test func `analysis from an old generation is ignored`() throws {
        var machine = try LiveCaptureStateMachine(
            parameters: makeParameters(
                minimumConsecutiveQualifyingSamples: 1,
                minimumStableDurationMilliseconds: 1,
            ),
        )
        let ready = try LiveCaptureAnalysisResult.ready(
            observation: makeObservation(),
        )

        machine.handle(.start)
        let staleGeneration = machine.currentGeneration
        machine.handle(.pause)
        machine.handle(.resume)
        let currentGeneration = machine.currentGeneration

        #expect(currentGeneration != staleGeneration)
        #expect(
            machine.handle(
                sample(
                    generation: staleGeneration,
                    time: 100,
                    result: ready,
                ),
            ) == nil,
        )
        #expect(machine.state == .searching)
        #expect(machine.qualifyingSampleCount == 0)
        #expect(
            machine.handle(
                sample(
                    generation: currentGeneration,
                    time: 100,
                    result: ready,
                ),
            ) == nil,
        )
        #expect(
            machine.handle(
                sample(
                    generation: currentGeneration,
                    time: 101,
                    result: ready,
                ),
            ) == .captureOriginal(generation: currentGeneration),
        )
    }

    @Test func `durable commit is the only path to waiting for change`() throws {
        var machine = try captureRequestedMachine()
        let generation = machine.currentGeneration

        machine.handle(.durableCommitSucceeded(generation: generation))
        #expect(machine.state == .captureRequested)

        machine.handle(.photoCaptured(generation: generation))
        #expect(machine.state == .savingOriginal)

        machine.handle(.durableCommitSucceeded(generation: generation))
        #expect(machine.state == .waitingForChange)

        let command = try machine.handle(
            sample(
                generation: generation,
                time: 1000,
                result: .ready(observation: makeObservation()),
            ),
        )
        #expect(command == nil)
        #expect(machine.state == .waitingForChange)
    }

    @Test func `confirmed page change rearms a fresh capture generation`() throws {
        var machine = try captureRequestedMachine()
        let capturedGeneration = machine.currentGeneration
        machine.handle(.photoCaptured(generation: capturedGeneration))
        machine.handle(.durableCommitSucceeded(generation: capturedGeneration))
        #expect(machine.state == .waitingForChange)

        machine.handle(
            .pageChangeConfirmed(generation: capturedGeneration),
        )

        #expect(machine.state == .searching)
        #expect(machine.currentGeneration != capturedGeneration)
        #expect(machine.latestAnalysisResult == nil)
        #expect(machine.qualifyingSampleCount == 0)
    }

    @Test func `page change cannot rearm before save or from a stale generation`() throws {
        var machine = try captureRequestedMachine()
        let capturedGeneration = machine.currentGeneration

        machine.handle(
            .pageChangeConfirmed(generation: capturedGeneration),
        )
        #expect(machine.state == .captureRequested)

        machine.handle(.photoCaptured(generation: capturedGeneration))
        machine.handle(.durableCommitSucceeded(generation: capturedGeneration))
        machine.handle(.pause)
        machine.handle(.resume)
        let resumedGeneration = machine.currentGeneration
        #expect(machine.state == .waitingForChange)

        machine.handle(
            .pageChangeConfirmed(generation: capturedGeneration),
        )
        #expect(machine.state == .waitingForChange)
        #expect(machine.currentGeneration == resumedGeneration)
    }

    @Test func `a duplicate candidate returns to the page change lock`() throws {
        var machine = try captureRequestedMachine()
        let firstGeneration = machine.currentGeneration
        machine.handle(.photoCaptured(generation: firstGeneration))
        machine.handle(.durableCommitSucceeded(generation: firstGeneration))
        machine.handle(.pageChangeConfirmed(generation: firstGeneration))
        let nextGeneration = machine.currentGeneration

        let ready = try LiveCaptureAnalysisResult.ready(
            observation: makeObservation(),
        )
        #expect(
            try machine.handle(
                sample(
                    generation: nextGeneration,
                    time: 1000,
                    result: ready,
                ),
            ) == nil,
        )
        #expect(
            try machine.handle(
                sample(
                    generation: nextGeneration,
                    time: 1001,
                    result: ready,
                ),
            ) == .captureOriginal(generation: nextGeneration),
        )

        machine.handle(
            .captureCandidateRejected(generation: nextGeneration),
        )

        #expect(machine.state == .waitingForChange)
        #expect(machine.currentGeneration == nextGeneration)
    }

    @Test func `photo failure is terminal for the bounded slice`() throws {
        var machine = try captureRequestedMachine()
        let generation = machine.currentGeneration

        machine.handle(
            .photoCaptureFailed(
                generation: generation,
                detail: "The photo output did not return image data.",
            ),
        )

        #expect(
            machine.state == .captureFailed(
                detail: "The photo output did not return image data.",
            ),
        )
        #expect(
            try machine.handle(
                sample(
                    generation: generation,
                    time: 1000,
                    result: .ready(observation: makeObservation()),
                ),
            ) == nil,
        )
        #expect(
            machine.state == .captureFailed(
                detail: "The photo output did not return image data.",
            ),
        )

        machine.handle(.captureRetryRequested)
        #expect(machine.state == .searching)
        #expect(machine.currentGeneration != generation)
    }

    @Test func `durable save failure pauses storage without completing`() throws {
        var machine = try captureRequestedMachine()
        let generation = machine.currentGeneration
        machine.handle(.photoCaptured(generation: generation))

        machine.handle(
            .durableCommitFailed(
                generation: generation,
                detail: "The library volume is unavailable.",
            ),
        )

        #expect(machine.state == .storagePaused)
        #expect(
            machine.storageFailureDetail
                == "The library volume is unavailable.",
        )
        #expect(
            try machine.handle(
                sample(
                    generation: generation,
                    time: 1000,
                    result: .ready(observation: makeObservation()),
                ),
            ) == nil,
        )
    }

    @Test func `pause resume and stop invalidate in-flight analysis`() throws {
        var machine = try LiveCaptureStateMachine(parameters: makeParameters())
        machine.handle(.start)
        let initialGeneration = machine.currentGeneration

        machine.handle(.pause)
        #expect(machine.state == .paused)
        #expect(machine.currentGeneration != initialGeneration)

        machine.handle(.resume)
        let resumedGeneration = machine.currentGeneration
        #expect(machine.state == .searching)

        machine.handle(.stop)
        #expect(machine.state == .stopped)
        #expect(machine.currentGeneration != resumedGeneration)
        #expect(
            try machine.handle(
                sample(
                    generation: resumedGeneration,
                    time: 100,
                    result: .ready(observation: makeObservation()),
                ),
            ) == nil,
        )
        #expect(machine.state == .stopped)
    }
}

private func sample(
    generation: UInt64,
    time: UInt64,
    result: LiveCaptureAnalysisResult,
) -> LiveCaptureEvent {
    .analysis(
        LiveCaptureAnalysisSample(
            generation: generation,
            observedAtMilliseconds: time,
            result: result,
        ),
    )
}

private func captureRequestedMachine() throws -> LiveCaptureStateMachine {
    var machine = try LiveCaptureStateMachine(
        parameters: makeParameters(
            minimumConsecutiveQualifyingSamples: 1,
            minimumStableDurationMilliseconds: 1,
        ),
    )
    machine.handle(.start)
    let generation = machine.currentGeneration
    #expect(
        try machine.handle(
            sample(
                generation: generation,
                time: 100,
                result: .ready(observation: makeObservation()),
            ),
        ) == nil,
    )
    let command = try machine.handle(
        sample(
            generation: generation,
            time: 101,
            result: .ready(observation: makeObservation()),
        ),
    )
    #expect(command == .captureOriginal(generation: generation))
    return machine
}
