import SwiftUI

// fork: the owner wants no animation anywhere. Applied at each window root, it
// drops explicit (withAnimation) and implicit (.animation) animations alike,
// repeating pulses included, so every change lands at once.
extension View {
    func noMotion() -> some View {
        transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }
}
