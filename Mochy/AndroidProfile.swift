import SwiftUI

struct MochyProfileScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @AppStorage("username") private var username = ""
    @AppStorage("profile.code") private var code = ""
    @AppStorage("profile.created") private var joined = 0.0
    @State private var edit = false
    @State private var draft = ""
    @State private var detail = false
    @Namespace private var profileMotion
    let exportLibrary: () -> Void

    private var name: String { username.nonEmpty ?? "Listener" }

    var body: some View {
        ScrollView {
            VStack(spacing: 19) {
                profilePanel
                VStack(spacing: 15) {
                    NavigationLink { HistoryScreen() } label: { listeningCard }.buttonStyle(.plain)
                    NavigationLink { MochyAboutScreen() } label: { versionCard }.buttonStyle(.plain)
                    NavigationLink {
                        SettingsScreen(exportLibrary: exportLibrary, editProfile: presentEdit)
                    } label: { MochyPageCard(title: "Settings", detail: nil, icon: "gearshape") }
                        .buttonStyle(.plain).accessibilityIdentifier("profile-settings")
                }.padding(.horizontal, 18)
            }.padding(.bottom, 18)
        }
        .scrollIndicators(.hidden)
        .scaleEffect(detail && !reduceMotion ? 1.14 : 1)
        .accessibilityHidden(detail)
        .allowsHitTesting(!detail)
        .overlay {
            if detail { profileDetails }
        }
        .foregroundStyle(.white)
        .background(MochyUI.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if code.isEmpty { code = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).uppercased() }
            if joined == 0 { joined = Date().timeIntervalSince1970 }
        }
        .alert("Edit profile", isPresented: $edit) {
            TextField("Display name", text: $draft)
            Button("Save") { username = draft.trimmingCharacters(in: .whitespacesAndNewlines) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var profilePanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            MochyGlyph(name: "MochyMark", width: 27, height: 28)
            Text("Hello again, \(name)!").font(MochyUI.font(25, .bold, relative: .title2)).tracking(-0.8)
            Button { showDetails(true) } label: {
                VStack(alignment: .leading, spacing: 14) {
                    Text("PROFILE  \(code)").font(.system(size: 9, design: .monospaced))
                        .tracking(0.3).foregroundStyle(.white.opacity(0.56)).lineLimit(1)
                        .matchedGeometryEffect(id: "number", in: profileMotion, isSource: !detail)
                    HStack(alignment: .center, spacing: 16) {
                        identityPhoto(size: 82)
                            .matchedGeometryEffect(id: "photo", in: profileMotion, isSource: !detail)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("ID CARD OF").font(.system(size: 9, design: .monospaced))
                                .tracking(1).foregroundStyle(.white.opacity(0.54))
                            HStack(spacing: 5) {
                                Text(name).font(MochyUI.font(18, .bold)).lineLimit(1)
                                    .matchedGeometryEffect(id: "name", in: profileMotion, isSource: !detail)
                                Image(systemName: "pencil").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                            }
                            if joined > 0 {
                                Text("Joined at \(Date(timeIntervalSince1970: joined).formatted(date: .abbreviated, time: .omitted))")
                                    .font(MochyUI.font(10)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: 0x2D2D2F), in: RoundedRectangle(cornerRadius: 26))
            }
            .opacity(detail ? 0 : 1)
            .buttonStyle(MochyPressStyle(scale: 0.965))
            .accessibilityLabel("Open profile")
        }
        .padding(.top, 30).padding(.horizontal, 31).padding(.bottom, 29)
        .background {
            ZStack(alignment: .trailing) {
                Color(hex: 0x191919)
                ProfileDotPattern().stroke(.white.opacity(0.18), lineWidth: 1)
                Text("MOCHY").font(MochyUI.font(102, .bold)).tracking(-6)
                    .foregroundStyle(.white.opacity(0.045)).fixedSize().rotationEffect(.degrees(90))
                    .offset(x: 131, y: 25).accessibilityHidden(true)
            }.clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28))
            .ignoresSafeArea(edges: .top)
        }
    }

    private var profileDetails: some View {
        ZStack(alignment: .topLeading) {
            Color(hex: 0x191919).ignoresSafeArea().transition(.opacity)
            ProfileDotPattern().stroke(.white.opacity(0.18), lineWidth: 1)
                .allowsHitTesting(false).accessibilityHidden(true)
            ScrollView {
                VStack(spacing: 18) {
                    identityPhoto(size: 116).matchedGeometryEffect(id: "photo", in: profileMotion)
                    Text(name).font(MochyUI.font(34, .bold, relative: .largeTitle))
                        .matchedGeometryEffect(id: "name", in: profileMotion)
                    Text("PROFILE  \(code)").font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(MochyUI.secondary).matchedGeometryEffect(id: "number", in: profileMotion)
                    Button("Edit profile", action: presentEdit)
                        .font(MochyUI.font(14, .semibold))
                        .padding(.horizontal, 17).frame(height: 39)
                        .background(.white.opacity(0.15), in: Capsule())
                        .buttonStyle(MochyPressStyle(scale: 0.95))
                }
                .padding(.top, 65)
                .frame(maxWidth: .infinity)
            }.scrollIndicators(.hidden)
            Button { showDetails(false) } label: {
                Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }.buttonStyle(MochyPressStyle(scale: 0.9)).accessibilityLabel("Back to Mochy")
                .padding(.leading, 21).padding(.top, 13)
        }
        .accessibilityAction(.escape) { showDetails(false) }
        .transition(.opacity)
    }

    private func identityPhoto(size: CGFloat) -> some View {
        Circle().fill(.white.opacity(0.13)).frame(width: size, height: size)
            .overlay { MochyGlyph(name: "AndroidPerson", width: size * 0.32).foregroundStyle(.white.opacity(0.47)) }
            .accessibilityHidden(true)
    }

    private func showDetails(_ show: Bool) {
        withAnimation(motion.animate(.timingCurve(0.2, 0, 0, 1, duration: show ? 0.76 : 0.64))) {
            detail = show
        }
    }

    private var listeningCard: some View {
        let totalMinutes = max(0, Int((library.data.listeningSeconds ?? 0) / 60))
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(totalMinutes / 60)").font(MochyUI.font(42, .bold))
                    Text("h").font(MochyUI.font(16, .semibold))
                    Rectangle().fill(.white.opacity(0.24)).frame(width: 1, height: 32).padding(.horizontal, 8)
                    Text("\(totalMinutes % 60)").font(MochyUI.font(42, .bold)).monospacedDigit()
                    Text("m").font(MochyUI.font(16, .semibold))
                }.lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                Text("Total listening\ntime").font(.system(size: 11, design: .monospaced))
                    .multilineTextAlignment(.trailing).foregroundStyle(MochyUI.secondary)
            }
            Rectangle().fill(MochyUI.divider).frame(height: 1)
            Text("View Stats  ›").font(MochyUI.font(12, .medium)).foregroundStyle(MochyUI.secondary)
        }.padding(21).background(Color(hex: 0x111111), in: RoundedRectangle(cornerRadius: 22))
    }

    private var versionCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text("Version & about app").font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary)
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                    .font(MochyUI.font(37, .bold)).tracking(-1.5)
            }
            Spacer()
            Text("About app").font(MochyUI.font(11, .semibold))
                .padding(.horizontal, 12).frame(height: 29)
                .background(.white.opacity(0.21), in: Capsule())
        }.padding(21).background(Color(hex: 0x111111), in: RoundedRectangle(cornerRadius: 22))
    }

    private func presentEdit() {
        draft = username
        edit = true
    }
}

