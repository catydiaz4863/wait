import AVFoundation
import PhotosUI
import SwiftUI

// Proof, reactions, Monday's result and the end (mockup: How it's going, Proof, React, Week,
// Final, Keep). Reactions only, no chat. Never shames: the loser always gets something kind.

/// 📸 Proof for a day: take one or choose one. Covered by the host's plan, so it works on
/// Free too while the challenge runs. Never fails quietly: if the camera is off for the app,
/// or a photo can't be opened or sent, it says so right here.
struct ProofButtons: View {
    let challenge: Challenge
    let day: String
    /// Today's card before logging: one big "📸 Check in with proof", then "Just log it, no
    /// photo" (this) and "🖼 Choose a photo" small under it.
    var onJustLog: (() -> Void)?
    @State private var taking = false
    @State private var picked: PhotosPickerItem?
    @State private var busy = false
    @State private var problem: String?
    @State private var cameraOff = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let onJustLog {
                big(onJustLog)
            } else {
                small
            }
            notes
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task { await load(item) }
        }
        .fullScreenCover(isPresented: $taking) {
            CameraPicker { image in Task { await send(image) } }
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func big(_ justLog: @escaping () -> Void) -> some View {
        if busy {
            HStack(spacing: 8) {
                ProgressView()
                Text("Sending…").font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        } else {
            if CameraPicker.isAvailable {
                Button { Task { await openCamera() } } label: { Text("📸 Check in with proof") }
                    .buttonStyle(FunButtonStyle())
            } else {
                PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) { Text("📸 Check in with proof") }
                    .buttonStyle(FunButtonStyle())
            }
            HStack {
                Button("Just log it, no photo", action: justLog)
                    .font(.subheadline.weight(.bold))
                Spacer()
                if CameraPicker.isAvailable {
                    PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) { Text("🖼 Choose a photo") }
                        .font(.subheadline.weight(.bold))
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
        }
    }

    private var small: some View {
        HStack(spacing: 8) {
            if busy {
                ProgressView()
                Text("Sending…").font(.footnote).foregroundStyle(Theme.secondaryText)
            } else {
                if CameraPicker.isAvailable {
                    Button { Task { await openCamera() } } label: { chip("📸 Add proof") }
                        .buttonStyle(.plain)
                }
                // The picker itself is the button: nothing to present from a list row.
                PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) {
                    chip(CameraPicker.isAvailable ? "🖼 Choose" : "🖼 Add proof")
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var notes: some View {
        if cameraOff {
            HStack(spacing: 6) {
                Text("The camera is off for wait.").font(.caption).foregroundStyle(Theme.secondaryText)
                Button("Turn it on") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .font(.caption.weight(.bold))
            }
        }
        if let problem { Text(problem).font(.caption).foregroundStyle(Theme.error) }
    }

    private func chip(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.bold))
            .padding(.horizontal, 12)
            .frame(height: 32)
            .foregroundStyle(Theme.text)
            .background(Theme.surfaceSecondary, in: Capsule())
            .contentShape(Capsule())
    }

    /// Asks for the camera the first time; if it was turned off, says how to turn it on.
    private func openCamera() async {
        problem = nil
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraOff = false
            taking = true
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraOff = !granted
            taking = granted
        default:
            cameraOff = true
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        busy = true
        problem = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                busy = false
                problem = "Couldn't open that photo. Try another one."
                return
            }
            await send(image)
        } catch {
            busy = false
            problem = "Couldn't open that photo. If it's in iCloud, wait for it to download and try again."
        }
    }

    private func send(_ image: UIImage) async {
        busy = true
        problem = nil
        defer { busy = false }
        do {
            try await Challenges.shared.sendProof(challenge, day: day, image: image)
            Haptics.success()
        } catch {
            problem = "Your photo didn't send. \(error.localizedDescription)"
        }
    }
}

/// A photo from the challenge, loaded when it shows. `fit` shows the whole picture
/// (nothing cut off); otherwise it fills the box (thumbnails, the proof wall's squares).
struct ChallengePhoto: View {
    let challenge: Challenge
    let id: String
    var height: CGFloat = 180
    var fit = false
    @State private var image: UIImage?
    @State private var challenges = Challenges.shared

