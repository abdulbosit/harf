import SwiftUI

/// First launch: allow access, choose an alphabet, try it.
struct WelcomeView: View {
    @ObservedObject var model: AppModel
    var onFinish: () -> Void
    var onOpenSettings: () -> Void

    enum Step: Int, CaseIterable {
        case access, alphabet, tryIt

        var title: String {
            switch self {
            case .access: return tr("mac.welcome.step.access")
            case .alphabet: return tr("welcome.step.alphabet")
            case .tryIt: return tr("welcome.step.try")
            }
        }
    }

    @State private var step: Step

    init(model: AppModel, step: Step = .access, onFinish: @escaping () -> Void, onOpenSettings: @escaping () -> Void) {
        self.model = model
        self._step = State(initialValue: step)
        self.onFinish = onFinish
        self.onOpenSettings = onOpenSettings
    }

    var body: some View {
        VStack(spacing: 0) {
            TypingDemo(profile: model.activeProfile ?? model.profiles.first)
                .frame(height: 196)
                .overlay(alignment: .topTrailing) {
                    LanguageBar(model: model)
                        .padding(.top, 12)
                        .padding(.trailing, 14)
                }

            VStack(alignment: .leading, spacing: 0) {
                StepBar(current: step, accessDone: model.hasAccess)
                    .padding(.bottom, 22)

                Group {
                    switch step {
                    case .access: AccessStep(model: model)
                    case .alphabet: AlphabetStep(model: model)
                    case .tryIt: TryStep(model: model, goToAccess: { step = .access })
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                footer
            }
            .padding(.horizontal, 40)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .frame(width: 640, height: 620)
        .background(Color(nsColor: .windowBackgroundColor))
        // A new language redraws everything below; the step is kept, because it lives above this.
        .id(model.language)
    }

    private var footer: some View {
        HStack {
            if step != .access {
                Button(tr("common.back")) { step = Step(rawValue: step.rawValue - 1)! }
                    .controlSize(.large)
            }
            Spacer()
            switch step {
            case .access:
                if !model.hasAccess {
                    Button(tr("mac.welcome.setUpLater")) { step = .alphabet }
                        .controlSize(.large)
                }
                Button(tr("common.continue")) { step = .alphabet }
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.hasAccess)
            case .alphabet:
                Button(tr("common.continue")) { step = .tryIt }
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            case .tryIt:
                Button(tr("common.settings"), action: onOpenSettings)
                    .controlSize(.large)
                Button(tr("common.done"), action: onFinish)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

// MARK: - The typing demo at the top

/// Keys of a Latin word appear one by one while the converted word grows beneath them.
/// Plays once when the window opens and again when the alphabet changes.
private struct TypingDemo: View {
    let profile: Profile?
    private let word = "o'zbekcha"
    @State private var typed = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let raw = String(word.prefix(typed))
        let output = profile.map { Samples.convert(raw, with: $0) } ?? raw
        ZStack {
            Brand.tile
            VStack(spacing: 18) {
                HStack(spacing: 7) {
                    ForEach(Array(word.enumerated()), id: \.offset) { index, ch in
                        Keycap(label: String(ch), size: 34)
                            .opacity(index < typed ? 1 : 0.22)
                            .scaleEffect(index == typed - 1 ? 1.06 : 1)
                    }
                }
                .environment(\.colorScheme, .light)
                Text(output.isEmpty ? " " : output)
                    .font(Brand.rounded(48, .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                    .contentTransition(.identity)
            }
            .padding(.top, 18) // clear of the window's close button
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("welcome.demo.a11y", word, profile.map { Samples.convert(word, with: $0) } ?? word))
        .task(id: profile?.id) { await play() }
    }

    @MainActor
    private func play() async {
        if reduceMotion {
            typed = word.count
            return
        }
        typed = 0
        try? await Task.sleep(nanoseconds: 450_000_000)
        for i in 1...word.count {
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.12)) { typed = i }
            try? await Task.sleep(nanoseconds: 170_000_000)
        }
    }
}

// MARK: - Step indicator

private struct StepBar: View {
    let current: WelcomeView.Step
    let accessDone: Bool

    var body: some View {
        HStack(spacing: 10) {
            ForEach(WelcomeView.Step.allCases, id: \.self) { step in
                let done = step.rawValue < current.rawValue && (step != .access || accessDone)
                let isCurrent = step == current
                HStack(spacing: 7) {
                    ZStack {
                        Circle().fill(isCurrent || done ? Brand.deepBlue : Color.secondary.opacity(0.18))
                        if done {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                        } else {
                            Text("\(step.rawValue + 1)").font(Brand.rounded(11, .bold))
                        }
                    }
                    .foregroundStyle(isCurrent || done ? Color.white : Color.secondary)
                    .frame(width: 20, height: 20)
                    Text(step.title)
                        .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                }
                if step != WelcomeView.Step.allCases.last {
                    Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 28, height: 1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("welcome.step.a11y", current.rawValue + 1, WelcomeView.Step.allCases.count, current.title))
    }
}

// MARK: - Step 1: access

private struct AccessStep: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("mac.access.title"))
                .font(Brand.rounded(24, .bold))
            Text(tr("mac.access.body"))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 520, alignment: .leading)

            if model.hasAccess {
                Label(tr("mac.access.granted"), systemImage: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.green)
                    .padding(.top, 8)
            } else {
                HStack(spacing: 14) {
                    Button(tr("mac.openSystemSettings")) { model.openAccessibilitySettings() }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(tr("mac.access.waiting")).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)
                Text(tr("mac.access.tip"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 520, alignment: .leading)
            }
        }
    }
}

// MARK: - Step 2: alphabet

private struct AlphabetStep: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("welcome.choose.title"))
                .font(Brand.rounded(24, .bold))
            Text(tr("mac.choose.body"))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach(model.profiles, id: \.id) { profile in
                    AlphabetChoice(profile: profile, selected: profile.id == model.activeId) {
                        model.select(profile.id)
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}

struct AlphabetChoice: View {
    let profile: Profile
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(selected ? Brand.deepBlue : Color.secondary)
                BadgeChip(text: profile.badge, height: 28)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).font(.system(size: 13, weight: .semibold))
                    Text(Samples.convert(Samples.words, with: profile))
                        .font(Brand.rounded(16, .medium))
                        .foregroundStyle(Brand.ink)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Brand.turquoise.opacity(0.12) : Color.secondary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Brand.deepBlue.opacity(0.55) : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Step 3: try it

private struct TryStep: View {
    @ObservedObject var model: AppModel
    var goToAccess: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("welcome.step.try"))
                .font(Brand.rounded(24, .bold))

            if !model.hasAccess {
                Label(tr("mac.try.noAccess"), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Button(tr("mac.allowAccess"), action: goToAccess)
            } else {
                Text(model.activeProfile == nil
                     ? tr("mac.try.off")
                     : tr("welcome.try.body"))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("o'zbekcha", text: $text)
                    .textFieldStyle(.plain)
                    .font(Brand.rounded(22, .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.secondary.opacity(0.3)))
                    .focused($focused)
                    .onAppear { focused = true }

                if let profile = model.activeProfile {
                    // The everyday combinations: ones that start with a letter (sh, ch, o', ya…).
                    let combos = profile.items(.anywhere).filter { $0.key.count > 1 && $0.key.first!.isLetter }.prefix(9)
                    if !combos.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(Array(combos), id: \.id) { rule in
                                RuleKeyFace(typed: rule.key, result: rule.value, width: 52, height: 50)
                                    .keycap(depth: 2.5, radius: 8)
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                KeySentence(key: "mac.try.toggleHint")
                    .padding(.top, 2)
            }
        }
    }
}

// MARK: - Language

/// The four languages, on the picture at the top: a new user can switch before reading anything.
private struct LanguageBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Strings.languages) { language in
                let selected = language.id == model.language
                Button {
                    model.language = language.id
                } label: {
                    Text(language.name)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(Color.white.opacity(selected ? 1 : 0.85))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(selected ? 0.28 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.black.opacity(0.16)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("language.title"))
    }
}

/// A sentence with the toggle key drawn inside it, wherever {0} falls in that language.
struct KeySentence: View {
    let key: String

    var body: some View {
        let words = trAround(key)
        HStack(spacing: 6) {
            if !words.before.isEmpty { Text(words.before) }
            Keycap(label: tr("mac.key.rightOption"), size: 20)
            if !words.after.isEmpty {
                Text(words.after).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.secondary)
    }
}
