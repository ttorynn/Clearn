//
//  DictationManager.swift
//  VoiceApp
//
//  Created by Zahtec on 10/24/25.
//
// SpeechManager.swift

import AVFoundation
import Foundation
import Speech

class DictationManager {
	// MARK: Private properties
	private let audioEngine = AVAudioEngine()
	private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
	private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
	private var recognitionTask: SFSpeechRecognitionTask?
	private var isTranscribing = false

	// MARK: Permissions
	// Request both Speech Recognition and Microphone permissions
	func requestPermissions() {
		SFSpeechRecognizer.requestAuthorization { _ in }

		// macOS microphone permission via AVCaptureDevice
		AVCaptureDevice.requestAccess(for: .audio) { _ in }
	}

	func startRecording(onPartialResult: @escaping (String) -> Void,
	                    onFinalResult: @escaping (String) -> Void,
	                    errorOccurred: @escaping (String) -> Void) throws
	{
		guard !self.isTranscribing else { return }
		guard let speechRecognizer = speechRecognizer, speechRecognizer.isAvailable else {
			throw NSError(domain: "SpeechTranscriber", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech recognizer is not available."])
		}

		// Cancel any previous task cleanly
		self.cancelRecognition()

		let request = SFSpeechAudioBufferRecognitionRequest()
		request.shouldReportPartialResults = true
		request.taskHint = .dictation
		request.requiresOnDeviceRecognition = false

		self.recognitionRequest = request

		self.recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
			guard let self = self else { return }

			if let error = error {
				// On error, cancel and clean up
				self.cancelRecognition()
				errorOccurred(error.localizedDescription)
				return
			}

			guard let result = result else { return }

			let text = result.bestTranscription.formattedString

			if result.isFinal {
				onFinalResult(text)
				// Final result arrived – clean up without canceling
				self.cleanupAfterFinal()
			} else {
				onPartialResult(text)
			}
		}

		// Configure audio engine and begin capturing mic input
		let inputNode = self.audioEngine.inputNode
		let recordingFormat = inputNode.outputFormat(forBus: 0)

		inputNode.removeTap(onBus: 0)
		inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
			self?.recognitionRequest?.append(buffer)
		}

		self.audioEngine.prepare()
		try self.audioEngine.start()
		self.isTranscribing = true
	}

	// Call this when the user is done speaking and you want a final result.
	func stopAndFinalize() {
		guard self.isTranscribing else { return }
		self.isTranscribing = false

		// End audio so the recognizer can produce a final result.
		self.recognitionRequest?.endAudio()

		// Stop feeding audio; do NOT cancel the task here.
		if self.audioEngine.isRunning {
			self.audioEngine.stop()
		}
		self.audioEngine.inputNode.removeTap(onBus: 0)
	}

	// Use this when you truly want to abort (e.g., before starting a new task or on error).
	func cancelRecognition() {
		self.isTranscribing = false

		self.recognitionRequest?.endAudio() // optional; safe to call
		self.recognitionTask?.cancel()

		self.recognitionTask = nil
		self.recognitionRequest = nil

		if self.audioEngine.isRunning {
			self.audioEngine.stop()
		}
		self.audioEngine.inputNode.removeTap(onBus: 0)
	}

	// Internal: cleanup after a final result without canceling
	private func cleanupAfterFinal() {
		self.recognitionTask = nil
		self.recognitionRequest = nil

		if self.audioEngine.isRunning {
			self.audioEngine.stop()
		}
		self.audioEngine.inputNode.removeTap(onBus: 0)
		self.isTranscribing = false
	}
}
