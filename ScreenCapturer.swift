//
//  ScreenCapturer.swift
//  Clearn
//
//  Created by Zahtec on 10/26/25.
//

import Cocoa
import CoreImage
import ScreenCaptureKit

final class ScreenCapturer {
	private var stream: SCStream?
	private let sampleQueue = DispatchQueue(label: "com.example.screencapture.samplequeue")
	private var continuation: CheckedContinuation<NSImage, Error>?
	private let ciContext = CIContext(options: nil)

	enum CaptureError: Error {
		case noDisplay
		case noImageBuffer
		case imageCreationFailed
	}

	func captureScreenshotOfMainDisplay() async throws -> CGImage {
		let content = try await SCShareableContent.current
		guard let display = content.displays.first else {
			throw CaptureError.noDisplay
		}

		// Capture the entire display. To capture a specific window, use SCContentFilter(window: ...).
		let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])

		let config = SCStreamConfiguration()
		// Use the display’s native resolution.
		config.width = display.width
		config.height = display.height
		// BGRA is easy to turn into an NSImage.
		config.pixelFormat = kCVPixelFormatType_32BGRA
		// Optional: pick a color space; sRGB is broadly safe.
		config.colorSpaceName = CGColorSpace.sRGB
		// We only need video for a screenshot.
		config.capturesAudio = false

		let screenshot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

		return screenshot
	}
}
