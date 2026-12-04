import SwiftUI
import SwiftData
import PhotosUI

enum DocKind: String, CaseIterable, Identifiable {
    case passport, insurance, warranty, school, health, car, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .passport: "Passport / ID"
        case .insurance: "Insurance"
        case .warranty: "Warranty / receipt"
        case .school: "School / kindergarten"
        case .health: "Health / vaccines"
        case .car: "Car"
        case .other: "Other"
        }
    }
    var icon: String {
        switch self {
        case .passport: "person.text.rectangle"
        case .insurance: "shield.lefthalf.filled"
        case .warranty: "doc.text.magnifyingglass"
        case .school: "graduationcap"
        case .health: "cross.case"
        case .car: "car"
        case .other: "doc"
        }
    }
    static func from(_ raw: String) -> DocKind { DocKind(rawValue: raw) ?? .other }
}

enum ExpiryState {
    case none, ok, soon(days: Int), expired

    static func of(_ date: Date?, now: Date = .now, calendar: Calendar = .current) -> ExpiryState {
        guard let date else { return .none }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days < 0 { return .expired }
        if days <= 60 { return .soon(days: days) }
        return .ok
    }
}

struct DocumentsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<FamilyDocument> { !$0.deleted }, sort: \FamilyDocument.title) private var docs: [FamilyDocument]

    @State private var adding = false
    @State private var opened: FamilyDocument?

    var body: some View {
        List {
            if docs.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No documents", systemImage: "folder")
                    } description: { Text("Passports, insurance, warranties, school papers. Add a photo and an expiry date and the app reminds you.") }
                }
            }
            ForEach(DocKind.allCases) { kind in
                let list = docs.filter { DocKind.from($0.kind) == kind }
                if !list.isEmpty {
                    Section(kind.title) {
                        ForEach(list) { d in
                            HStack(spacing: 12) {
                                Image(systemName: kind.icon).frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.title)
                                    HStack(spacing: 6) {
                                        if !d.owner.isEmpty { Text(d.owner) }
                                        if d.hasPhoto { Image(systemName: "photo") }
                                    }
                                    .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                expiryChip(d.expiresAt)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { opened = d }
                        }
                        .onDelete { idx in
                            for i in idx {
                                list[i].deleted = true
                                list[i].updatedAt = .now
                                list[i].needsSync = true
                            }
                            try? context.save()
                            Task { await Notifications.rescheduleDocumentReminders(in: context) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Documents")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add document")
            }
        }
        .sheet(isPresented: $adding) { DocumentEditor(document: nil) }
        .sheet(item: $opened) { DocumentEditor(document: $0) }
    }

    @ViewBuilder
    private func expiryChip(_ date: Date?) -> some View {
        switch ExpiryState.of(date) {
        case .none: EmptyView()
        case .ok: Chip(text: (date ?? .now).formatted(.dateTime.month(.abbreviated).year()), tint: .green)
        case .soon(let days): Chip(text: "\(days) days", systemImage: "exclamationmark.circle", tint: .orange)
        case .expired: Chip(text: "Expired", systemImage: "xmark.octagon", tint: .red)
        }
    }
}

struct DocumentEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthService.self) private var auth

    let document: FamilyDocument?

    @State private var title = ""
    @State private var kind = DocKind.other
    @State private var owner = ""
    @State private var people: [String] = []
    @State private var hasExpiry = false
    @State private var expires = Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now
    @State private var note = ""
    @State private var photo: UIImage?
    @State private var pickedItem: PhotosPickerItem?
    @State private var camera = false
    @State private var changedPhoto = false
    @State private var loadingPhoto = false
    @State private var error: String?
    @State private var saving = false
    @State private var showPhoto = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What (e.g. Passport Ema)", text: $title)
                    Picker("Type", selection: $kind) {
                        ForEach(DocKind.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                    }
                    Picker("Whose", selection: $owner) {
                        Text("Family").tag("")
                        ForEach(people, id: \.self) { Text($0).tag($0) }
                    }
                }
                Section {
                    Toggle("Expires", isOn: $hasExpiry)
                    if hasExpiry { DatePicker("Expiry date", selection: $expires, displayedComponents: .date) }
                } footer: { if hasExpiry { Text("You get a reminder 60 days and 14 days before.") } }
                Section("Photo") {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 220)
                            .onTapGesture { showPhoto = true }
                    } else if loadingPhoto {
                        ProgressView()
                    }
                    PhotosPicker(selection: $pickedItem, matching: .images) {
                        Label(photo == nil ? "Choose a photo" : "Replace photo", systemImage: "photo")
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }
                    }
                }
                Section("Notes") { TextField("Number, policy, who to call", text: $note, axis: .vertical) }
                if let error { Section { Text(error).foregroundStyle(.red).font(.caption) } }
            }
            .navigationTitle(document == nil ? "New document" : "Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
            .task { await load() }
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        photo = img
                        changedPhoto = true
                    }
                }
            }
            .sheet(isPresented: $camera) {
                CameraPicker { img in
                    photo = img
                    changedPhoto = true
                }
            }
            .fullScreenCover(isPresented: $showPhoto) {
                if let photo {
                    ZStack(alignment: .topTrailing) {
                        Color.black.ignoresSafeArea()
                        Image(uiImage: photo).resizable().scaledToFit()
                        Button { showPhoto = false } label: {
                            Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white).padding()
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        people = HouseholdStore.people(in: context)
        guard let d = document else { return }
        title = d.title; kind = DocKind.from(d.kind); owner = d.owner; note = d.note
        if let e = d.expiresAt { hasExpiry = true; expires = e }
        if d.hasPhoto {
            loadingPhoto = true
            photo = await DocumentPhotos.download(documentID: d.id, auth: auth)
            loadingPhoto = false
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let target = document ?? FamilyDocument(title: title, kind: kind.rawValue)
        if changedPhoto, let photo {
            do {
                try await DocumentPhotos.upload(photo, documentID: target.id, auth: auth)
                target.hasPhoto = true
            } catch {
                self.error = "The photo could not be uploaded (\(error.localizedDescription)). Check your connection and try again."
                return
            }
        }
        target.title = title.trimmingCharacters(in: .whitespaces)
        target.kind = kind.rawValue
        target.owner = owner
        target.expiresAt = hasExpiry ? expires : nil
        target.note = note
        target.updatedAt = .now
        target.needsSync = true
        if document == nil { context.insert(target) }
        try? context.save()
        await Notifications.rescheduleDocumentReminders(in: context)
        Haptics.success()
        dismiss()
    }
}

/// The system camera, for photographing a document.
struct CameraPicker: UIViewControllerRepresentable {
    let onPicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPicked(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
