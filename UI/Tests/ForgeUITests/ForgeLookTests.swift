import Foundation
import SharedUI
import Testing
@testable import ForgeUI

/// Forge's screens stay as they are whatever look is picked: the pick reaches the widgets only.
@MainActor @Suite(.serialized) struct ForgeLookTests {
    @Test func pickingEarlyWinterLeavesTheScreensAsTheyAre() {
        let group = "forge.tests.look.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: group) }
        ForgeLook.startApp()
        let before = (theme: SharedTheme.forge, fallback: SharedTheme.appDefault, look: SharedLook.current)

        ForgeLook.choose(.winter, appGroup: group)

        #expect(ForgeLook.chosen(appGroup: group) == .winter)   // the widgets read winter
        #expect(SharedLook.current == before.look && SharedLook.current.id == .standard)
        #expect(SharedTheme.forge == before.theme && SharedTheme.forge == SharedLook.standard.theme("forge"))
        #expect(SharedTheme.appDefault == before.fallback)
    }

    @Test func anAppStartedWithWinterStoredStillDrawsTheStandardLook() {
        let group = "forge.tests.look.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: group) }
        ForgeLook.choose(.winter, appGroup: group)
        ForgeLook.startApp()
        #expect(SharedLook.current.id == .standard)
        #expect(SharedTheme.appDefault == SharedLook.standard.theme("forge"))
    }
}