    var body: some View {
        Group {
            if let image = image ?? challenges.photos[id] {
                if fit {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .frame(maxHeight: height)  // as wide as the picture: the frame hugs it
                } else {
                    Color.clear
                        .frame(maxWidth: .infinity).frame(height: height)
                        .overlay { Image(uiImage: image).resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
            } else {
                ZStack { Theme.surfaceSecondary; ProgressView() }
                    .frame(maxWidth: .infinity).frame(height: fit ? min(height, 260) : height)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
        }
        .task(id: id) { image = await challenges.photo(challenge, id: id) }
        .accessibilityLabel("Proof photo")
    }
}

/// The instant-photo look from the mockup: a white frame, a little tilt, who and when
/// written under it, reactions as pills. Tap to see it big.
struct ProofCard: View {
    let challenge: Challenge
    let check: Challenge.Check
    let me: String?
    /// The whole picture (Today) or a square (the wall).
    var fit = false
    var height: CGFloat = 150
    var tilt: Double = 0
    /// "3 of 3", "done for the week": the sticker on the corner.
    var sticker: (String, String)?
    @State private var viewing = false

    static let ink = Color(hex: 0x443028)
    static let pencil = Color(hex: 0x786760)

    var body: some View {
        if let photo = check.photoId {
            VStack(alignment: .leading, spacing: 6) {
                ChallengePhoto(challenge: challenge, id: photo, height: height, fit: fit)
                    .overlay(alignment: .topLeading) {
                        if !check.tags.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(check.tags.prefix(fit ? 4 : 2), id: \.self) { tag in
                                    Text(tag).font(.caption.weight(.heavy)).foregroundStyle(Self.ink)
                                        .padding(.horizontal, 9).padding(.vertical, 4)
                                        .background(.white, in: Capsule())
                                }
                            }
                            .padding(8)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let sticker {
                            VStack(spacing: 0) {
                                Text(sticker.0).font(.system(size: 20, weight: .heavy))
                                Text(sticker.1).font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color(hex: 0xC46545), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .rotationEffect(.degrees(4))
                            .padding(10)
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ChallengeText.who(check.who, in: challenge, me: me)) · \(ChallengeText.day(check.day, today: challenge.today))")
                        .font(.subheadline.weight(.heavy)).foregroundStyle(Self.ink).lineLimit(1)
                    if !check.reactions.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(Array(check.reactions.prefix(4).enumerated()), id: \.offset) { _, reaction in
                                Text("\(reaction.emoji) \(ChallengeText.who(reaction.from, in: challenge, me: me))")
                                    .font(.caption).foregroundStyle(Self.ink).lineLimit(1)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color(hex: 0xF7E8E8), in: Capsule())
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 6).padding(.bottom, 4)
            }
            .padding(6)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .rotationEffect(.degrees(tilt))
            .contentShape(Rectangle())
            .onTapGesture { viewing = true }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows the photo big")
            .fullScreenCover(isPresented: $viewing) {
                ProofViewer(challenge: challenge, check: check, me: me)
            }
        }
    }
}

/// One photo, big, on black. Pinch or double tap to zoom.
struct ProofViewer: View {
    let challenge: Challenge
    let check: Challenge.Check
    let me: String?
    @Environment(\.dismiss) private var dismiss
    @State private var challenges = Challenges.shared
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let id = check.photoId, let image = challenges.photos[id] {
                Image(uiImage: image).resizable().scaledToFit()
                    .scaleEffect(zoom * pinch)
                    .gesture(MagnifyGesture()
                        .onChanged { pinch = $0.magnification }
                        .onEnded { _ in zoom = min(max(zoom * pinch, 1), 4); pinch = 1 })
                    .onTapGesture(count: 2) { withAnimation(.snappy) { zoom = zoom > 1 ? 1 : 2.5 } }
                    .accessibilityLabel("Proof photo")
            } else {
                ProgressView().tint(.white)
            }
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(.white.opacity(0.18), in: Circle())
            }
            .accessibilityLabel("Close")
            .padding(16)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 4) {
                Text("\(ChallengeText.who(check.who, in: challenge, me: me)) · \(ChallengeText.day(check.day, today: challenge.today))")
                    .font(.headline)
                if !check.reactions.isEmpty {
                    Text(check.reactions.map(\.emoji).joined(separator: " ")).font(.title3)
                }
            }
            .foregroundStyle(.white)
            .padding(.bottom, 24)
        }
        .task {
            if let id = check.photoId { _ = await challenges.photo(challenge, id: id) }
        }
    }
}

