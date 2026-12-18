import AVFoundation
import SwiftUI

enum SettingsPage: Hashable {
    case general
    case alphabet(String)
    case about
}

/// Which page Settings shows, so the menu can open it at a given alphabet.
final class SettingsRouter: ObservableObject {
    @Published var page: SettingsPage? = .general
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: Updater
    @ObservedObject var router: SettingsRouter
    var onShowWelcome: () -> Void

    var body: some View {
        NavigationSplitView {
            List(selection: $router.page) {
                Label { Text(tr("settings.general")) } icon: { icon(SidebarSymbol(systemName: "gearshape.fill")) }
                    .tag(SettingsPage.general)
                Section(tr("settings.alphabets")) {
                    ForEach(model.profiles, id: \.id) { profile in
                        Label { Text(profile.name) } icon: { icon(BadgeChip(text: profile.badge, height: 20)) }
                            .tag(SettingsPage.alphabet(profile.id))
                    }
                }
                Section {
                    Label {
                        Text(tr("settings.about"))
                    } icon: {
                        icon(Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 22, height: 22))
                    }
                    .tag(SettingsPage.about)
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 220, max: 260)
        } detail: {
            switch router.page ?? .general {
            case .general:
                GeneralSettings(model: model, updater: updater)
            case let .alphabet(id):
                AlphabetSettings(model: model, profileId: id).id(id)
            case .about:
                AboutPage(onShowWelcome: onShowWelcome)
            }
        }
        .frame(minWidth: 780, minHeight: 540)
        // A new language redraws the whole window; the page shown is kept by the router.
        .id(model.language)
    }

