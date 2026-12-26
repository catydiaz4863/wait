import SwiftUI

// The chat's past plans, as I see them: "Copied from this morning" under what it made,
// a line saying what went to AI, and the What wait. saw sheet. See CapturePast.swift.

/// "Copied from this morning": the past plan, and which of its details came along.
struct CopiedFromView: View {
    let past: Item
    let made: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Copied from \(PastPlans.when(past, now: Date(), calendar: .current))")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            ItemCard(item: past, tag: PastPlans.tag(past), change: nil)
            let copied = PastPlans.copied(from: past, to: made)
            if !copied.isEmpty {
                HStack(spacing: 6) {
                    ForEach(copied, id: \.self) { field in
                        Label(field, systemImage: "checkmark")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Theme.surfaceSecondary, in: Capsule())
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// "Searched your past plans on this phone. Only these 2 went to AI. What was sent"
struct PastFootnote: View {
    let look: PastLook
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "lock")
                (Text(PastPlans.footnote(look) + " ") + Text("What was sent").fontWeight(.semibold).foregroundColor(Theme.primary))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) {
            WhatWaitSawSheet(look: look)
                .presentationDetents([.medium, .large])
        }
    }
}

/// What stayed on my phone, what went to AI, and what was kept out, for one message.
struct WhatWaitSawSheet: View {
    let look: PastLook
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("For \u{201C}\(look.asked)\u{201D}")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    section(
                        "iphone", "Stayed on your phone",
                        look.searched == 1
                            ? "Your 1 past plan. Your phone searched it for this message."
                            : "All \(look.searched) past plans. Your phone searched them for this message.",
                        background: Theme.surfaceSecondary)

                    section(
                        "arrow.up", look.sent.isEmpty ? "Nothing sent to AI" : "Sent to AI: \(PastPlans.count(look.sent.count))",
                        look.sent.isEmpty
                            ? "Nothing from your past matched, so none of it left your phone."
                            : "Just the title, day, place and who. Never notes, and nothing else from your history.",
                        background: Theme.primarySoft)
                    cards(look.sentItems)

                    if !look.keptOut.isEmpty {
                        section(
                            "lock", "Kept out: \(look.keptOut.count) private \(look.keptOut.count == 1 ? "plan" : "plans")",
                            "\(look.keptOut.count == 1 ? "It matched" : "They matched"), but you marked "
                                + "\(look.keptOut.count == 1 ? "it" : "them") \u{201C}Don't send to AI\u{201D}, so "
                                + "\(look.keptOut.count == 1 ? "it" : "they") never left your phone. Only you see "
                                + "\(look.keptOut.count == 1 ? "it" : "them"), here:",
                            background: Theme.complementarySoft)
                        cards(look.keptOut, tag: "Private")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("How it works")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                        Text("1. You ask about the past.\n2. Your phone looks through its own history.\n3. Only the few matches go to AI to answer.")
                            .font(.subheadline)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.border))
                }
                .padding(18)
            }
            .background(Theme.background)
            .navigationTitle("What wait. saw")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }

    private func section(_ icon: String, _ title: String, _ detail: String, background: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 36, height: 36)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func cards(_ items: [Item], tag: String? = nil) -> some View {
        if !items.isEmpty {
            VStack(spacing: 8) {
                ForEach(items) { item in
                    ItemCard(item: item, tag: tag ?? PastPlans.tag(item), change: nil)
                }
            }
            .padding(.horizontal, 12)
        }
    }
}

extension PastPlans {
    /// Done or Dropped on a past plan's card; nothing for one whose day just passed.
    static func tag(_ item: Item) -> String? {
        switch item.status {
        case .done: return "Done"
        case .dropped: return "Dropped"
        case .open, .waiting: return nil
        }
    }

    /// "2 plans", "1 plan".
    static func count(_ n: Int) -> String { n == 1 ? "1 plan" : "\(n) plans" }

    /// The line under a reply that looked at my past.
    static func footnote(_ look: PastLook) -> String {
        switch look.sent.count {
        case 0: return "Searched your past plans on this phone. Nothing from them went to AI."
        case 1: return "Searched your past plans on this phone. Only this 1 went to AI."
        default: return "Searched your past plans on this phone. Only these \(look.sent.count) went to AI."
        }
    }
}
