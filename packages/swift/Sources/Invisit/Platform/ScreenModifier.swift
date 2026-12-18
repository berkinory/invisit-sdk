#if canImport(SwiftUI)
import SwiftUI

extension View {
    /// Records a screen view each time this view appears.
    ///
    /// ```swift
    /// NoteList().invisitScreen("Notes")
    /// ```
    public func invisitScreen(_ name: String, properties: [String: any InvisitValue]? = nil) -> some View {
        onAppear { Invisit.screen(name, properties: properties) }
    }
}
#endif