private struct ProfileDotPattern: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: 12.0, to: rect.width, by: 24) {
            for y in stride(from: 13.0, to: rect.height, by: 24) {
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + 0.8, y: y))
            }
        }
        return path
    }
}

struct SettingsScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @AppStorage("appearance") private var appearance = "Dark"
    @AppStorage("playerStyle") private var playerStyle = "Artwork"
    @AppStorage("pauseSearchHistory") private var pauseSearchHistory = false
    @State private var query = ""
    let exportLibrary: () -> Void
    let editProfile: () -> Void

    private let categories: [(title: String, icon: String)] = [
        ("Playback", "waveform"), ("App behaviour", "gearshape"), ("Customisation", "paintpalette"),
        ("Storage", "list.bullet.rectangle"), ("Profile", "person.crop.circle"), ("About app", "info.circle")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    MochyGlyph(name: "MochyMark", width: 27)
                    Spacer()
                    ProfileAvatar(action: editProfile)
                }
                Text("Settings").font(MochyUI.font(34, .bold, relative: .largeTitle)).tracking(-1.2)
                    .accessibilityAddTraits(.isHeader)
                MochySearchField(placeholder: "Search settings", identifier: "settings-search", text: $query)
                ForEach(categories.filter { query.nonEmpty == nil || $0.title.localizedCaseInsensitiveContains(query) }, id: \.title) { item in
                    NavigationLink {
                        category(item.title)
                    } label: {
                        MochyPageCard(title: item.title, detail: nil, icon: item.icon)
                    }.buttonStyle(.plain)
                        .accessibilityIdentifier("settings-\(item.title.lowercased())")
                }
            }.padding(MochyUI.margin)
        }
        .foregroundStyle(.white).background(MochyUI.page.ignoresSafeArea())
        .scrollIndicators(.hidden).navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func category(_ title: String) -> some View {
        if title == "About app" {
            MochyAboutScreen()
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch title {
                    case "Playback":
                        Toggle("Autoplay similar music", isOn: $player.autoplay)
                            .padding(17).background(MochyUI.tileHigh, in: RoundedRectangle(cornerRadius: 19))
                    case "App behaviour":
                        Toggle("Pause search history", isOn: $pauseSearchHistory).settingsRow()
                        NavigationLink { HistoryScreen() } label: {
                            MochyPageCard(title: "Listening activity", detail: nil, icon: "clock")
                        }.buttonStyle(.plain)
                    case "Customisation":
                        Picker("Theme", selection: $appearance) {
                            ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                        }.settingsRow()
                        Picker("Player style", selection: $playerStyle) {
                            Text("Flagship").tag("Artwork")
                            Text("Compact").tag("Compact")
                        }.settingsRow()
                        AnimationSettingsSection()
                    case "Storage":
                        Button(action: exportLibrary) {
                            MochyPageCard(title: "Export library", detail: "Liked songs and playlists as CSV", icon: "square.and.arrow.up")
                        }.buttonStyle(.plain)
                    default:
                        Button(action: editProfile) {
                            MochyPageCard(title: "Edit profile", detail: nil, icon: "pencil")
                        }.buttonStyle(.plain)
                    }
                }.padding(MochyUI.margin)
            }.foregroundStyle(.white)
                .background(MochyUI.page.ignoresSafeArea())
                .navigationTitle(title)
        }
    }
}

private struct MochyAboutScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Link(destination: URL(string: "https://github.com/realidkroo/mochy-music")!) {
                    MochyPageCard(title: "Mochy Music", detail: "Original app by realidkroo", icon: "music.note")
                }
                Link(destination: URL(string: "https://github.com/babariakhushal551-debug/mochy-ios")!) {
                    MochyPageCard(title: "Source and credits", detail: "GPL-3.0", icon: "chevron.left.forwardslash.chevron.right")
                }
                Text("Mochy Music by realidkroo. Based on ViviMusic and Metrolist. Licensed under GPL-3.0.")
                    .font(MochyUI.font(13)).foregroundStyle(MochyUI.secondary).padding(.top, 8)
            }.padding(MochyUI.margin)
        }.foregroundStyle(.white).background(MochyUI.page.ignoresSafeArea()).navigationTitle("About app")
    }
}

private extension View {
    func settingsRow() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .font(MochyUI.font(15, .medium)).padding(17)
            .background(MochyUI.tileHigh, in: RoundedRectangle(cornerRadius: 19))
    }
}
