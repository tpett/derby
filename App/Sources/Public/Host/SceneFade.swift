import SwiftUI

enum SceneFade {
    static let seconds = 0.4

    static func duration(reduceMotion: Bool) -> Double? {
        reduceMotion ? nil : seconds
    }

    static func animation(reduceMotion: Bool) -> Animation? {
        duration(reduceMotion: reduceMotion).map { .easeInOut(duration: $0) }
    }
}
