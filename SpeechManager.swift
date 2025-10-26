//
//  SpeechManager.swift
//  Clearn
//
//  Created by Zahtec on 10/25/25.
//

import AVFoundation
import Foundation

class SpeechManager: NSObject, AVAudioPlayerDelegate {
	private var audioPlayer: AVAudioPlayer?
	private var playbackCallback: (() -> Void)?
	private let apiKey = ""

	func textToSpeech(text: String, completion: @escaping (Result<Data, Error>) -> Void) {
		let url = URL(string: "https://api.fish.audio/v1/tts")!
		var request = URLRequest(url: url)
		request.httpMethod = "POST"
		request.setValue("Bearer \(self.apiKey)", forHTTPHeaderField: "Authorization")
		request.setValue("application/json", forHTTPHeaderField: "Content-Type")
		request.setValue("s1", forHTTPHeaderField: "model")

		let parameters: [String: Any] = [
			"text": text,
			"format": "mp3",
			"latency": "balanced",
			"reference_id": "933563129e564b19a115bedd57b7406a",
		]

		request.httpBody = try? JSONSerialization.data(withJSONObject: parameters)

		let task = URLSession.shared.dataTask(with: request) { data, response, error in
			if let error = error {
				completion(.failure(error))
				return
			}

			guard let httpResponse = response as? HTTPURLResponse, (200 ... 299).contains(httpResponse.statusCode) else {
				let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
				let error = NSError(domain: "FishAudioAPI", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "Invalid response from server"])
				completion(.failure(error))
				return
			}

			if let data = data {
				completion(.success(data))
			}
		}

		task.resume()
	}

	func playAudio(data: Data, completion: @escaping () -> Void) {
		do {
			self.audioPlayer = try AVAudioPlayer(data: data)
			self.audioPlayer?.delegate = self
			self.audioPlayer?.prepareToPlay()
			self.audioPlayer?.play()

			self.playbackCallback = completion
		} catch {
			print("Error playing audio: \(error.localizedDescription)")
		}
	}

	func audioPlayerDidFinishPlaying(_: AVAudioPlayer, successfully _: Bool) {
		self.playbackCallback?()
	}

	func audioPlayerDecodeErrorDidOccur(_: AVAudioPlayer, error: Error?) {
		if let error = error {
			print("Audio decoding error: \(error.localizedDescription)")
		}
	}
}
