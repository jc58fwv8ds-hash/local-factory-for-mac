import Foundation
import Testing
@testable import HarnessCore

struct BackgroundCallbackCheckTests {
    @Test func findsSystemCallbacksWithoutSendable() {
        let text = """
        @MainActor final class Listener {
            func start() {
                SFSpeechRecognizer.requestAuthorization { @Sendable status in }
                inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                }
                task = recognizer.recognitionTask(with: request) { [weak self] result, error in }
                // inputNode.installTap(onBus: 0) { buffer, _ in }
            }
        }
        """
        #expect(BackgroundCallbackCheck.findings(in: text) == [4, 6])
    }

    @Test func aClosureOpeningOnTheNextLineIsStillFound() {
        let text = """
        @MainActor final class Listener {
            func start() {
                task = recognizer.recognitionTask(with: request)
                { [weak self] result, error in }
            }
        }
        """
        #expect(BackgroundCallbackCheck.findings(in: text) == [3])
    }

    @Test func theOtherFourSystemCallsAreAlsoFound() {
        let text = """
        @MainActor final class Listener {
            func start() {
                AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in }
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in }
                UNUserNotificationCenter.current().setNotificationCategories([]) { [weak self] in }
                CNContactStore().requestAccess(for: .contacts) { [weak self] granted, error in }
                locationManager.requestPermission { [weak self] in }
            }
        }
        """
        #expect(BackgroundCallbackCheck.findings(in: text) == [3, 4, 5, 6, 7])
    }
}
