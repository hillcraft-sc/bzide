import NavidromeCore
import SwiftUI

/// Add Station and Edit Station: a name, the stream's address and an optional
/// homepage. A new station is saved on the server for an admin, else on this
/// Mac; an edited one stays where it is. If the server refuses a new station,
/// it offers to save it on this Mac instead.
struct MacStationEditor: View {
    let model: RadioStationsModel
    let target: StationEditor.Target

    @State private var draft: RadioStationDraft
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var refusal: String?
    @Environment(\.dismiss) private var dismiss

    init(model: RadioStationsModel, target: StationEditor.Target) {
        self.model = model
        self.target = target
        switch target {
        case .new: _draft = State(initialValue: RadioStationDraft())
        case .edit(let station): _draft = State(initialValue: RadioStationDraft(station))
        }
    }

    private var isNew: Bool { if case .new = target { true } else { false } }
    private var canSave: Bool { !draft.streamURL.trimmingCharacters(in: .whitespaces).isEmpty && !isSaving }

    private var placeNote: String {
        let onPhone = switch target {
        case .new: model.newStationPlace == .phone
        case .edit(let station): station.isOnPhone
        }
        return onPhone ? "Saved on this Mac." : "Saved on your server, for every app that uses it."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "Add Station" : "Edit Station").font(.title2.bold())
            field("Stream Address", text: $draft.streamURL, prompt: "https://example.com/stream",
                  note: "A direct stream, or a .pls or .m3u playlist.")
            field("Name", text: $draft.name, prompt: "Optional",
                  note: "Left blank, the stream's address is used.")
            field("Homepage", text: $draft.homePageURL, prompt: "Optional: https://example.com", note: nil)
            Text(placeNote).font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                if isSaving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save", action: save)
                    .keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }
        .padding(24)
        .frame(width: 460, height: 400)
        .alert("Couldn't Save Station", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Couldn't Save to Server", isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })) {
            Button("Save on This Mac", action: saveOnMac)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(refusal ?? "")\n\nSave it on this Mac instead?")
        }
    }

    private func field(_ title: String, text: Binding<String>, prompt: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            TextField(title, text: text, prompt: Text(prompt))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .autocorrectionDisabled()
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do throws(RadioStationsModel.ChangeError) {
                switch target {
                case .new: try await model.add(draft)
                case .edit(let station): try await model.update(station, to: draft)
                }
                dismiss()
            } catch {
                if case .server(let reason) = error, isNew, model.newStationPlace == .server {
                    refusal = reason
                } else {
                    errorMessage = error.message
                }
            }
        }
    }

    private func saveOnMac() {
        Task {
            do throws(RadioStationsModel.ChangeError) {
                try await model.add(draft, to: .phone)
                dismiss()
            } catch {
                errorMessage = error.message
            }
        }
    }
}
