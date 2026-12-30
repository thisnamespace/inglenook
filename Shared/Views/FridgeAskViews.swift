import InglenookCore
import SwiftUI

// Asking Claude about a photo of the fridge (Michael's answer, 30 Dec 2026): the switch, off to start with, and what is
// under each picture while it is on. The screen before a send is the food photo's own (`FoodPhotoSendView.swift`).

/// The switch, where a picture goes and the key it needs: under Use what we have, and in Connections.
struct FridgePhotosSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let on = model.vault.policy.allows(.read, on: .fridgePhotos)
        Section {
            if let problem = model.vault.fridgePhotosProblem { NoticeRow(problem, kind: .warning) }
            Toggle("Ask Claude about fridge photos", isOn: Binding(get: { on }, set: { value in Task { await model.setFridgePhotos(on: value) } }))
                .disabled(model.vault.fridgePhotosProblem != nil && !on)
                .accessibilityIdentifier("fridge-photos-on")
            if on {
                AddressRow("A picture you send goes to", address: FoodPhotoAsk.host)
                if model.vault.brainKey(for: .claude) == nil {
                    Text("It needs your own Claude key.")
                    NavigationLink("Add your Claude key") { BrainKeyView(kind: .claude) }
                } else {
                    FoodPhotoModelRow(label: "Fridge photos ask")
                }
            }
        } header: {
            SectionHeader("Fridge photos")
        } footer: {
            FooterText("Off until you switch it on, for when this device can't tell what is there. Each picture is checked here, you look at it, and it goes only when you tap Send. It is the same Claude model as Food photos.")
        }
        .lookRows()
    }
}

/// The source's own screen in Connections.
struct FridgePhotosView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            if !model.meals.pantry.isOn {
                Section {
                    NoticeRow("Photos of the fridge are part of Use what we have, which is off.", kind: .note)
                    NavigationLink("Use what we have") { WhatWeHaveView() }
                }
                .lookRows()
            }
            FridgePhotosSection()
            Section {
                HowThisWorksLink(paragraphs: [
                    "Your photo is drawn again as a small picture, with nothing of where or when it was taken, or on what. It is held in memory, never kept, and goes when you tap Done or Cancel, or Inglenook locks.",
                    "The picture is checked on this device first. One with a face, a person, a document, a screen or a code in it can't be sent, and neither can one that couldn't be checked. Crop it and it is checked again. Words on packets are pointed out to you.",
                    "You see the exact picture each time, and nothing goes until you tap Send. It is one picture and one question that is always the same, with your own Claude key. Each send is in the Sent log, without the picture.",
                    "Only names of foods come back, and each counts once you tap It's in."
                ])
            }
            .lookRows()
        }
        .pushedTitle("Fridge photos")
        .lookPage()
    }
}

/// Which picture a sheet is about. The picture itself stays in the session.
struct FridgePictureRef: Identifiable {
    let id: FridgePhotoSession.Picture.ID
}

/// Under the pictures: Ask Claude for one that passed the checks, or why it can't go and the way to crop it.
struct FridgeAskSection: View {
    @Environment(AppModel.self) private var model
    let picture: FridgePhotoSession.Picture
    /// Which picture, when there are several.
    let number: Int?
    /// Opens the screen before a send, and the one that crops: both are the sheet's own (`FridgePhotoSheet`).
    let ask: () -> Void
    let crop: () -> Void

    var body: some View {
        let session = model.fridgePhoto
        Section {
            if model.vault.brainKey(for: .claude) == nil {
                Text("Asking Claude needs your own Claude key. Add it in Settings, Brain.")
                    .fixedSize(horizontal: false, vertical: true)
            } else if picture.checked != nil {
                Button(number.map { "Ask Claude about picture \($0)" } ?? "Ask Claude", action: ask)
                    .disabled(session.isLooking)
                    .accessibilityIdentifier("fridge-ask-\(number ?? 1)")
                cropButton
            } else if let findings = picture.findings {
                // Why not, and the way on. There is no button that sends it anyway.
                ForEach(FoodPhotoCheck.stops(findings), id: \.self) { NoticeRow($0.words, kind: .warning) }
                cropButton
            } else {
                Text("Ask Claude is here once the picture has been checked.").foregroundStyle(Brand.inkMuted)
            }
        } header: {
            SectionHeader(number.map { "Another opinion on picture \($0)" } ?? "Another opinion")
        } footer: {
            FooterText("You see the exact picture first, and nothing goes until you tap Send.")
        }
        .lookRows()
    }

    private var cropButton: some View {
        Button(number.map { "Crop picture \($0)" } ?? "Crop the picture", systemImage: "crop", action: crop)
            .disabled(model.fridgePhoto.isLooking)
    }
}
