import SharedUI
import SwiftUI

/// Shown above Today's list once everything in it is done: a count in the accent over the line "All done for today",
/// and a medallion at the trailing edge. The list stays under it, so a tick can still be taken back, and the banner goes
/// when one is.
struct TodayDoneBanner: View {
    let count: Int
    @ScaledMetric(relativeTo: .title2) private var medallion: CGFloat = 52

    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Circle().fill(ThemeColor.accent).frame(width: 6, height: 6).accessibilityHidden(true)
                    Text("\(count) of \(count)").textRole(.figureSmall, weight: .semibold).foregroundStyle(ThemeColor.accent)
                }
                Text("All done for today").textRole(.title).foregroundStyle(ThemeColor.text)
            }
            Spacer(minLength: Space.s)
            Image(systemName: "trophy.fill")
                .font(.title3)
                .foregroundStyle(ThemeColor.background)
                .frame(width: medallion, height: medallion)
                .background(ThemeColor.record, in: Circle())
                .padding(Space.xs)
                .background(ThemeColor.accent.soft(), in: Circle())
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("All done for today, \(count) of \(count)")
        .listRowBackground(
            ZStack {
                ThemeColor.card.view
                Rectangle().fill(ThemeColor.accent.soft())
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
            }
        )
        .enters(from: .top)
    }
}