    /// Sidebar icons share one width so the titles line up.
    private func icon(_ view: some View) -> some View {
        view.frame(width: 30)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: Updater
    @State private var problem: String?
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        Form {
            Section {
                Picker(tr("language.title"), selection: $model.language) {
                    ForEach(Strings.languages) { Text($0.name).tag($0.id) }
                }
            } footer: {
                Text(tr("language.note"))
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker(tr("settings.typeIn"), selection: Binding(
                    get: { model.activeId ?? "" },
                    set: { model.select($0.isEmpty ? nil : $0) }
                )) {
                    Text(tr("settings.englishOff")).tag("")
                    Divider()
                    ForEach(model.profiles, id: \.id) { Text($0.name).tag($0.id) }
                }
                LabeledContent(tr("settings.switch")) {
                    KeySentence(key: "mac.settings.tapKey")
                }
                LabeledContent(tr("mac.menu.convert")) {
                    KeySentence(key: "mac.settings.convertKey")
                }
            } footer: {
                Text(tr("mac.settings.switchNote"))
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(tr("dictation.toggle"), isOn: $model.dictationOn)
                Picker(tr("dictation.language"), selection: $model.dictationLanguage) {
                    ForEach(DictationLanguage.allCases) { Text($0.name).tag($0) }
                }
                .disabled(!model.dictationOn)
                Picker(tr("dictation.alphabet"), selection: $model.uzbekAlphabet) {
                    ForEach(UzbekAlphabet.allCases) { Text($0.name).tag($0) }
                }
                .disabled(!model.dictationOn || model.dictationLanguage == .english || model.dictationLanguage == .russian)
                LabeledContent(tr("dictation.how")) {
                    KeySentence(key: "mac.dictation.holdKey")
                }
                LabeledContent(tr("dictation.handsFree")) {
                    KeySentence(key: "mac.dictation.handsFreeKey")
                }
                LabeledContent(tr("mac.dictation.microphone")) {
                    switch microphone {
                    case .authorized:
                        Label(tr("mac.settings.allowed"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .notDetermined:
                        Text(tr("mac.dictation.askFirst")).foregroundStyle(.secondary)
                    default:
                        Button(tr("mac.openSystemSettings")) { model.openMicrophoneSettings() }
                    }
                }
            } header: {
                Text(tr("dictation.title"))
            } footer: {
                Text(tr("dictation.note"))
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(tr("mac.settings.access")) {
                    if model.hasAccess {
                        Label(tr("mac.settings.allowed"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button(tr("mac.openSystemSettings")) { model.openAccessibilitySettings() }
                    }
                }
                Toggle(tr("mac.settings.login"), isOn: Binding(
                    get: { model.opensAtLogin },
                    set: { on in
                        do { try model.setOpensAtLogin(on) } catch { problem = describe(error) }
                    }
                ))
            } footer: {
                if !model.hasAccess {
                    Text(tr("mac.settings.accessNote"))
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle(tr("mac.update.auto"), isOn: $updater.checksAutomatically)
                LabeledContent(updateStatus) {
                    switch updater.status {
                    case let .available(version):
                        Button(tr("mac.update.menu", version)) { if let release = updater.release { updater.install(release) } }
                    case .downloading, .checking:
                        ProgressView().controlSize(.small)
                    default:
                        Button(tr("mac.update.checkNow")) { updater.check(byHand: false) }
                    }
                }
            } header: {
                Text(tr("mac.update.title"))
            } footer: {
                Text(tr("mac.update.note"))
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(tr("settings.rulesFile")) {
                    HStack {
                        Button(tr("mac.showInFinder")) { NSWorkspace.shared.activateFileViewerSelecting([model.store.url]) }
                        Button(tr("mac.openAsText")) { openAsText() }
                    }
                }
            } footer: {
                Text(tr("settings.rulesFileNote"))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tr("settings.general"))
        .onAppear { model.refreshLoginItem() }
        // Coming back from System Settings: show whether the microphone is allowed now.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        }
        .alert(tr("mac.settings.loginError"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(tr("common.ok")) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private var updateStatus: String {
        switch updater.status {
        case .upToDate: return tr("mac.update.latest", updater.version)
        case let .available(version): return tr("mac.update.available", version)
        case let .downloading(version, percent): return tr("mac.update.downloading", version, percent)
        case .failed: return tr("mac.update.checkFailed")
        default: return tr("about.version", updater.version)
        }
    }

    private func openAsText() {
        let url = model.store.url
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

// MARK: - One alphabet's rules

/// The rule being added or edited in the popover.
struct RuleDraft {
    /// Which key the popover points at: a rule's id, or "add".
    var anchor: String
    var original: RuleItem?
    var key: String
    var value: String
    var place: RulePlace

    static func new() -> RuleDraft { RuleDraft(anchor: "add", original: nil, key: "", value: "", place: .anywhere) }
    static func editing(_ item: RuleItem) -> RuleDraft {
        RuleDraft(anchor: item.id, original: item, key: item.key, value: item.value, place: item.place)
    }
}

private struct RuleSection: Identifiable {
    let id: String
    let title: String
    let note: String
    let items: [RuleItem]
}

private struct AlphabetSettings: View {
    @ObservedObject var model: AppModel
    let profileId: String

    @State private var testText = Samples.words
    @State private var search = ""
    @State private var draft: RuleDraft?
    @State private var confirmRestore = false
    @State private var problem: String?

    var body: some View {
        if let profile = model.profile(withId: profileId) {
            page(profile)
                .navigationTitle(profile.name)
        } else {
            Text(tr("alphabet.missing"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func page(_ profile: Profile) -> some View {
        let sections = self.sections(profile)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(profile)
                tester(profile)

                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField(tr("alphabet.search"), text: $search)
                            .textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.secondary.opacity(0.1)))
                    .frame(width: 220)
                    Spacer()
                    Button {
                        draft = .new()
                    } label: {
                        Label(tr("alphabet.add"), systemImage: "plus")
                    }
                    .popover(isPresented: isEditing("add"), arrowEdge: .bottom) { editor(profile) }
                }

                if sections.isEmpty {
                    Text(search.isEmpty ? tr("alphabet.empty") : tr("alphabet.noMatch", search))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 30)
                }

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(section.title).font(.headline)
                        Text(section.note).font(.callout).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 66, maximum: 66), spacing: 10)],
                                  alignment: .leading, spacing: 12) {
                            ForEach(section.items) { item in
                                Button {
                                    draft = .editing(item)
                                } label: {
                                    RuleKeyFace(typed: item.key, result: item.value)
                                }
                                .buttonStyle(KeyButtonStyle(highlighted: draft?.anchor == item.id))
                                .popover(isPresented: isEditing(item.id), arrowEdge: .bottom) { editor(profile) }
                                .help("\(item.key) → \(item.value)")
                            }
                        }
                        .padding(.top, 10)
                    }
                }

                if let original = model.original(of: profile.id) {
                    HStack {
                        Spacer()
                        Button(tr("alphabet.restore")) { confirmRestore = true }
                            .disabled(original == profile)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
        .alert(tr("alphabet.restore.title", profile.name), isPresented: $confirmRestore) {
            Button(tr("alphabet.restore.confirm"), role: .destructive) { report { try model.restoreOriginal(profile.id) } }
            Button(tr("common.cancel"), role: .cancel) {}
        } message: {
            Text(tr("alphabet.restore.body"))
        }
        .alert(tr("alphabet.saveError"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(tr("common.ok")) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private func header(_ profile: Profile) -> some View {
        HStack(alignment: .center, spacing: 14) {
            BadgeChip(text: profile.badge, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name).font(Brand.rounded(22, .bold))
                Text(trPlural("alphabet.ruleCount", profile.ruleCount))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.activeId == profile.id {
                Label(tr("alphabet.inUse"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Brand.teal)
                    .font(.system(size: 13, weight: .semibold))
            } else {
                Button(tr("alphabet.use")) { model.select(profile.id) }
            }
        }
    }

    /// Type here to see what the rules do; the result updates with every key and every edit.
    private func tester(_ profile: Profile) -> some View {
        let result = Samples.convert(testText, with: profile)
        return VStack(alignment: .leading, spacing: 6) {
            TextField(tr("alphabet.testPlaceholder"), text: $testText)
                .textFieldStyle(.plain)
                .font(Brand.rounded(15))
                .foregroundStyle(.secondary)
            Text(result.isEmpty ? " " : result)
                .font(Brand.rounded(28, .semibold))
                .foregroundStyle(Brand.ink)
                .lineLimit(2)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private func sections(_ profile: Profile) -> [RuleSection] {
        let query = Transliterator.normalize(search.trimmingCharacters(in: .whitespaces))
        func matching(_ items: [RuleItem]) -> [RuleItem] {
            query.isEmpty ? items : items.filter { $0.key.contains(query) || $0.value.lowercased().contains(query) }
        }
        let anywhere = matching(profile.items(.anywhere))
        let vowels = (profile.vowels ?? "").map(String.init).joined(separator: " ")
        return [
            RuleSection(id: "combos", title: tr("alphabet.combos"),
                        note: tr("alphabet.combos.note"),
                        items: anywhere.filter { $0.key.count > 1 }),
            RuleSection(id: "single", title: tr("alphabet.single"),
                        note: tr("alphabet.single.note"),
                        items: anywhere.filter { $0.key.count == 1 }),
            RuleSection(id: "start", title: tr("alphabet.wordStart"),
                        note: tr("alphabet.wordStart.note"),
                        items: matching(profile.items(.wordStart))),
            RuleSection(id: "vowel", title: tr("alphabet.afterVowel"),
                        note: tr("alphabet.afterVowel.note", vowels),
                        items: matching(profile.items(.afterVowel))),
        ].filter { !$0.items.isEmpty }
    }

    // MARK: Editing

    private func isEditing(_ anchor: String) -> Binding<Bool> {
        // A popover that closes only clears its own rule, not one another key just opened.
        Binding(get: { draft?.anchor == anchor }, set: { if !$0 && draft?.anchor == anchor { draft = nil } })
    }

    private func editor(_ profile: Profile) -> some View {
        RuleEditor(
            initial: draft ?? .new(),
            profile: profile,
            onSave: { save($0, in: profile) },
            onDelete: { delete($0, in: profile) },
            onCancel: { draft = nil }
        )
    }

    /// Returns a message to show in the editor, or nil when the rule was saved.
    private func save(_ d: RuleDraft, in profile: Profile) -> String? {
        let key = Transliterator.normalize(d.key.trimmingCharacters(in: .whitespacesAndNewlines))
        let value = d.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key.isEmpty { return tr("rule.needKey") }
        if key.contains(where: \.isWhitespace) { return tr("rule.noSpaces") }
        if value.isEmpty { return tr("rule.needValue") }

        var updated = profile
        if let original = d.original {
            var table = updated.table(original.place)
            table[original.key] = nil
            updated.setTable(original.place, table)
        }
        var table = updated.table(d.place)
        if let existing = table[key] {
            return tr("rule.exists", key, existing)
        }
        table[key] = value
        updated.setTable(d.place, table)
        do {
            try model.update(updated)
            draft = nil
            return nil
        } catch {
            return describe(error)
        }
    }

    private func delete(_ item: RuleItem, in profile: Profile) {
        var updated = profile
        var table = updated.table(item.place)
        table[item.key] = nil
        updated.setTable(item.place, table)
        draft = nil
        report { try model.update(updated) }
    }

    private func report(_ work: () throws -> Void) {
        do { try work() } catch { problem = describe(error) }
    }
}

// MARK: - Rule editor popover

struct RuleEditor: View {
    /// The editor's own copy: typing here never touches the page, so a field that saves
    /// itself while the popover closes can't reopen anything. Only Save/Add hands it back.
    @State private var draft: RuleDraft
    let profile: Profile
    let onSave: (RuleDraft) -> String?
    let onDelete: (RuleItem) -> Void
    let onCancel: () -> Void

    init(initial: RuleDraft, profile: Profile, onSave: @escaping (RuleDraft) -> String?,
         onDelete: @escaping (RuleItem) -> Void, onCancel: @escaping () -> Void) {
        _draft = State(initialValue: initial)
        self.profile = profile
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
    }

    @State private var message: String?
    @FocusState private var focus: Field?
    private enum Field { case key, value }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                RuleKeyFace(typed: draft.key.isEmpty ? " " : Transliterator.normalize(draft.key),
                            result: draft.value.isEmpty ? "?" : draft.value.lowercased(),
                            width: 58, height: 54)
                    .keycap(depth: 3, radius: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.original == nil ? tr("rule.new") : tr("rule.edit")).font(.headline)
                    Text(capitalsHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text(tr("rule.youType")).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    TextField("sh", text: $draft.key)
                        .textFieldStyle(.roundedBorder)
                        .font(Brand.rounded(15))
                        .focused($focus, equals: .key)
                }
                GridRow {
                    Text(tr("rule.youGet")).foregroundStyle(.secondary)
                    TextField(placeholder, text: $draft.value)
                        .textFieldStyle(.roundedBorder)
                        .font(Brand.rounded(15))
                        .focused($focus, equals: .value)
                }
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    LetterPalette(letters: LetterPalette.letters(for: profile)) { draft.value += $0 }
                }
                if profile.hasVowels {
                    GridRow(alignment: .firstTextBaseline) {
                        Text(tr("rule.where")).foregroundStyle(.secondary)
                        Picker(tr("rule.where"), selection: $draft.place) {
                            Text(tr("rule.anywhere")).tag(RulePlace.anywhere)
                            Text(tr("alphabet.wordStart")).tag(RulePlace.wordStart)
                            Text(tr("alphabet.afterVowel")).tag(RulePlace.afterVowel)
                        }
                        .labelsHidden()
                        .pickerStyle(.radioGroup)
                    }
                }
            }

            if let message {
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if let original = draft.original {
                    Button(tr("rule.delete"), role: .destructive) { onDelete(original) }
                }
                Spacer()
                Button(tr("common.cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(draft.original == nil ? tr("rule.addButton") : tr("rule.save")) { message = onSave(draft) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 400)
        .onAppear { focus = draft.original == nil ? .key : .value }
    }

    /// "Capitals follow automatically: Sh → Ш, SH → Ш." using this alphabet's own rules.
    private var capitalsHint: String {
        guard let key = profile.items(.anywhere).first(where: { $0.key.count >= 2 && $0.key.allSatisfy(\.isLetter) })?.key else {
            return tr("rule.capitals")
        }
        let engine = Transliterator(profile: profile)
        let title = key.prefix(1).uppercased() + key.dropFirst()
        let upper = key.uppercased()
        return tr("rule.capitalsExample", title, engine.convert(title), upper, engine.convert(upper))
    }

    private var placeholder: String {
        LetterPalette.letters(for: profile).first ?? ""
    }
}

/// Letters to click into "You get", since an English keyboard can't type them directly.
private struct LetterPalette: View {
    let letters: [String]
    let pick: (String) -> Void

    static func letters(for profile: Profile) -> [String] {
        let written = profile.rules.values.joined().unicodeScalars
        let cyrillic = written.contains { (0x0400...0x04FF).contains($0.value) }
        return cyrillic
            ? "абвгдеёжзийклмнопрстуфхцчшщъыьэюяўқғҳ".map(String.init)
            : ["ʻ", "ʼ", "oʻ", "gʻ", "ö", "ğ", "ş", "ç", "ü", "ı", "ñ", "ä"]
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(20), spacing: 4), count: 11), alignment: .leading, spacing: 6) {
            ForEach(letters, id: \.self) { letter in
                Button { pick(letter) } label: {
                    Text(letter)
                        .font(Brand.rounded(12, .medium))
                        .foregroundStyle(Brand.ink)
                        .frame(width: 20, height: 19)
                }
                .buttonStyle(KeyButtonStyle(depth: 1.5, radius: 5))
                .help(tr("rule.addLetter", letter))
            }
        }
    }
}

// MARK: - About

private struct AboutPage: View {
    var onShowWelcome: () -> Void

    private var version: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
            Text("Harf").font(Brand.rounded(30, .bold))
            Text(tr("about.version", version)).foregroundStyle(.secondary)
            Text(tr("about.body"))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
                .padding(.top, 6)
            Text(tr("mac.about.speech"))
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
                .padding(.top, 4)
            Link("github.com/dkaraush/tinyasr", destination: URL(string: "https://github.com/dkaraush/tinyasr")!)
                .font(.caption)
            Button(tr("about.showWelcome"), action: onShowWelcome)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(tr("settings.about"))
    }
}
