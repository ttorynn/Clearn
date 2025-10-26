//
//  AppDelegate.swift
//  Clearn
//
//  Created by Zahtec on 10/24/25.

import AppKit
import Cocoa
import CoreGraphics
import Darwin
import KeyboardShortcuts

class AppDelegate: NSObject, NSApplicationDelegate {
	private var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
	private var isRecording = false
	private let textRegex = try! NSRegularExpression(pattern: "^[ \t]*```[ \t]*(?:\r?\n)(.*?)(?:\r?\n)?^[ \t]*```[ \t]*", options: [.dotMatchesLineSeparators, .anchorsMatchLines, .caseInsensitive])
	private let bulletRegex = try! NSRegularExpression(pattern: "^[ \t]*-[ \t]+(.+(?:\r?\n(?![ \t]*- ).+)*)", options: [.anchorsMatchLines, .caseInsensitive])

	private let dictationManager = DictationManager()
	private let claudeManager = ClaudeManager()
	private let speechManager = SpeechManager()
	private var popupViewController: PopupViewController?
	private let screenCapturer = ScreenCapturer()

	func applicationDidFinishLaunching(_: Notification) {
		NSApp.setActivationPolicy(.accessory)

		// Request permissions
		self.dictationManager.requestPermissions()

		// Set up the menu bar item
		self.buildMenu()

		// Set up global hotkey
		self.setupHotkeyMonitor()
	}

	// Menu bar setup
	private func buildMenu() {
		let image = NSImage(systemSymbolName: "cursorarrow.click", accessibilityDescription: "cursorarrow.click")
		self.statusItem.button?.image = image

		let menu = NSMenu()
		menu.addItem(NSMenuItem(title: "Quit Clearn", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "Q"))

		self.statusItem.menu = menu
	}

	// Hotkey logic
	private func setupHotkeyMonitor() {
		KeyboardShortcuts.onKeyUp(for: .beginRecording, action: self.handleKeyUp)
		KeyboardShortcuts.onKeyDown(for: .beginRecording, action: self.handleKeyDown)
	}

	private func handleKeyDown() {
		guard !self.isRecording else { return }
		self.isRecording = true

		// Close any old popup and create a new one for this session.
		self.popupViewController?.close()
		self.popupViewController = PopupViewController()
		self.popupViewController?.show()

		do {
			try self.dictationManager.startRecording(
				onPartialResult: { [weak self] partialText in
					// Feed the live transcription to the popup
					DispatchQueue.main.async {
						self?.popupViewController?.update(state: .listening(partialText: partialText))
					}
				},
				onFinalResult: { [weak self] result in
					// When recording is done, process the final text
					DispatchQueue.main.async {
						self?.processFinalTranscription(result)
					}
				},
				errorOccurred: { [weak self] _ in
					self?.popupViewController?.close()
				}
			)
		} catch {
			self.popupViewController?.close()
		}
	}

	private func handleKeyUp() {
		guard self.isRecording else { return }
		self.isRecording = false

		self.dictationManager.stopAndFinalize()
	}

	private func processFinalTranscription(_ transcribedText: String) {
		guard !transcribedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			self.popupViewController?.close()
			return
		}

