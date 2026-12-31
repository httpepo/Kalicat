import KalicoCore
import Testing

struct EngineErrorTests {
    @Test func aFailureIsExplainedInTheWordsOfTheEngine() {
        #expect(EngineError.failed(exitCode: 1, output: "Error: disk full").explanation == "Error: disk full")
        #expect(EngineError.failed(exitCode: 1, output: "").explanation == "O Kalicat parou sem dizer o motivo.")
    }

    @Test func theKindForTheLogLeavesPrivateTextOut() {
        let error = EngineError.failed(exitCode: 3, output: "#9 Acme: /Users/ana/Kalico/data/resumes/Acme.pdf")

        #expect(error.kind == "engine failed, exit 3")
        #expect(EngineError.binaryMissing(path: "/Users/ana/Kalico/job-engine").kind == "binary missing")
    }
}
