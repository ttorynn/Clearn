//
//  ClaudeManager.swift
//  VoiceApp
//
//  Created by Zahtec on 10/24/25.
//

import Foundation
import ScreenCaptureKit

// Represents an error that can occur when interacting with the Claude API.
enum ClaudeAPIError: Error {
	case invalidURL
	case requestFailed(Error)
	case invalidResponse
	case decodingError(Error)
}

// Represents a message in a conversation with the Claude model.
struct Message: Codable {
	let role: String
	let content: String
}

struct SpecialMessage: Codable {
	let role: String
	let content: [Content]

	struct Content: Codable {
		let type: String
		let text: String?
		let source: Source?

		struct Source: Codable {
			let type: String
			let file_id: String
		}
	}
}

struct Thinking: Codable {
	let type: String
	let budget_tokens: String
}

// Represents the request payload to be sent to the Claude API.
struct ClaudeAPITextRequest: Codable {
	let model: ClaudeModel
	let max_tokens: Int
	let messages: [Message]
	let thinking: Thinking?
}

struct ClaudeAPIImageRequest: Codable {
	let model: ClaudeModel
	let max_tokens: Int
	let messages: [SpecialMessage]
	let thinking: Thinking?
}

// Represents the response received from the Claude API.
struct ClaudeAPIResponse: Codable {
	let id: String
	let type: String
	let role: String
	let content: [Content]

	struct Content: Codable {
		let type: String
		let text: String?
	}
}

struct ClaudeFileResponse: Codable {
	let id: String
	let type: String
	let filename: String
	let mime_type: String
	let size_bytes: Int
	let created_at: String
	let downloadable: Bool
}

enum ClaudeModel: String, Codable {
	case claudeOpus4_1 = "claude-opus-4-1"
	case claudeSonnet4_5 = "claude-sonnet-4-5"
	case claudeHaiku4_5 = "claude-haiku-4-5"
	case claude3Opus = "claude-3-opus-20240229"
	case claude3Sonnet = "claude-3-sonnet-20240229"
	case claude3Haiku = "claude-3-haiku-20240307"
}

// A client for interacting with the Claude API.
class ClaudeManager {
	private let textRegex = try! NSRegularExpression(pattern: "^[ \t]*```[ \t]*(?:\r?\n)(.*?)(?:\r?\n)?^[ \t]*```[ \t]*", options: [.dotMatchesLineSeparators, .anchorsMatchLines, .caseInsensitive])
	private let apiKey = ""
	private let apiURL = URL(string: "https://api.anthropic.com/v1/messages")!

	// Sends a message to the Claude API and returns the response.
	func sendPrompt(
		prompt: String,
		completion: @escaping (Result<ClaudeAPIResponse, ClaudeAPIError>) -> Void
	) {
		var request = URLRequest(url: apiURL)
		request.httpMethod = "POST"
		request.setValue(self.apiKey, forHTTPHeaderField: "x-api-key")
		request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
		request.setValue("application/json", forHTTPHeaderField: "content-type")

		let requestBody = ClaudeAPITextRequest(
			model: .claudeSonnet4_5,
			max_tokens: 2048,
			messages: [
				.init(role: "user", content: "SYSTEM: The message following this is a question asked by a user about their macOS operating system. They are figuring out how to use their Mac, and need help navigating it. You are to directly answer the question in simple, followable steps that are understandable by a tech novice. Ensure these steps are formatted in a bullet point style using dashes (\"-\"), and are outputted in a code block. If the user does ask about a specific action related to macOS, ask them to be more specific in their request, and do not put any output in backticks. Give only one solution to the question raised. Do not provide a bullet-pointed answer unless specifically asked a question about how to do something on macOS. Overall, do not respond to this part of the prompt, and simply output the steps in the above format without any additional text output/labeling; there should only be code blocks. An example is provided below, do not react to this example, only the actual prompt from the user labeled \"PROMPT:\""),
				.init(role: "user", content: "How do I change the default paper size for my printers?"),
				.init(role: "assistant", content: """
						```
						- Open Settings
						- Navigate to \"Printers & Scanners\"
						- Modify \"Default paper size\"
						```
				"""),
				.init(role: "user", content: "PROMPT: \(prompt)"),
			],
			thinking: nil
		)

		do {
			request.httpBody = try JSONEncoder().encode(requestBody)
		} catch {
			completion(.failure(.decodingError(error)))
			return
		}

		let task = URLSession.shared.dataTask(with: request) { data, _, error in
			if let error = error {
				completion(.failure(.requestFailed(error)))
				return
			}

			guard let data = data else {
				completion(.failure(.invalidResponse))
				return
			}

			do {
				let decodedResponse = try JSONDecoder().decode(ClaudeAPIResponse.self, from: data)
				completion(.success(decodedResponse))
			} catch {
				completion(.failure(.decodingError(error)))
			}
		}

		task.resume()
	}

