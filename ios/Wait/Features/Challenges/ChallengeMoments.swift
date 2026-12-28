import PhotosUI
import SwiftUI

// Proof, reactions, Monday's result and the end (mockup: Proof, React, Week, Final, Keep).
// Reactions only, no chat. Never shames: the loser always gets something kind.

/// 📸 Proof for a day I logged: take one or choose one. Covered by the host's plan, so it
/// works on Free too while the challenge runs.
struct ProofButtons: View {
    let challenge: Challenge
    let day: String
    @State private var taking = false
    @State private var choosing = false
    @State private var picked: PhotosPickerItem?
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if busy {
                    ProgressView()
                    Text("Sending…").font(.footnote).foregroundStyle(Theme.secondaryText)
                } else {
                    if CameraPicker.isAvailable {
                        chip("📸 Add proof") { taking = true }
                    }
                    chip(CameraPicker.isAvailable ? "🖼 Choose" : "🖼 Add proof") { choosing = true }
                }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(Theme.error) }
        }
        .photosPicker(isPresented: $choosing, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await send(image)
                }
            }
        }
        .fullScreenCover(isPresented: $taking) {
            CameraPicker { image in Task { await send(image) } }
                .ignoresSafeArea()
        }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.bold))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .foregroundStyle(Theme.text)
                .background(Theme.surfaceSecondary, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func send(_ image: UIImage) async {
        busy = true
        problem = nil
        defer { busy = false }
        do {
            try await Challenges.shared.sendProof(challenge, day: day, image: image)
            Haptics.success()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A photo from the challenge, loaded when it shows.
struct ChallengePhoto: View {
    let challenge: Challenge
    let id: String
    var height: CGFloat = 180
    @State private var image: UIImage?
    @State private var challenges = Challenges.shared

    var body: some View {
        ZStack {
            Theme.surfaceSecondary
            if let image = image ?? challenges.photos[id] {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task(id: id) { image = await challenges.photo(challenge, id: id) }
        .accessibilityLabel("Proof photo")
    }
}

/// Check-ins, newest first, with proof and reactions. Tap an emoji to react (once each).
struct CheckInFeed: View {
    let challenge: Challenge
    let me: String?
    @State private var problem: String?

    var body: some View {
        let recent = Array(challenge.checks.sorted { ($0.day, $0.who) > ($1.day, $1.who) }.prefix(14))
        if !recent.isEmpty {
            PlanCard(title: "Check-ins") {
                ForEach(Array(recent.enumerated()), id: \.offset) { index, check in
                    row(check)
                    if index < recent.count - 1 { Divider() }
                }
                if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
            }
        }
    }

    private func row(_ check: Challenge.Check) -> some View {
        let name = check.who == me ? "You" : (challenge.person(check.who)?.name ?? "Someone")
        let mine = check.reactions.first { $0.from == me }?.emoji
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Avatar(name: name, id: check.who, size: 26)
                Text("\(name) checked in \(challenge.emoji)").font(.subheadline.weight(.semibold))
                Spacer()
                Text(ChallengeText.day(check.day, today: challenge.today)).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if !check.tags.isEmpty {
                Text(check.tags.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if let photo = check.photoId {
                ChallengePhoto(challenge: challenge, id: photo)
            } else if check.who == me, challenge.photos, challenge.state == .on, check.day >= ChallengeDays.add(challenge.today, -1) {
                ProofButtons(challenge: challenge, day: check.day)
            }
            if !check.reactions.isEmpty {
                Text(check.reactions.map(\.emoji).joined(separator: " "))
                    .font(.subheadline)
                    .accessibilityLabel("Reactions: \(check.reactions.map(\.emoji).joined(separator: ", "))")
            }
            if check.who != me, challenge.state == .on, challenge.status(of: me) == .in {
                HStack(spacing: 4) {
                    ForEach(Challenges.reactions, id: \.self) { emoji in
                        Button {
                            Task {
                                do {
                                    try await Challenges.shared.react(challenge, to: check, emoji: mine == emoji ? nil : emoji)
                                    Haptics.tap()
                                } catch {
                                    problem = error.localizedDescription
                                }
                            }
                        } label: {
                            Text(emoji)
                                .font(.system(size: 18))
                                .frame(width: 36, height: 32)
                                .background(mine == emoji ? Theme.primarySoft : Theme.surfaceSecondary, in: Capsule())
                                .overlay(Capsule().stroke(mine == emoji ? Theme.primary : .clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("React \(emoji)")
                        .accessibilityAddTraits(mine == emoji ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Monday 9 AM: last week's result, kind to everyone. "Remind me" makes a to-do, "Already
/// paid up" settles it.
struct WeekResultCard: View {
    let challenge: Challenge
    let result: Challenge.Result
    let me: String?
    @Environment(ItemStore.self) private var store
    @State private var reminded = false
    @State private var problem: String?

    var body: some View {
        let iWon = me.map { result.winners.contains($0) } ?? false
        let iOwe = me.map { result.losers.contains($0) } ?? false
        VStack(alignment: .leading, spacing: 10) {
            Text("WEEK \(result.week + 1) RESULT").font(.caption.weight(.heavy)).tracking(0.5).foregroundStyle(Theme.onPrimarySoft)
            Text(ChallengeText.headline(result, in: challenge, me: me))
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(Theme.onPrimarySoft)
            Text(ChallengeText.kindLine(result, in: challenge, me: me))
                .font(.subheadline).foregroundStyle(Theme.onPrimarySoft)
            if iOwe, !challenge.weeklyStake.isEmpty, let me, !result.settled.contains(me) {
                Text("\(challenge.weeklyStake), that's you.").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onPrimarySoft)
                HStack(spacing: 8) {
                    Button(reminded ? "On your list ✓" : "Remind me") {
                        store.add(Item(title: "\(challenge.weeklyStake) (\(challenge.title), week \(result.week + 1))"))
                        reminded = true
                        Haptics.success()
                    }
                    .buttonStyle(PlainPlanButtonStyle())
                    .disabled(reminded)
                    Button("Already paid up") {
                        Task {
                            do { try await Challenges.shared.settle(challenge, week: result.week) } catch { problem = error.localizedDescription }
                        }
                    }
                    .buttonStyle(PlainPlanButtonStyle())
                }
            } else if iWon, !challenge.weeklyStake.isEmpty, challenge.mode != .team, !result.losers.isEmpty {
                Text("\(ChallengeText.names(result.losers, in: challenge, me: me)): \(challenge.weeklyStake.lowercased()).")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onPrimarySoft)
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.outline))
    }
}

/// The end: who won the big one, days together, Rematch, and (host) keep favorite photos.
struct ChallengeEndCard: View {
    let challenge: Challenge
    let me: String?
    let onRematch: () -> Void
    @State private var keeping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("🏁 IT'S DONE").font(.caption.weight(.heavy)).tracking(0.5).foregroundStyle(Theme.onPrimarySoft)
            if let final = challenge.finalResult {
                Text(ChallengeText.finalHeadline(final, in: challenge, me: me))
                    .font(.system(size: 24, weight: .black)).foregroundStyle(Theme.onPrimarySoft)
                if !challenge.finalStake.isEmpty {
                    Text(ChallengeText.finalStakeLine(final, in: challenge, me: me))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onPrimarySoft)
                }
            }
            Text("\(challenge.checks.count) check-ins together over \(challenge.weeks) \(challenge.weeks == 1 ? "week" : "weeks"). Look how far you came.")
                .font(.subheadline).foregroundStyle(Theme.onPrimarySoft)
            Button("🔁 Rematch", action: onRematch)
                .buttonStyle(FunButtonStyle())
            if challenge.host == me, challenge.photos, ChallengeText.canStillKeep(challenge) {
                Button(challenge.keptPhotos.isEmpty ? "⭐ Keep your favorite photos" : "⭐ Change kept photos (\(challenge.keptPhotos.count))") {
                    keeping = true
                }
                .buttonStyle(PlainPlanButtonStyle())
                Text("Up to 6 stay for good. The rest are deleted 14 days after the end.")
                    .font(.caption).foregroundStyle(Theme.onPrimarySoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.outline))
        .sheet(isPresented: $keeping) { KeepPhotosSheet(challenge: challenge) }
    }
}

/// The host picks up to 6 photos to keep for good.
struct KeepPhotosSheet: View {
    let challenge: Challenge
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [String]
    @State private var problem: String?

    init(challenge: Challenge) {
        self.challenge = challenge
        _picked = State(initialValue: challenge.keptPhotos)
    }

    private var all: [String] { challenge.checks.sorted { $0.day < $1.day }.compactMap(\.photoId) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(picked.count) of 6 picked").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                              spacing: 6) {
                        ForEach(all, id: \.self) { id in
                            let on = picked.contains(id)
                            Button {
                                if on { picked.removeAll { $0 == id } } else if picked.count < 6 { picked.append(id) }
                                Haptics.tap()
                            } label: {
                                ChallengePhoto(challenge: challenge, id: id, height: 110)
                                    .opacity(on || picked.count < 6 ? 1 : 0.5)
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: on ? "star.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(on ? Theme.primary : .white)
                                            .background(Circle().fill(on ? Theme.surface : .black.opacity(0.25)))
                                            .padding(6)
                                    }
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? Theme.primary : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    if all.isEmpty {
                        Text("No proof photos in this one.").foregroundStyle(Theme.secondaryText)
                    }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Keep favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Keep \(picked.count)") {
                        Task {
                            do {
                                try await Challenges.shared.keep(challenge, photos: picked)
                                Haptics.success()
                                dismiss()
                            } catch {
                                problem = error.localizedDescription
                            }
                        }
                    }
                }
            }
        }
        .tint(Theme.primary)
    }
}

/// 📸 Proof for one day, opened right from Home after logging the habit: take or choose a
/// photo, see it once it's sent, and go to the whole challenge.
struct ProofSheet: View {
    let challengeId: String
    let day: String
    let onOpenChallenge: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var challenges = Challenges.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let challenge = challenges.challenge(challengeId) {
                        let photo = challenges.myId.flatMap { challenge.check($0, day: day)?.photoId }
                        Text(photo == nil
                             ? "Show the others you did it. Only people in \(challenge.title) see it."
                             : "Sent. They can react to it now.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                        if let photo {
                            ChallengePhoto(challenge: challenge, id: photo, height: 260)
                        } else {
                            ProofButtons(challenge: challenge, day: day)
                        }
                        Button("See the challenge", action: onOpenChallenge)
                            .buttonStyle(PlainPlanButtonStyle())
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("📸 Proof for today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(Theme.primary)
    }
}
