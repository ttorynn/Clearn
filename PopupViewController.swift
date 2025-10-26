//
//  PopupViewController.swift
//  VoiceApp
//
//  Created by Zahtec on 10/24/25.
//

import Cocoa
import QuartzCore

class PopupViewController {
	enum PopupState {
		case listening(partialText: String)
		case processing
		case showingResult(fullText: String)
	}

	private var window: NSPanel?
	private var visualEffectView: NSVisualEffectView!
	private var statusLabel: NSTextField!
	private var mainTextField: NSTextField!
	private var closeButton: NSButton!
	private var scrollView: NSScrollView!
	private var closeBackgroundView: NSView!

	private var awaitingFirstStream = true
	private var isTranscribing = false

	private let initialWindowWidth: CGFloat = 320
	private let initialWindowHeight: CGFloat = 56
	private let maxWindowHeight: CGFloat = 480
	private let contentInsets = NSEdgeInsets(top: 12, left: 16, bottom: 10, right: 16)
	private let headerSpacing: CGFloat = 12 // spacing between status label and text area

	private let hintTopSpacing: CGFloat = 8
	private var continueHintContainer: NSVisualEffectView!
	private var continueHintStack: NSStackView!
	private var continueHintCollapsedConstraint: NSLayoutConstraint!

	private var bottomAccessoryStack: NSStackView!
	private var showMeContainer: NSVisualEffectView!
	private var showMeButton: NSButton!
	private var showMeCollapsedConstraint: NSLayoutConstraint!

	private var handleShowMeTapped: (() -> Void)?

	private let fadeDuration: TimeInterval = 0.20
	var dismissTimer: Timer?

	func show() {
		self.runOnMain {
			self.setupWindow()
			self.setupUI()
			self.awaitingFirstStream = true
			self.isTranscribing = true
			self.update(state: .listening(partialText: "…"))

			self.fadeInWindow()
		}
	}

	func update(state: PopupState) {
		self.runOnMain {
			guard let _ = self.window else { return }

			self.dismissTimer?.invalidate()

			switch state {
			case let .listening(partialText):
				self.statusLabel.stringValue = "Listening…"
				self.startPulse()

				if self.isFirstRealStreamText(partialText) {
					self.awaitingFirstStream = false
					self.showTranscriptionArea(with: partialText)
					self.resizeToFitContent()
				} else if !self.awaitingFirstStream {
					self.mainTextField.stringValue = partialText
					self.resizeToFitContent()
				}

			case .processing:
				self.startPulse()
				self.statusLabel.stringValue = "Thinking…"

				if !self.awaitingFirstStream {
					self.resizeToFitContent()
				}

			case let .showingResult(fullText):
				self.stopPulse()
				self.scrollView.isHidden = false

				self.statusLabel.stringValue = "Clearn Help"
				self.showTranscriptionArea(with: fullText)
				self.mainTextField.stringValue = fullText

				self.dismissTimer?.invalidate()
				self.resizeToFitContent()
			}
		}
	}

	func close() {
		self.runOnMain {
			guard let _ = self.window else {
				self.isTranscribing = false
				return
			}

			self.stopPulse()
			self.dismissTimer?.invalidate()

			self.fadeOutAndOrderOut { [weak self] in
				guard let self = self else { return }
				self.window = nil
				self.isTranscribing = false
				self.visualEffectView = nil
				self.statusLabel = nil
				self.mainTextField = nil
				self.scrollView = nil

				self.continueHintContainer = nil
				self.showMeContainer = nil
				self.bottomAccessoryStack = nil
			}
		}
	}

	// MARK: Public revealers for bottom accessories

	func revealContinueHint() {
		self.runOnMain {
			guard let _ = self.window else { return }
			// Show hint, hide button
			self.bottomAccessoryStack.isHidden = false

			self.showMeCollapsedConstraint.isActive = true
			self.showMeContainer.isHidden = true

			self.continueHintCollapsedConstraint.isActive = false
			self.continueHintContainer.isHidden = false

			self.resizeToFitContent()
		}
	}

