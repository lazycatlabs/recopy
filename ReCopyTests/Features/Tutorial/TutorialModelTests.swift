import Testing
@testable import ReCopy

@MainActor
struct TutorialModelTests {
    @Test func stepsOnlyEndInOrder() {
        let model = TutorialModel()
        model.openedHistory()
        model.fieldChanged(from: "", to: "pasted")
        #expect(model.step == .copy, "Nothing's copied yet")
        model.copied()
        #expect(model.step == .open)
        model.copied()
        #expect(model.step == .open)
        model.openedHistory()
        #expect(model.step == .paste)
        model.fieldChanged(from: "", to: "pasted")
        #expect(model.step == .done)
    }

    @Test func typingIsNotPasting() {
        let model = TutorialModel()
        model.copied()
        model.openedHistory()
        model.fieldChanged(from: "", to: "a")
        model.fieldChanged(from: "ab", to: "")
        #expect(model.step == .paste)
    }
}
