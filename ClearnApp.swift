//
//  ClearnApp.swift
//  Clearn
//
//  Created by Zahtec on 10/24/25.

import KeyboardShortcuts
import SwiftUI

@main
struct ClearnApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

	var body: some Scene {
		Settings {
//			EmptyView()
			Form {
				KeyboardShortcuts.Recorder("Toggle Unicorn Mode:", name: .beginRecording)
			}
		}
	}
}