	func sendScreenshot(image: CGImage, instruction: String, completion: @escaping (Result<ClaudeAPIResponse, any Error>) -> Void) {
		var req = URLRequest(url: self.apiURL)
		req.httpMethod = "POST"
		req.setValue(self.apiKey, forHTTPHeaderField: "x-api-key")
		req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
		req.setValue("application/json", forHTTPHeaderField: "content-type")

		do {
			let jsonString = """
				   {
					   "model": "claude-opus-4-1",
						   "max_tokens": 5000,
						   "thinking": {
							   "type": "enabled",
							   "budget_tokens": 3000
						   },
						   "messages": [
							   {
								   "role": "user",
									   "content": [
										   {
											   "type": "image",
												   "source": {
													   "type": "base64",
														   "media_type": "image/png",
														   "data": "\(cgImageToBase64(image)!)"
												   }
										   },
										   {
											   "type": "text",
			  "text": "I am a macOS user who wants to do the following task: \\"\(instruction.replacingOccurrences(of: "\"", with: ""))\\". I have attached a screenshot of my screen in its native resolution. Please tell me at what coordinate in the image I should place my mouse in order to executive the task; the (0,0) coordinate of the image is considered to be the very most bottom left pixel. Output the coordinate as a JSON object with x and y. DO NOT output anything else related to the task other than this JSON output. ONLY OUTPUT IN JSON FORMAT"
										   }
									   ]
							   }
						   ]
				   }
			"""

			req.httpBody = Data(jsonString.utf8)
		} catch {
			completion(.failure(error))
			return
		}

		let task2 = URLSession.shared.dataTask(with: req) { data, res, error in
			if let error = error {
				completion(.failure(error))
				return
			}

			guard let data = data else {
				return
			}

			print((res as? HTTPURLResponse)?.statusCode)

			do {
				var str = String(data: data, encoding: .utf8)!

				for match in self.textRegex.matches(in: str, options: [], range: NSRange(location: 0, length: str.utf16.count)) {
					if let r = Range(match.range(at: 1), in: str) {
						str = String(str[r])
						break
					}
				}

				print(str)

				let decodedResponse = try JSONDecoder().decode(ClaudeAPIResponse.self, from: str.data(using: .utf8)!)
				completion(.success(decodedResponse))
			} catch {
				completion(.failure(error))
			}
		}

		task2.resume()
	}
}

func cgImageToBase64(_ image: CGImage,
                     format: UTType = .png,
                     compressionQuality: CGFloat = 0.9) -> String?
{
	let mutableData = NSMutableData()
	guard let dest = CGImageDestinationCreateWithData(mutableData as CFMutableData,
	                                                  format.identifier as CFString,
	                                                  1,
	                                                  nil)
	else {
		return nil
	}
	var options: [CFString: Any] = [:]
	if format == .jpeg {
		options[kCGImageDestinationLossyCompressionQuality] = compressionQuality
	}
	CGImageDestinationAddImage(dest, image, options as CFDictionary)
	guard CGImageDestinationFinalize(dest) else { return nil }
	return (mutableData as Data).base64EncodedString()
}