	func hideContinueHint() {
		self.runOnMain {
			guard let _ = self.window else { return }
			// Show hint, hide button
			self.bottomAccessoryStack.isHidden = true

			self.showMeCollapsedConstraint.isActive = true
			self.showMeContainer.isHidden = true

			self.continueHintCollapsedConstraint.isActive = true
			self.continueHintContainer.isHidden = true

			self.resizeToFitContent()
		}
	}

	func revealShowMeButton(action: @escaping () -> Void) {
		self.handleShowMeTapped = action

		self.runOnMain {
			guard let _ = self.window else { return }
			// Show button, hide hint
			self.bottomAccessoryStack.isHidden = false

			self.continueHintCollapsedConstraint.isActive = true
			self.continueHintContainer.isHidden = true

			self.showMeCollapsedConstraint.isActive = false
			self.showMeContainer.isHidden = false

			self.resizeToFitContent()
		}
	}

	// MARK: Setup

	private func setupWindow() {
		let windowSize = NSSize(width: initialWindowWidth, height: initialWindowHeight)
		guard let screenFrame = NSScreen.main?.visibleFrame else { return }
		let xPos = screenFrame.maxX - windowSize.width - 10
		let yPos = screenFrame.maxY - windowSize.height - 10
		let windowRect = NSRect(x: xPos, y: yPos, width: windowSize.width, height: windowSize.height)

		let panel = NSPanel(contentRect: windowRect,
		                    styleMask: [.borderless, .nonactivatingPanel],
		                    backing: .buffered,
		                    defer: false)
		panel.isFloatingPanel = true
		panel.level = .floating
		panel.backgroundColor = .clear
		panel.isOpaque = false
		panel.hidesOnDeactivate = false
		panel.collectionBehavior = [.canJoinAllSpaces, .transient]

		panel.alphaValue = 0.0

		self.window = panel
		self.window?.orderFront(nil)
	}

	private func setupUI() {
		guard let contentView = window?.contentView else { return }

		self.visualEffectView = NSVisualEffectView(frame: contentView.bounds)
		self.visualEffectView.material = .hudWindow
		self.visualEffectView.blendingMode = .withinWindow
		self.visualEffectView.state = .active
		self.visualEffectView.autoresizingMask = [.width, .height]
		self.visualEffectView.wantsLayer = true
		self.visualEffectView.layer?.cornerRadius = 16.0
		contentView.addSubview(self.visualEffectView)

		self.statusLabel = NSTextField(labelWithString: "Listening…")
		self.statusLabel.translatesAutoresizingMaskIntoConstraints = false
		self.statusLabel.font = .systemFont(ofSize: 14, weight: .semibold)
		self.statusLabel.textColor = .secondaryLabelColor
		self.statusLabel.wantsLayer = true
		contentView.addSubview(self.statusLabel)

		self.closeButton = NSButton()
		self.closeButton.translatesAutoresizingMaskIntoConstraints = false
		self.closeButton.bezelStyle = .circular
		self.closeButton.isBordered = false
		self.closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")
		self.closeButton.imageScaling = .scaleProportionallyDown
		self.closeButton.contentTintColor = .secondaryLabelColor
		self.closeButton.focusRingType = .none
		self.closeButton.toolTip = "Close"
		self.closeButton.wantsLayer = true
		self.closeButton.layer?.cornerRadius = 10
		self.closeButton.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.10).cgColor
		self.closeButton.target = self
		self.closeButton.action = #selector(self.handleCloseButton)
		contentView.addSubview(self.closeButton)

