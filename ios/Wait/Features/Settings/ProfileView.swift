import SwiftUI

/// You: what wait. knows about you and your day, your places, and how you sort your
/// life. The personal stuff; Settings keeps the technical stuff.
struct ProfileView: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Areas.enabledKey) private var areasOn = false
    @AppStorage(AreaFilter.storageKey) private var areaFilter = ""
    @AppStorage(LocationLevel.storageKey) private var locationLevel = LocationLevel.search.rawValue
    @State private var showsTutorial = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        MemoryView()
                    } label: {
                        Label("What wait. knows about you", systemImage: "brain")
                    }
                } footer: {
                    Text("What you like, your people, your routines, and the hours your day runs.")
                }

                Section {
                    NavigationLink {
                        LocationSettingsView()
                    } label: {
                        LabeledContent {
                            Text(LocationLevel(rawValue: locationLevel)?.title ?? "")
                        } label: {
                            Label("My places & location", systemImage: "location")
                        }
                    }
                }

                Section {
                    Button {
                        showsTutorial = true
                    } label: {
                        Label("How wait. works", systemImage: "sparkles")
                    }
                }

                Section {
                    NavigationLink {
                        WakeUpDefaultsView()
                    } label: {
                        Label("Wake-ups", systemImage: "alarm")
                    }
                } footer: {
                    Text("How long and how pushy the morning check-ins are, and a practice run.")
                }

                Section {
                    Toggle(isOn: $areasOn) {
                        Label("Separate school & work", systemImage: "square.split.2x1")
                    }
                    .onChange(of: areasOn) { _, on in
                        if !on { areaFilter = "" }
                    }
                } footer: {
                    Text(areasOn
                         ? "Things can be General, School or Work. Home gets chips to see just one, and the editor gets a picker."
                         : "For when school or work should stay apart from everything else. Off, there's nothing extra to think about.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("You")
            .fullScreenCover(isPresented: $showsTutorial) { OnboardingView() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }
}
