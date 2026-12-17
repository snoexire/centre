import SwiftUI
import UIKit

// MARK: - Building blocks

struct OnboardingPage<Content: View, Footer: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.system(size: 34, weight: .bold))
                    if let subtitle {
                        Text(subtitle).foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 6)
                content
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom) { footer }
    }
}

// Note, then either one full-width button or "secondary · Primary",
// then an optional small link.
struct OnboardingFooter: View {
    var note: String?
    var secondaryTitle: String?
    var secondaryAction: () -> Void = {}
    let title: String
    var symbol: String?
    let action: () -> Void
    var linkTitle: String?
    var linkAction: () -> Void = {}
    // Greys out only the primary button, so the secondary one still works.
    var isEnabled = true

    var body: some View {
        VStack(spacing: 14) {
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 16) {
                if let secondaryTitle {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                }
                Button(action: action) {
                    HStack(spacing: 6) {
                        Text(title)
                        if let symbol {
                            Image(systemName: symbol).font(.subheadline.weight(.bold))
                        }
                    }
                }
                .buttonStyle(.centrePrimary)
                .disabled(!isEnabled)
            }
            if let linkTitle {
                Button(linkTitle, action: linkAction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.centreBackground)
    }
}

struct OnboardingInfoRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

struct OnboardingLinkRow<Destination: View>: View {
    let title: String
    @ViewBuilder let destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct OnboardingSteps: View {
    let steps: [String]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, text in
                if index > 0 { Divider().padding(.leading, 40) }
                HStack(spacing: 14) {
                    StepNumber(number: index + 1)
                    Text(text)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48)
            }
        }
        .centreCard(padding: 16)
    }
}

struct OnboardingPermissionCard: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String
    let status: OnboardingPermissions.Status
    let allow: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            switch status {
            case .notAsked:
                Button("Allow", action: allow).buttonStyle(.centreSmall)
            case .allowed:
                Label("Allowed", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
            case .denied:
                // iOS only asks once; after that it's a switch in Settings.
                Button("Settings", action: openSettings).buttonStyle(.centreSmall)
            }
        }
        .centreCard()
        .shadow(color: .black.opacity(status == .notAsked ? 0.06 : 0), radius: 12, y: 4)
    }
}