		self.closeBackgroundView = NSView()
		self.closeBackgroundView.translatesAutoresizingMaskIntoConstraints = false
		self.closeBackgroundView.wantsLayer = true
		self.closeBackgroundView.layer?.cornerRadius = 12
		self.closeBackgroundView.layer?.backgroundColor = NSColor.clear.cgColor
		self.closeBackgroundView.layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.25).cgColor
		self.closeBackgroundView.layer?.borderWidth = 1
		contentView.addSubview(self.closeBackgroundView, positioned: .below, relativeTo: self.closeButton)

		self.mainTextField = NSTextField(wrappingLabelWithString: "")
		self.mainTextField.translatesAutoresizingMaskIntoConstraints = false
		self.mainTextField.isBezeled = false
		self.mainTextField.drawsBackground = false
		self.mainTextField.isEditable = false
		self.mainTextField.isSelectable = false
		self.mainTextField.lineBreakMode = .byWordWrapping
		self.mainTextField.font = .systemFont(ofSize: 15)
		self.mainTextField.textColor = .labelColor

		self.scrollView = NSScrollView()
		self.scrollView.translatesAutoresizingMaskIntoConstraints = false
		self.scrollView.drawsBackground = false
		self.scrollView.borderType = .noBorder
		self.scrollView.hasVerticalScroller = false
		self.scrollView.hasHorizontalScroller = false
		self.scrollView.scrollerStyle = .overlay
		self.scrollView.documentView = self.mainTextField
		contentView.addSubview(self.scrollView)
		self.scrollView.isHidden = true

		// Bottom accessory stack
		self.bottomAccessoryStack = NSStackView()
		self.bottomAccessoryStack.translatesAutoresizingMaskIntoConstraints = false
		self.bottomAccessoryStack.orientation = .vertical
		self.bottomAccessoryStack.alignment = .leading
		self.bottomAccessoryStack.spacing = 8
		self.bottomAccessoryStack.setContentHuggingPriority(.required, for: .vertical)
		self.bottomAccessoryStack.isHidden = true
		contentView.addSubview(self.bottomAccessoryStack)

		// Continue hint container
		self.continueHintContainer = NSVisualEffectView()
		self.continueHintContainer.translatesAutoresizingMaskIntoConstraints = false
		self.continueHintContainer.material = .hudWindow
		self.continueHintContainer.blendingMode = .withinWindow
		self.continueHintContainer.state = .active
		self.continueHintContainer.wantsLayer = true
		self.continueHintContainer.layer?.cornerRadius = 10
		self.continueHintContainer.layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.20).cgColor

		self.continueHintStack = NSStackView()
		self.continueHintStack.translatesAutoresizingMaskIntoConstraints = false
		self.continueHintStack.orientation = .horizontal
		self.continueHintStack.alignment = .centerY
		self.continueHintStack.spacing = 6

		let holdLabel = NSTextField(labelWithString: "Hold")
		holdLabel.font = .systemFont(ofSize: 12, weight: .medium)
		holdLabel.textColor = .secondaryLabelColor

		let ctrlIcon = KeyIcon.control()
		let lIcon = KeyIcon.letter("L")

		let toContinueLabel = NSTextField(labelWithString: "to continue")
		toContinueLabel.font = .systemFont(ofSize: 12, weight: .medium)
		toContinueLabel.textColor = .secondaryLabelColor

		self.continueHintStack.addArrangedSubview(holdLabel)
		self.continueHintStack.addArrangedSubview(ctrlIcon)
		self.continueHintStack.addArrangedSubview(lIcon)
		self.continueHintStack.addArrangedSubview(toContinueLabel)

		self.continueHintContainer.addSubview(self.continueHintStack)
		NSLayoutConstraint.activate([
			self.continueHintStack.topAnchor.constraint(equalTo: self.continueHintContainer.topAnchor),
			self.continueHintStack.bottomAnchor.constraint(equalTo: self.continueHintContainer.bottomAnchor),
			self.continueHintStack.leadingAnchor.constraint(equalTo: self.continueHintContainer.leadingAnchor),
			self.continueHintStack.trailingAnchor.constraint(equalTo: self.continueHintContainer.trailingAnchor),
		])

		self.continueHintCollapsedConstraint = self.continueHintContainer.heightAnchor.constraint(equalToConstant: 0)
		self.continueHintCollapsedConstraint.isActive = true
		self.continueHintContainer.isHidden = true

		// “Show me” container
		self.showMeContainer = NSVisualEffectView()
		self.showMeContainer.material = .menu // Try .popover or .hudWindow for different looks
		self.showMeContainer.blendingMode = .withinWindow
		self.showMeContainer.state = .active
		self.showMeContainer.wantsLayer = true
		self.showMeContainer.layer?.cornerRadius = 12
		self.showMeContainer.layer?.masksToBounds = true
		self.showMeContainer.layer?.borderWidth = 1
		self.showMeContainer.layer?.borderColor = NSColor.separatorColor.cgColor
		self.showMeContainer.alphaValue = 0.95 // Slight transparency for a frosted look

		self.showMeButton = NSButton(title: "Show me", target: self, action: #selector(self.showMeTappedProxy))
		self.showMeButton.translatesAutoresizingMaskIntoConstraints = false
		self.showMeButton.isBordered = false
		self.showMeButton.focusRingType = .none
		self.showMeButton.contentTintColor = .labelColor
		self.showMeButton.wantsLayer = true
		self.showMeButton.layer?.cornerRadius = 8
		self.showMeButton.layer?.backgroundColor = NSColor.clear.cgColor

		self.showMeContainer.translatesAutoresizingMaskIntoConstraints = false
		self.showMeButton.translatesAutoresizingMaskIntoConstraints = false
		self.showMeButton.setContentHuggingPriority(.required, for: .vertical)
		self.showMeButton.setContentCompressionResistancePriority(.required, for: .vertical)

		self.showMeContainer.addSubview(self.showMeButton)
		NSLayoutConstraint.activate([
			self.showMeButton.topAnchor.constraint(equalTo: self.showMeContainer.topAnchor, constant: 8),
			self.showMeButton.bottomAnchor.constraint(equalTo: self.showMeContainer.bottomAnchor, constant: -8),
			self.showMeButton.leadingAnchor.constraint(equalTo: self.showMeContainer.leadingAnchor, constant: 12),
			self.showMeButton.trailingAnchor.constraint(equalTo: self.showMeContainer.trailingAnchor, constant: -12),
		])

		self.showMeCollapsedConstraint = self.showMeContainer.heightAnchor.constraint(equalToConstant: 0)
		self.showMeCollapsedConstraint.isActive = true
		self.showMeContainer.isHidden = true

		// Add accessories into stack
		self.bottomAccessoryStack.addArrangedSubview(self.continueHintContainer)
		self.bottomAccessoryStack.addArrangedSubview(self.showMeContainer)

		// Constraints
		NSLayoutConstraint.activate([
			self.statusLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: self.contentInsets.top + 2.5),
			self.statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: self.contentInsets.left),
			self.statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -self.contentInsets.right),

			self.scrollView.topAnchor.constraint(equalTo: self.statusLabel.bottomAnchor, constant: self.headerSpacing),
			self.scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: self.contentInsets.left),
			self.scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -self.contentInsets.right),
			self.scrollView.bottomAnchor.constraint(equalTo: self.bottomAccessoryStack.topAnchor, constant: -self.hintTopSpacing),

			self.mainTextField.topAnchor.constraint(equalTo: self.scrollView.topAnchor),
			self.mainTextField.leadingAnchor.constraint(equalTo: self.scrollView.leadingAnchor),
			self.mainTextField.trailingAnchor.constraint(equalTo: self.scrollView.trailingAnchor),
			self.mainTextField.bottomAnchor.constraint(equalTo: self.scrollView.bottomAnchor),
			self.mainTextField.widthAnchor.constraint(equalTo: self.scrollView.widthAnchor),

			self.bottomAccessoryStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: self.contentInsets.left),
			self.bottomAccessoryStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -self.contentInsets.right),
			self.bottomAccessoryStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -self.contentInsets.bottom),

			self.closeButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: self.contentInsets.top),
			self.closeButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -self.contentInsets.right),
			self.closeButton.widthAnchor.constraint(equalToConstant: 20),
			self.closeButton.heightAnchor.constraint(equalToConstant: 20),

			// keep status label from overlapping the close button
			self.statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.closeButton.leadingAnchor, constant: -8),

			self.closeBackgroundView.centerXAnchor.constraint(equalTo: self.closeButton.centerXAnchor),
			self.closeBackgroundView.centerYAnchor.constraint(equalTo: self.closeButton.centerYAnchor),
			self.closeBackgroundView.widthAnchor.constraint(equalToConstant: 24),
			self.closeBackgroundView.heightAnchor.constraint(equalToConstant: 24),
		])
	}

	// MARK: Pulsing “Listening…”

	private func startPulse() {
		guard self.statusLabel.layer?.animation(forKey: "pulse") == nil else { return }
		let pulse = CABasicAnimation(keyPath: "opacity")
		pulse.fromValue = 1.0
		pulse.toValue = 0.4
		pulse.duration = 0.8
		pulse.autoreverses = true
		pulse.repeatCount = .greatestFiniteMagnitude
		self.statusLabel.layer?.add(pulse, forKey: "pulse")
	}

	private func stopPulse() {
		self.statusLabel.layer?.removeAnimation(forKey: "pulse")
		self.statusLabel.alphaValue = 1.0
	}

	// MARK: expansion & sizing

	private func isFirstRealStreamText(_ text: String) -> Bool {
		let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
		return self.awaitingFirstStream && !trimmed.isEmpty && trimmed != "…"
	}

	private func showTranscriptionArea(with text: String) {
		self.mainTextField.stringValue = text
		self.scrollView.isHidden = false
	}

	private func resizeToFitContent() {
		guard let window = self.window, let contentView = window.contentView else { return }
		contentView.layoutSubtreeIfNeeded()
		var targetHeight = contentView.fittingSize.height
		targetHeight = min(self.maxWindowHeight, max(self.initialWindowHeight, targetHeight))
		self.setWindowHeight(targetHeight)
	}

	private func setWindowHeight(_ newHeight: CGFloat) {
		guard let window = self.window, let screenFrame = NSScreen.main?.visibleFrame else { return }
		let currentWidth = window.frame.width
		let x = screenFrame.maxX - currentWidth - 10
		let y = screenFrame.maxY - newHeight - 10
		let newFrame = NSRect(x: x, y: y, width: currentWidth, height: newHeight)

		window.setFrame(newFrame, display: false)
	}

	// MARK: Fade in/out

	private func fadeInWindow() {
		guard let window = self.window else { return }
		window.alphaValue = 0.0
		NSAnimationContext.runAnimationGroup { ctx in
			ctx.duration = self.fadeDuration
			window.animator().alphaValue = 1.0
		}
	}

	private func fadeOutAndOrderOut(completion: (() -> Void)? = nil) {
		guard let window = self.window else {
			completion?()
			return
		}
		NSAnimationContext.runAnimationGroup({ ctx in
			ctx.duration = self.fadeDuration
			window.animator().alphaValue = 0.0
		}, completionHandler: {
			window.orderOut(nil)
			completion?()
		})
	}

	// MARK: Helpers

	@objc private func showMeTappedProxy() {
		self.handleShowMeTapped?()
	}

	private func runOnMain(_ work: @escaping () -> Void) {
		if Thread.isMainThread {
			work()
		} else {
			DispatchQueue.main.async { work() }
		}
	}

	@objc private func handleCloseButton(_: Any?) {
		self.close()
	}

	// MARK: Additional classes

	// Simple KeyIcon used for macOS-style key caps (⌃, letter keys)
	private final class KeyIcon: NSView {
		private let label: NSTextField

		static func control() -> KeyIcon { return KeyIcon(symbol: "⌃") }
		static func letter(_ letter: String) -> KeyIcon { return KeyIcon(symbol: letter.uppercased()) }

		private init(symbol: String) {
			self.label = NSTextField(labelWithString: symbol)
			super.init(frame: .zero)
			self.translatesAutoresizingMaskIntoConstraints = false
			self.wantsLayer = true
			self.layer?.cornerRadius = 6
			self.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.18).cgColor
			self.layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.25).cgColor
			self.layer?.borderWidth = 1

			self.label.translatesAutoresizingMaskIntoConstraints = false
			self.label.font = .systemFont(ofSize: 12, weight: .semibold)
			self.label.textColor = .labelColor
			self.addSubview(self.label)

			NSLayoutConstraint.activate([
				self.label.topAnchor.constraint(equalTo: self.topAnchor, constant: 3),
				self.label.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -3),
				self.label.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 8),
				self.label.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -8),
			])

			self.setContentHuggingPriority(.required, for: .horizontal)
			self.setContentCompressionResistancePriority(.required, for: .horizontal)
		}

		@available(*, unavailable)
		required init?(coder _: NSCoder) { fatalError("init(coder:) has not been implemented") }
	}
}
