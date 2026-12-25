import Testing
@testable import ReCopy

@MainActor
struct TutorialModelTests {
    @Test func stepsOnlyEndInOrder() {
        let model = TutorialModel()
        model.openedHistory()
        model.pasted()
        #expect(model.step == .copy, "Nothing's copied yet")
        model.copied()
        #expect(model.step == .open)
        model.copied()
        #expect(model.step == .open)
        model.openedHistory()
        #expect(model.step == .paste)
        model.pasted()
        #expect(model.step == .done)
    }
}