/// THIS WEEK'S PROOF on the challenge page: everyone's photos this week, two across, whole
/// (nothing cut off), as instant photos (mockup 3, How it's going). Tap one to see it big.
struct ProofWall: View {
    let challenge: Challenge
    let me: String?

    var body: some View {
        let week = challenge.week ?? 0
        let days = Set(challenge.days(ofWeek: week))
        let proofs = challenge.checks.filter { $0.photoId != nil && days.contains($0.day) }
            .sorted { ($0.day, $0.who) > ($1.day, $1.who) }
        if !proofs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("THIS WEEK’S PROOF").font(.caption.weight(.heavy)).tracking(0.5).foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 4)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                    ForEach(Array(proofs.enumerated()), id: \.element.photoId) { index, check in
                        ProofCard(challenge: challenge, check: check, me: me, fit: true, height: 180, tilt: index.isMultiple(of: 2) ? -1.5 : 1.5)
                    }
                }
                .padding(.horizontal, 2)
            }
            .padding(.vertical, 4)
        }
    }
}

/// Check-ins, newest first, with reactions. Tap an emoji to react (once each). A photo shows
/// small here; the proof wall above has it big.
struct CheckInFeed: View {
    let challenge: Challenge
    let me: String?
    @State private var problem: String?
    @State private var viewing: Challenge.Check?

    var body: some View {
        let recent = Array(challenge.checks.sorted { ($0.day, $0.who) > ($1.day, $1.who) }.prefix(14))
        if !recent.isEmpty {
            PlanCard(title: "Check-ins") {
                ForEach(recent, id: \.feedId) { check in
                    row(check)
                    if check.feedId != recent.last?.feedId { Divider() }
                }
                if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
            }
            .fullScreenCover(item: $viewing) { check in
                ProofViewer(challenge: challenge, check: check, me: me)
            }
        }
    }

    private func row(_ check: Challenge.Check) -> some View {
        let name = ChallengeText.who(check.who, in: challenge, me: me)
        let mine = check.reactions.first { $0.from == me }?.emoji
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Avatar(name: name, id: check.who, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(name) checked in \(challenge.emoji)").font(.subheadline.weight(.semibold))
                    Text(ChallengeText.day(check.day, today: challenge.today)).font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if let photo = check.photoId {
                    Button { viewing = check } label: {
                        ChallengePhoto(challenge: challenge, id: photo, height: 52)
                            .frame(width: 52)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("See \(name)'s photo")
                }
            }
            if !check.tags.isEmpty {
                Text(check.tags.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if check.photoId == nil, check.who == me, check.day != challenge.today, challenge.photos, challenge.state == .on,
               check.day >= ChallengeDays.add(challenge.today, -1) {
                // Yesterday's still open for a photo (today's is in the Today card).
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

extension Challenge.Check: Identifiable {
    /// One check-in per person per day.
    var feedId: String { "\(who)|\(day)" }
    var id: String { feedId }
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
            Text(challenge.endedEarly == true ? "🏁 NOT COMPLETED" : "🏁 IT'S DONE")
                .font(.caption.weight(.heavy)).tracking(0.5).foregroundStyle(Theme.onPrimarySoft)
            if challenge.endedEarly == true {
                // B4: everyone else left, so it ended with what happened so far.
                Text("Everyone else left, so it ended early. Here’s how it went.")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onPrimarySoft)
            }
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
