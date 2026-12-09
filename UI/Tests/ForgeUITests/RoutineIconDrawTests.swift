#if os(macOS)
import AppKit
import ForgeCore
import Testing
@testable import ForgeUI

@Suite struct RoutineIconDrawTests {
    @Test func everyIconChoiceIsARealSymbol() {
        for symbol in RoutineIcon.symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }
}
#endif