		self.fetchClaudeResponse(for: transcribedText)
	}

	private func fetchClaudeResponse(for prompt: String) {
		self.popupViewController?.update(state: .processing)

		self.claudeManager.sendPrompt(prompt: prompt) { result in
			DispatchQueue.main.async {
				switch result {
				case let .success(APIResponse):
					var response: String!

					for result in APIResponse.content {
						if result.type == "text" {
							response = result.text
						}
					}

					var instructions: [String] = []

					for match in self.textRegex.matches(in: response, options: [], range: NSRange(location: 0, length: response.utf16.count)) {
						var bullets: String

						if let r = Range(match.range(at: 1), in: response) {
							bullets = String(response[r])

							for match in self.bulletRegex.matches(in: bullets, range: NSRange(location: 0, length: bullets.utf16.count)) {
								if let r = Range(match.range(at: 1), in: bullets) {
									instructions.append(String(bullets[r]))
								}
							}
						}
					}

					if instructions.isEmpty {
						guard let popupViewController = self.popupViewController else { return }

						let displayText = response.replacingOccurrences(of: "```\n", with: "")
						popupViewController.update(state: .showingResult(fullText: displayText))

						self.speechManager.textToSpeech(text: displayText) { result in
							switch result {
							case let .success(data):
								self.speechManager.playAudio(data: data) {
									popupViewController.revealContinueHint()

									popupViewController.dismissTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: false) { _ in
										popupViewController.close()
									}
								}

							case let .failure(error):
								print("Error Occurred: \(error.localizedDescription)")
								self.popupViewController?.update(state: .showingResult(fullText: "Speech error occurred."))
							}
						}
					} else {
						self.progressThroughInstructions(instructions: instructions, aggregateString: "", index: 0)
					}
				case let .failure(error):
					print("Error Occurred: \(error.localizedDescription)")
					self.popupViewController?.update(state: .showingResult(fullText: "Claude API failed to respond."))
				}
			}
		}
	}

	private func progressThroughInstructions(instructions: [String], aggregateString: String, index: Int) {
		guard let popupViewController = self.popupViewController else { return }
		var aggregateString = aggregateString

		if index == instructions.count {
			popupViewController.update(state: .showingResult(fullText: "\(aggregateString)\nWould you like me to show you how to do this?"))

			self.speechManager.textToSpeech(text: "Would you like me to show you how to do this?") { result in
				switch result {
				case let .success(data):
					self.speechManager.playAudio(data: data) {
						popupViewController.revealShowMeButton {
							popupViewController.hideContinueHint()
							popupViewController.update(state: .processing)
							popupViewController.update(state: .showingResult(fullText: ""))
							self.controlComputer(instructions: instructions, aggregateString: "", index: 0)
						}
					}

				case let .failure(error):
					print("Error Occurred: \(error.localizedDescription)")
					popupViewController.update(state: .showingResult(fullText: "Speech error occurred."))
				}
			}
		} else {
			let step = instructions[index]
			let dispatchGroup = DispatchGroup()

			aggregateString += "• \(step)\n"
			popupViewController.update(state: .showingResult(fullText: aggregateString))

			dispatchGroup.enter()
			self.speechManager.textToSpeech(text: step) { result in
				switch result {
				case let .success(data):
					self.speechManager.playAudio(data: data) {
						dispatchGroup.leave()
					}

				case let .failure(error):
					print("Error Occurred: \(error.localizedDescription)")
					popupViewController.update(state: .showingResult(fullText: "Speech error occurred."))
				}
			}

			dispatchGroup.notify(queue: .global()) {
				self.progressThroughInstructions(instructions: instructions, aggregateString: aggregateString, index: index + 1)
			}
		}
	}

	struct Coordinate: Codable {
		let x: Int
		let y: Int
	}

	private func controlComputer(instructions: [String], aggregateString: String, index: Int) {
		guard let popupViewController = self.popupViewController else { return }

		if index == instructions.count {
			return
		}

		let step = instructions[index]
		let dispatchGroup = DispatchGroup()
		var coordinates: Coordinate?

		var aggregateString = aggregateString
		aggregateString += "• \(step)\n"

		dispatchGroup.enter()
		Task(name: "Image pipeline") {
			do {
				popupViewController.update(state: .processing)
				let capturedImage = try await self.screenCapturer.captureScreenshotOfMainDisplay()

				self.claudeManager.sendScreenshot(image: capturedImage, instruction: step) { result in
					switch result {
					case let .success(data):
						do {
							coordinates = try JSONDecoder().decode(Coordinate.self, from: data.content[1].text!.data(using: .utf8)!)
							dispatchGroup.leave()
						} catch {
							print(error)
							return
						}
					case let .failure(error):
						print("Error Occurred: \(error)")
						popupViewController.update(state: .showingResult(fullText: "Claude error occurred."))
					}
				}
			} catch {
				popupViewController.update(state: .showingResult(fullText: "Error with image pipeline."))
				print("Error: \(error)")
			}
		}

		dispatchGroup.notify(queue: .global()) {
			self.moveMouseCursor(on: NSScreen.main!, to: .init(x: coordinates!.x - 15, y: Int(Float(coordinates!.y) * Float(1.7))))
			self.clickMouseAtCurrentCursor()
			popupViewController.update(state: .showingResult(fullText: aggregateString))

			self.speechManager.textToSpeech(text: step) { result in
				switch result {
				case let .success(data):
					self.speechManager.playAudio(data: data) {
						DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
							self.controlComputer(instructions: instructions, aggregateString: aggregateString, index: index + 1)
						}
					}

				case let .failure(error):
					print("Error Occurred: \(error.localizedDescription)")
					popupViewController.update(state: .showingResult(fullText: "Speech error occurred."))
				}
			}
		}
	}

	private func moveMouseCursor(on screen: NSScreen, to pointFromBottomLeftInPoints: CGPoint) {
		let scale = screen.backingScaleFactor
		guard let displayIDNum = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
		let displayID = CGDirectDisplayID(displayIDNum.uint32Value)
		let displayBoundsPixels = CGDisplayBounds(displayID) // in pixels, top-left origin

		// Convert bottom-left points to top-left points, then to pixels
		let screenSizePoints = screen.frame.size
		let fromTopLeftPoints = CGPoint(
			x: pointFromBottomLeftInPoints.x,
			y: screenSizePoints.height - pointFromBottomLeftInPoints.y
		)
		let localPixels = CGPoint(x: fromTopLeftPoints.x * scale,
		                          y: fromTopLeftPoints.y * scale)

		let globalPixels = CGPoint(
			x: displayBoundsPixels.origin.x + localPixels.x,
			y: displayBoundsPixels.origin.y + localPixels.y
		)

		CGAssociateMouseAndMouseCursorPosition(1)
		CGWarpMouseCursorPosition(globalPixels)
	}

	private func clickMouseAtCurrentCursor() {
		// Current mouse location in global AppKit coordinates (bottom-left origin, points)
		let mousePointBL = NSEvent.mouseLocation

		// Find which screen contains the cursor (fall back to main screen)
		let screen = NSScreen.screens.first(where: { $0.frame.contains(mousePointBL) }) ?? NSScreen.main
		guard let targetScreen = screen else { return }

		// Convert to the target screen’s local coordinates (bottom-left origin, points)
		let localBLPoints = CGPoint(
			x: mousePointBL.x - targetScreen.frame.origin.x,
			y: mousePointBL.y - targetScreen.frame.origin.y
		)

		// Convert bottom-left points -> top-left points
		let fromTopLeftPoints = CGPoint(
			x: localBLPoints.x,
			y: targetScreen.frame.size.height - localBLPoints.y
		)

		// Points -> pixels using the screen’s scale
		let scale = targetScreen.backingScaleFactor
		let localPixels = CGPoint(
			x: fromTopLeftPoints.x * scale,
			y: fromTopLeftPoints.y * scale
		)

		// Get the display’s global pixel origin
		guard let displayIDNum = targetScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
		let displayID = CGDirectDisplayID(displayIDNum.uint32Value)
		let displayBoundsPixels = CGDisplayBounds(displayID) // pixels, top-left origin

		// Local pixels -> global pixels
		let globalPixels = CGPoint(
			x: displayBoundsPixels.origin.x + localPixels.x,
			y: displayBoundsPixels.origin.y + localPixels.y
		)

		// Post left mouse down/up at that location
		if let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: globalPixels, mouseButton: .left),
		   let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: globalPixels, mouseButton: .left)
		{
			down.post(tap: .cghidEventTap)
			// Small delay to simulate a real click
			usleep(10000)
			up.post(tap: .cghidEventTap)
		}
	}
}
